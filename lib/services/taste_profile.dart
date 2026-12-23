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

/// How much the user likes a song or an artist; higher is more.
typedef Weighted<T> = ({T value, double weight});

/// Scores every known song. Time spent listening counts most, then recent
/// plays, liked songs and songs the user put in a playlist.
///
/// [listened] are songs with their listening time in `seconds`.
List<Weighted<Map>> buildSongTaste({
  required List<dynamic> recent,
  required List<dynamic> liked,
  required List<dynamic> inPlaylists,
  required List<dynamic> listened,
}) {
  final weights = <String, double>{};
  final songs = <String, Map>{};

  void add(Map song, double weight) {
    final id = song['ytid']?.toString() ?? '';
    if (id.isEmpty || song['isLive'] == true) return;
    songs.putIfAbsent(id, () => song);
    weights[id] = (weights[id] ?? 0) + weight;
  }

  for (final (index, song) in recent.whereType<Map>().indexed) {
    add(song, 1 / (1 + index / 10));
  }
  for (final song in liked.whereType<Map>()) {
    add(song, 0.6);
  }
  for (final song in inPlaylists.whereType<Map>()) {
    add(song, 0.35);
  }
  for (final song in listened.whereType<Map>()) {
    final seconds = song['seconds'];
    if (seconds is num && seconds > 0) {
      // An hour on one song should not drown out everything else.
      add(song, log(1 + seconds / 60) * 0.6);
    }
  }

  return [
    for (final MapEntry(:key, :value) in weights.entries)
      (value: songs[key]!, weight: value),
  ]..sort((a, b) => b.weight.compareTo(a.weight));
}

/// The artists credited on [song]. Long credits are listed with commas, and
/// guests are added with "feat.".
List<String> splitArtists(Map song) => (song['artist']?.toString() ?? '')
    .split(RegExp(r'\s*,\s*|\s+(?:feat\.?|ft\.?)\s+', caseSensitive: false))
    .map((name) => name.trim())
    .where((name) => name.isNotEmpty)
    .toList();

/// Artists of [songs], favourite first.
List<String> rankArtists(List<Weighted<Map>> songs) {
  final weights = <String, double>{};
  final names = <String, String>{};
  for (final (:value, :weight) in songs) {
    for (final (index, name) in splitArtists(value).take(3).indexed) {
      final key = name.toLowerCase();
      names.putIfAbsent(key, () => name);
      // The first name is usually the one the song is known for.
      weights[key] = (weights[key] ?? 0) + weight / (1 + index * 0.5);
    }
  }
  final keys = weights.keys.toList()
    ..sort((a, b) => weights[b]!.compareTo(weights[a]!));
  return [for (final key in keys) names[key]!];
}

/// Picks [count] different items at random, preferring heavier ones. This
/// keeps recommendations close to the user's taste but new on every visit.
List<T> pickWeighted<T>(List<Weighted<T>> items, int count, {Random? random}) {
  final source = random ?? Random();
  final keyed = [
    for (final (:value, :weight) in items)
      if (weight > 0)
        (value: value, key: pow(source.nextDouble(), 1 / weight).toDouble()),
  ]..sort((a, b) => b.key.compareTo(a.key));
  return [for (final item in keyed.take(count)) item.value];
}
