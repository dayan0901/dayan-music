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

/// A word as it sounds, more or less. Names in Hindi, Urdu or Punjabi have no
/// fixed spelling in Latin letters: "pyaar" and "pyar", "tu hi" and "tu hee".
String soundOf(String word) =>
    foldDiacritics(word)
        .toLowerCase()
        .replaceAll('ee', 'i')
        .replaceAll('oo', 'u')
        .replaceAll('ou', 'u')
        .replaceAll('ph', 'f')
        .replaceAll('w', 'v')
        .replaceAllMapped(RegExp(r'(\p{L})\1+', unicode: true), (m) => m[1]!)
        .replaceFirstMapped(RegExp(r'(?<=.{3})h$'), (_) => '');

final _notWord = RegExp(r'[^\p{L}\p{M}\p{N}]+', unicode: true);

List<String> _words(String text) => [
  for (final word in text.split(_notWord))
    if (word.isNotEmpty) soundOf(word),
];

/// How many letters differ, up to [most]; more than that is just [most] + 1.
int lettersApart(String a, String b, int most) {
  if ((a.length - b.length).abs() > most) return most + 1;
  var before = List.generate(b.length + 1, (i) => i);
  for (var i = 1; i <= a.length; i++) {
    final row = List.filled(b.length + 1, i);
    var least = i;
    for (var j = 1; j <= b.length; j++) {
      row[j] = min(
        min(row[j - 1], before[j]) + 1,
        before[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1),
      );
      least = min(least, row[j]);
    }
    if (least > most) return most + 1;
    before = row;
  }
  return before.last;
}

double _wordScore(String wanted, List<String> words, {required bool isLast}) {
  var best = 0.0;
  for (final (index, word) in words.indexed) {
    final early = index == 0 ? 0.15 : 0.0;
    if (word == wanted) {
      best = max(best, 1 + early);
    } else if (word.startsWith(wanted) && (isLast || wanted.length >= 3)) {
      // The last word may still be typed.
      best = max(best, 0.8 + early);
    } else if (wanted.length >= 4) {
      final most = wanted.length >= 7 ? 2 : 1;
      if (lettersApart(wanted, word, most) <= most) best = max(best, 0.6);
    }
  }
  return best;
}

/// Words that were worked out before, as this runs with every letter typed.
final _known = <String, ({List<String> title, List<String> artist})>{};

/// Finds [query] in the user's own [songs], also when it is misspelt or not
/// finished. Songs that come first in [songs] win when others fit as well.
List<Map> searchLibrary(String query, Iterable<Map> songs, {int limit = 4}) {
  final wanted = _words(query);
  // One or two letters fit almost everything.
  if (wanted.join().length < 2) return const [];

  final found = <({Map song, double score})>[];
  final seen = <String>{};
  for (final (place, song) in songs.indexed) {
    final id = song['ytid']?.toString() ?? '';
    if (id.isEmpty || !seen.add(id)) continue;
    final name = '${song['title'] ?? ''}\n${song['artist'] ?? ''}';
    final (:title, :artist) = _known[name] ??= (
      title: _words(song['title']?.toString() ?? ''),
      artist: _words(song['artist']?.toString() ?? ''),
    );
    var score = 0.0;
    var isComplete = true;
    for (final (index, word) in wanted.indexed) {
      final isLast = index == wanted.length - 1;
      final best = max(
        _wordScore(word, title, isLast: isLast),
        _wordScore(word, artist, isLast: isLast) * 0.9,
      );
      if (best == 0) {
        isComplete = false;
        break;
      }
      score += best;
    }
    if (!isComplete) continue;
    found.add((
      song: song,
      score: score / wanted.length - min(place, 200) / 1000,
    ));
  }
  found.sort((a, b) => b.score.compareTo(a.score));
  return [for (final item in found.take(limit)) item.song];
}
