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

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:musify/services/content_filter.dart';
import 'package:musify/services/data_manager.dart';
import 'package:musify/services/taste_profile.dart';

const _storageKey = 'notForMe';

/// Songs the user does not want recommended, and how often each artist was
/// turned down that way.
@immutable
class TasteFeedback {
  const TasteFeedback({this.songIds = const {}, this.artists = const {}});

  factory TasteFeedback.fromStorage(dynamic stored) {
    if (stored is! Map) return const TasteFeedback();
    final songIds = stored['songs'];
    final artists = stored['artists'];
    return TasteFeedback(
      songIds: {if (songIds is List) ...songIds.map((id) => id.toString())},
      artists: {
        if (artists is Map)
          for (final entry in artists.entries)
            if (entry.value is int) entry.key.toString(): entry.value as int,
      },
    );
  }

  final Set<String> songIds;
  final Map<String, int> artists;

  Map<String, dynamic> toStorage() => {
    'songs': songIds.toList(),
    'artists': artists,
  };

  bool isHidden(dynamic song) =>
      isFilteredOut(song) ||
      (song is Map && songIds.contains(song['ytid']?.toString()));

  List<T> visible<T>(Iterable<T> songs) =>
      songs.where((song) => !isHidden(song)).toList();

  /// Lowers an artist step by step, as one bad song is not a bad artist.
  double weightOf(Map song) {
    final count = splitArtists(song)
        .map((name) => artists[name.toLowerCase()] ?? 0)
        .fold(0, (a, b) => a > b ? a : b);
    return 1 / (1 + count);
  }

  /// This feedback with [song] turned down, or accepted again.
  TasteFeedback withSong(Map song, {required bool isHidden}) {
    final id = song['ytid']?.toString() ?? '';
    if (id.isEmpty || songIds.contains(id) == isHidden) return this;
    final counts = Map.of(artists);
    for (final name in splitArtists(song)) {
      final key = name.toLowerCase();
      final count = (counts[key] ?? 0) + (isHidden ? 1 : -1);
      if (count > 0) {
        counts[key] = count;
      } else {
        counts.remove(key);
      }
    }
    return TasteFeedback(
      songIds: isHidden
          ? {...songIds, id}
          : songIds.where((other) => other != id).toSet(),
      artists: counts,
    );
  }
}

final tasteFeedback = ValueNotifier<TasteFeedback>(_read());

TasteFeedback _read() =>
    TasteFeedback.fromStorage(Hive.box('user').get(_storageKey));

void reloadTasteFeedback() => tasteFeedback.value = _read();

void setNotForMe(Map song, {required bool isHidden}) {
  tasteFeedback.value = tasteFeedback.value.withSong(song, isHidden: isHidden);
  unawaited(
    addOrUpdateData<Map>('user', _storageKey, tasteFeedback.value.toStorage()),
  );
}
