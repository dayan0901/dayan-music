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

import 'package:musify/services/lyrics/lyrics_query.dart';
import 'package:musify/services/taste_profile.dart';

/// What the user did with one song.
class HeardSong {
  const HeardSong(
    this.song, {
    required this.share,
    required this.at,
    this.wasChosen = false,
    this.isTester = false,
    this.mood,
  });

  final Map song;

  /// How much of it was heard, from 0 to 1.
  final double share;
  final DateTime at;

  /// Picked by the user, rather than by the app or the order of a list.
  final bool wasChosen;

  /// From another corner of the user's taste, to see whether it fits now.
  final bool isTester;

  /// The mood page it was played from.
  final String? mood;

  String get id => song['ytid']?.toString() ?? '';

  bool get wasSkipped => share < 0.4;
  bool get wasEnjoyed => share >= 0.7;

  /// Above zero when it fits the user right now, below when it does not.
  double get opinion {
    if (wasEnjoyed) return wasChosen ? 1.5 : 1;
    if (!wasSkipped) return wasChosen ? 0.6 : 0.2;
    // Leaving a song one picked oneself is often about the song, not its kind.
    // One that was passed before it began may just have been in the way.
    if (wasChosen || share <= 0) return -0.4;
    return isTester ? -0.6 : -1;
  }
}

String _nameKey(String name) => foldDiacritics(name).toLowerCase().trim();

/// The artists of a song, for comparing.
Set<String> artistKeys(Map song) => {
  for (final name in splitArtists(song).take(3))
    if (_nameKey(name) case final key when key.isNotEmpty) key,
};

String songTitleKey(Map song) =>
    foldDiacritics(cleanTitle(song['title']?.toString() ?? ''))
        .toLowerCase()
        .replaceAll(RegExp(r'[^\p{L}\p{M}\p{N}]+', unicode: true), ' ')
        .trim();

/// The songs of the last hours, and with them what the user is in the mood for.
///
/// Nothing here knows what "sad" or "phonk" is. Songs that belong together are
/// found next to each other in the lists of related songs that YouTube Music
/// gives for every song. A song is a good pick when it stands in the lists of
/// what was just enjoyed, and a bad one when it stands in the list of what was
/// just skipped. So the app follows one kind of sad song and not all of them.
class CurrentMood {
  CurrentMood({DateTime Function()? now}) : _now = now ?? DateTime.now;

  final DateTime Function() _now;
  final List<HeardSong> _heard = [];

  /// After this much silence the mood is anyone's guess.
  static const maxPause = Duration(hours: 2, minutes: 30);
  static const _maxSongs = 30;
  static const _halfLife = Duration(minutes: 50);

  void add(HeardSong song) {
    if (song.id.isEmpty) return;
    forgetIfOver();
    _heard.insert(0, song);
    if (_heard.length > _maxSongs) _heard.removeLast();
  }

  void forgetIfOver() {
    if (_heard.isNotEmpty && _now().difference(_heard.first.at) > maxPause) {
      _heard.clear();
    }
  }

  void clear() => _heard.clear();

  /// Newest first.
  List<HeardSong> get heard => List.unmodifiable(_heard);

  Iterable<({HeardSong heard, double weight})> get _weighted sync* {
    final now = _now();
    final seen = <String>{};
    for (final (index, heard) in _heard.indexed) {
      // Only the latest opinion on a song counts.
      if (!seen.add(heard.id)) continue;
      final age = now.difference(heard.at).inSeconds / _halfLife.inSeconds;
      yield (
        heard: heard,
        weight: heard.opinion * pow(0.5, max(0, age)) * pow(0.88, index),
      );
    }
  }

  List<Weighted<Map>> _side(int count, double sign) => ([
    for (final (:heard, :weight) in _weighted)
      if (weight * sign > 0.05) (value: heard.song, weight: weight * sign),
  ]..sort((a, b) => b.weight.compareTo(a.weight))).take(count).toList();

  /// Songs that fit right now, best first.
  List<Weighted<Map>> liked({int count = 4}) => _side(count, 1);

  /// Songs that were skipped, worst first.
  List<Weighted<Map>> skipped({int count = 4}) => _side(count, -1);

  /// How many of the latest songs were skipped in a row.
  int get skipsInARow => _heard.takeWhile((song) => song.wasSkipped).length;

  /// Whether it is time to try something else the user likes. Not while the
  /// app is still looking for the mood, and less often after a test failed.
  bool get isTimeForTester {
    final lastTester = _heard.indexWhere((song) => song.isTester);
    final since = lastTester < 0 ? _heard.length : lastTester;
    final pause = lastTester >= 0 && _heard[lastTester].wasSkipped ? 12 : 6;
    return since >= pause &&
        !_heard.take(3).any((song) => song.wasSkipped) &&
        _heard.take(6).where((song) => song.wasEnjoyed).length >= 4;
  }
}

/// Orders the songs in [related] by how well they fit now.
///
/// [related] has the related songs of every song in [liked] and [skipped] by
/// its id, best first. [artistTaste] says from 0 to 1 how much the user likes
/// an artist in general, [patience] from 0 to 1 how seldom one is skipped.
List<Weighted<Map>> rankForMood({
  required List<Weighted<Map>> liked,
  required List<Weighted<Map>> skipped,
  required Map<String, List<Map>> related,
  Map<String, double> artistTaste = const {},
  double Function(Map song)? patience,
  bool Function(Map song)? isAllowed,
  Set<String> knownIds = const {},
  Set<String> knownTitles = const {},
}) {
  final scores = <String, double>{};
  final songs = <String, Map>{};

  // How present each artist is around the songs of one side.
  Map<String, double> surroundings(List<Weighted<Map>> side) {
    final result = <String, double>{};
    for (final (value: song, :weight) in side) {
      for (final key in artistKeys(song)) {
        result[key] = (result[key] ?? 0) + weight * 2;
      }
      final list = (related[song['ytid'].toString()] ?? const []).take(25);
      for (final other in list) {
        for (final key in artistKeys(other)) {
          result[key] = (result[key] ?? 0) + weight / 8;
        }
      }
    }
    return result;
  }

  final fitting = surroundings(liked);
  final unwanted = surroundings(skipped);

  for (final (value: song, :weight) in liked) {
    final list = related[song['ytid'].toString()] ?? const [];
    for (final (rank, other) in list.take(30).indexed) {
      final id = other['ytid']?.toString() ?? '';
      if (id.isEmpty || knownIds.contains(id)) continue;
      songs.putIfAbsent(id, () => other);
      scores[id] = (scores[id] ?? 0) + weight * (1 - rank / 45);
    }
  }
  for (final (value: song, :weight) in skipped) {
    final list = related[song['ytid'].toString()] ?? const [];
    for (final (rank, other) in list.take(30).indexed) {
      final id = other['ytid']?.toString() ?? '';
      if (!scores.containsKey(id)) continue;
      scores[id] = scores[id]! - 1.3 * weight * (1 - rank / 60);
    }
  }

  final seenTitles = <String>{...knownTitles};
  final result = <Weighted<Map>>[];
  for (final MapEntry(key: id, value: song) in songs.entries) {
    if (isAllowed != null && !isAllowed(song)) continue;
    var score = scores[id]!;
    for (final key in artistKeys(song)) {
      score += min(1, fitting[key] ?? 0) * 0.35;
      score -= min(2, unwanted[key] ?? 0) * 0.7;
      score += (artistTaste[key] ?? 0) * 0.4;
    }
    final factor = patience?.call(song) ?? 1;
    if (score > 0) score *= factor;
    result.add((value: song, weight: score));
  }
  result.sort((a, b) => b.weight.compareTo(a.weight));

  // Another upload of a song that is already there is not a new song.
  return [
    for (final item in result)
      if (songTitleKey(item.value) case final key
          when key.length < 3 || seenTitles.add(key))
        item,
  ];
}

/// Mixes artists, so that no more than one song in [distance] is by the same.
List<Map> spreadArtists(List<Map> songs, {int distance = 3}) {
  final left = [...songs];
  final result = <Map>[];
  while (left.isNotEmpty) {
    final recent = {
      for (final song in result.skip(max(0, result.length - distance)))
        ...artistKeys(song),
    };
    final next = left.indexWhere(
      (song) => artistKeys(song).intersection(recent).isEmpty,
    );
    result.add(left.removeAt(max(0, next)));
  }
  return result;
}

/// Moves songs like those that were just skipped to the end of [upcoming].
/// Returns null when nothing has to change.
List<T>? steerAway<T extends Map>(
  List<T> upcoming, {
  required List<Weighted<Map>> liked,
  required List<Weighted<Map>> skipped,
  required Map<String, List<Map>> related,
}) {
  final unwantedIds = <String>{};
  final unwanted = <String, int>{};
  for (final (value: song, weight: _) in skipped) {
    for (final key in artistKeys(song)) {
      unwanted[key] = (unwanted[key] ?? 0) + 3;
    }
    for (final other in (related[song['ytid'].toString()] ?? const []).take(
      30,
    )) {
      unwantedIds.add(other['ytid'].toString());
      for (final key in artistKeys(other)) {
        unwanted[key] = (unwanted[key] ?? 0) + 1;
      }
    }
  }
  final wanted = {
    for (final (value: song, weight: _) in liked) ...artistKeys(song),
  };

  bool isUnwanted(T song) {
    final artists = artistKeys(song);
    if (artists.any(wanted.contains)) return false;
    return unwantedIds.contains(song['ytid'].toString()) ||
        artists.any((key) => (unwanted[key] ?? 0) >= 3);
  }

  final later = upcoming.where(isUnwanted).toList();
  if (later.isEmpty || later.length == upcoming.length) return null;
  final sooner = upcoming.where((song) => !later.contains(song)).toList();
  final result = [...sooner, ...later];
  for (var i = 0; i < result.length; i++) {
    if (!identical(result[i], upcoming[i])) return result;
  }
  return null;
}

/// One line of the listening diary, which stays on the phone.
class DiaryEntry {
  const DiaryEntry({
    required this.id,
    required this.artists,
    required this.at,
    required this.share,
    this.mood,
  });

  final String id;
  final List<String> artists;
  final DateTime at;
  final double share;
  final String? mood;

  Map<String, dynamic> toStorage() => {
    'i': id,
    'a': artists,
    't': at.millisecondsSinceEpoch ~/ 1000,
    'p': (share * 100).round(),
    if (mood != null) 'm': mood,
  };

  static DiaryEntry? fromStorage(dynamic stored) {
    if (stored is! Map) return null;
    final (id, time, percent) = (stored['i'], stored['t'], stored['p']);
    if (id is! String || time is! int || percent is! int) return null;
    return DiaryEntry(
      id: id,
      artists: [
        if (stored['a'] case final List names)
          for (final name in names) name.toString(),
      ],
      at: DateTime.fromMillisecondsSinceEpoch(time * 1000),
      share: percent / 100,
      mood: stored['m']?.toString(),
    );
  }
}

/// What the diary says about the user in general.
class Habits {
  Habits(this.entries) {
    for (final entry in entries) {
      for (final artist in entry.artists) {
        final (enjoyed, skipped) = _artists[artist] ?? (0, 0);
        _artists[artist] = entry.share >= 0.7
            ? (enjoyed + 1, skipped)
            : entry.share < 0.4
            ? (enjoyed, skipped + 1)
            : (enjoyed, skipped);
      }
    }
  }

  /// Newest first.
  final List<DiaryEntry> entries;
  final Map<String, (int, int)> _artists = {};

  /// From 0.25 for an artist who is always skipped to 1. A few skips say
  /// little, so it starts slowly.
  double patienceWith(Map song) {
    var lowest = 1.0;
    for (final artist in artistKeys(song)) {
      final (enjoyed, skipped) = _artists[artist] ?? (0, 0);
      final share = (enjoyed + 3) / (enjoyed + skipped + 3);
      lowest = min(lowest, max(0.25, min(1, share * 1.15)));
    }
    return lowest;
  }

  /// Songs heard to the end around this time of the day, best first.
  List<Weighted<String>> usualAround(DateTime now, {int hours = 2}) {
    final weights = <String, double>{};
    for (final entry in entries) {
      if (entry.share < 0.7) continue;
      var distance =
          ((entry.at.hour * 60 + entry.at.minute) -
                  (now.hour * 60 + now.minute))
              .abs();
      distance = min(distance, 24 * 60 - distance);
      if (distance > hours * 60) continue;
      final age = now.difference(entry.at).inDays;
      weights[entry.id] =
          (weights[entry.id] ?? 0) +
          pow(0.95, max(0, age)) * (1 - distance / (hours * 90));
    }
    return [
      for (final MapEntry(:key, :value) in weights.entries)
        (value: key, weight: value),
    ]..sort((a, b) => b.weight.compareTo(a.weight));
  }

  /// Songs that were enjoyed on the page of [mood].
  Set<String> enjoyedIn(String mood) => {
    for (final entry in entries)
      if (entry.mood == mood && entry.share >= 0.7) entry.id,
  };
}
