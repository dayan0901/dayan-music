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

final _brackets = RegExp(r'\s*[\(\[【{][^\)\]】}]*[\)\]】}]');
final _uploadNoise = RegExp(
  r'\b(?:official|lyrical|lyrics?|full|video|audio|music video|song|hd|4k|visuali[sz]er|remastered(?: \d{4})?)\b',
  caseSensitive: false,
);
// Emoji and symbols, which some voices read out by name.
final _symbols = RegExp(r'[^\p{L}\p{M}\p{N}\s\x27’&.,!?:-]', unicode: true);
final _devanagari = RegExp(r'[\u0900-\u097F]');

String _speakable(String text) {
  final main = text.split('|').first.replaceAll(_brackets, '');
  final withoutNoise = main.replaceAll(_uploadNoise, '').trim();
  // A song can really be called "Video"; keep the name then.
  return (withoutNoise.isEmpty ? main : withoutNoise)
      .replaceAll(_symbols, ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAll(RegExp(r'^[\s\-:,]+|[\s\-:,]+$'), '');
}

Set<String> _words(String text) => text
    .toLowerCase()
    .split(RegExp(r'[^\p{L}\p{M}\p{N}]+', unicode: true))
    .where((word) => word.length > 1)
    .toSet();

/// What to say for a song, with the language to say it in.
///
/// [query] is what the user searched for. Uploads named "Song - Artist" get
/// the two swapped; when the search matches only the "artist", the order is
/// uncertain and the names are read without "by".
({String name, String text, String languageTag}) songAnnouncement({
  required String title,
  required String artist,
  String? query,
  bool preferHindi = false,
}) {
  final spokenTitle = _speakable(title);
  // Long credit lists are tiring to listen to.
  final spokenArtist = _speakable(
    artist.replaceAll(RegExp(r'\s*-\s*topic$', caseSensitive: false), ''),
  ).split(RegExp(r'\s*,\s*')).take(2).join(' and ');

  final wanted = _words(query ?? '');
  final isMaybeSwapped =
      wanted.isNotEmpty &&
      wanted.intersection(_words(spokenTitle)).isEmpty &&
      wanted.intersection(_words(spokenArtist)).isNotEmpty;

  final isHindi = preferHindi || _devanagari.hasMatch(spokenTitle);
  final name = spokenArtist.isEmpty
      ? spokenTitle
      : isHindi || isMaybeSwapped
      ? '$spokenTitle, $spokenArtist'
      : '$spokenTitle by $spokenArtist';
  return isHindi
      ? (name: name, text: 'अब चल रहा है, $name', languageTag: 'hi-IN')
      : (name: name, text: 'Now playing $name', languageTag: 'en-IN');
}
