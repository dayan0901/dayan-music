/*
 *     Copyright (C) 2026 Valeri Gokadze
 *
 *     Musify is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version.
 *
 *     Musify is distributed in the hope that it will be useful,
 *     but WITHOUT ANY WARRANTY; without even the implied warranty of
 *     MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 *     GNU General Public License for more details.
 *
 *     You should have received a copy of the GNU General Public License
 *     along with this program.  If not, see <https://www.gnu.org/licenses/>.
 *
 *
 *     For more information about Musify, including how to contribute,
 *     please visit: https://github.com/gokadzev/Musify
 */

import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:musify/services/listening_stats_service.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/utilities/listening_stats_utils.dart';

/// A question of the recap with the answers to choose from.
@immutable
class RecapQuestion<T> {
  const RecapQuestion(this.options, this.answer);

  final List<T> options;

  /// The place of the right one in [options].
  final int answer;
}

enum ListenerKind { loyal, explorer, repeater, balanced }

/// What the user heard in one month, as flash cards show it.
@immutable
class MonthlyRecap {
  const MonthlyRecap({
    required this.monthKey,
    required this.minutes,
    required this.songs,
    required this.artists,
    required this.kind,
    this.songQuestion,
    this.artistQuestion,
    this.minutesQuestion,
    this.minutesBefore,
  });

  /// Null when there is too little to tell.
  static MonthlyRecap? of(
    String monthKey, {
    required int minutes,
    required List<Map<String, dynamic>> songs,
    int? minutesBefore,
    Random? random,
  }) {
    if (songs.length < 3 || minutes < 5) return null;
    final dice = random ?? Random();
    final artists = <String, int>{};
    for (final song in songs) {
      final artist = song['artist']?.toString().trim() ?? '';
      if (artist.isEmpty) continue;
      artists[artist] = (artists[artist] ?? 0) + _secondsOf(song);
    }
    final ranking = artists.keys.toList()
      ..sort((a, b) => artists[b]!.compareTo(artists[a]!));

    return MonthlyRecap(
      monthKey: monthKey,
      minutes: minutes,
      songs: songs,
      artists: ranking,
      kind: _kindOf(songs, artists, ranking),
      songQuestion: _question(songs.take(4).toList(), dice),
      artistQuestion: ranking.length < 3
          ? null
          : _question(ranking.take(4).toList(), dice),
      minutesQuestion: _question([
        minutes,
        ..._otherMinutes(minutes, dice),
      ], dice),
      minutesBefore: minutesBefore,
    );
  }

  final String monthKey;
  final int minutes;

  /// Those heard most first.
  final List<Map<String, dynamic>> songs;
  final List<String> artists;
  final ListenerKind kind;
  final RecapQuestion<Map<String, dynamic>>? songQuestion;
  final RecapQuestion<String>? artistQuestion;
  final RecapQuestion<int>? minutesQuestion;

  /// In the month before, when it is known.
  final int? minutesBefore;

  DateTime get month {
    final [year, month] = monthKey.split('-').map(int.parse).toList();
    return DateTime(year, month);
  }

  static int _secondsOf(Map song) =>
      song['seconds'] is int ? song['seconds'] as int : 0;

  /// The first of [ranked] is the answer.
  static RecapQuestion<T> _question<T>(List<T> ranked, Random dice) {
    final options = [...ranked]..shuffle(dice);
    return RecapQuestion(options, options.indexOf(ranked.first));
  }

  /// Two wrong numbers that are far enough away to be told apart.
  static List<int> _otherMinutes(int minutes, Random dice) {
    final factors = [
      [0.4, 1.8],
      [0.35, 0.65],
      [1.6, 2.5],
    ][dice.nextInt(3)];
    return [
      for (final (index, factor) in factors.indexed)
        max(1 + index, (minutes * factor).round()),
    ];
  }

  static ListenerKind _kindOf(
    List<Map> songs,
    Map<String, int> artists,
    List<String> ranking,
  ) {
    final total = songs.fold(0, (sum, song) => sum + _secondsOf(song));
    if (total == 0) return ListenerKind.balanced;
    if (_secondsOf(songs.first) > total * 0.4) return ListenerKind.repeater;
    if (ranking.isNotEmpty && artists[ranking.first]! > total * 0.5) {
      return ListenerKind.loyal;
    }
    return ranking.length >= songs.length * 0.75 && songs.length >= 6
        ? ListenerKind.explorer
        : ListenerKind.balanced;
  }
}

String _monthBefore(DateTime date) =>
    listeningStatsMonthKey(DateTime(date.year, date.month - 1));

MonthlyRecap? recapOf(String monthKey) {
  final stats = listeningStatsService.monthStats(monthKey);
  final [year, month] = monthKey.split('-').map(int.parse).toList();
  final before = _monthBefore(DateTime(year, month));
  final minutesBefore =
      listeningStatsService.availableMonthKeys.contains(before)
      ? monthDisplayMinutes(listeningStatsService.monthStats(before))
      : null;
  return MonthlyRecap.of(
    monthKey,
    minutes: monthDisplayMinutes(stats),
    songs: listeningStatsService.monthTopSongs(monthKey),
    minutesBefore: minutesBefore,
  );
}

const _seenKey = 'recapSeen';

/// Changes when the recap was opened.
final recapSeen = ValueNotifier<String?>(
  Hive.isBoxOpen('user') ? Hive.box('user').get(_seenKey) as String? : null,
);

/// How many days of the new month the recap waits on the home screen.
const recapDays = 14;

/// The recap of the last month, from the first day of the new one until it was
/// seen.
MonthlyRecap? dueRecap({DateTime? now}) {
  final today = now ?? DateTime.now();
  final monthKey = _monthBefore(today);
  if (!wrappedEnabled.value ||
      today.day > recapDays ||
      recapSeen.value == monthKey ||
      !listeningStatsService.availableMonthKeys.contains(monthKey)) {
    return null;
  }
  return recapOf(monthKey);
}

void markRecapSeen(String monthKey) {
  // Looking at an old one must not hide the new one.
  if ((recapSeen.value ?? '').compareTo(monthKey) >= 0) return;
  recapSeen.value = monthKey;
  Hive.box('user').put(_seenKey, monthKey);
}
