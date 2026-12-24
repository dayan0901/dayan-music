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

import 'package:musify/services/profile_service.dart';

/// Titles that say themselves that a song is for adults. The mark that music
/// services give to explicit songs finds most others.
final _adultTitle = RegExp(
  r'\b(?:18|21)\s*\+|'
  r'\b(?:explicit|uncensored|dirty\s+version|xxx+|nsfw|'
  r'porn\w*|sex|sexy|sexual|nudes?|naked|strip(?:per|tease)|hot\s+video|'
  r'f+u+c+k\w*|f\*+k?\w*|bitch\w*|b\*+ch|shit\w*|sh\*t|pussy|dick|wap|'
  r'horny|slut\w*|whore\w*|ass\s*hole|motherf\w*)\b',
  caseSensitive: false,
);

/// "Clean" versions are made to be fine for everyone.
final _cleanTitle = RegExp(
  r'\b(?:clean\s+(?:version|edit|lyrics)|\(clean\)|radio\s+edit)\b',
  caseSensitive: false,
);

/// Whether [song] is marked or named as explicit. No list knows every song,
/// so this is a help and not a guarantee.
bool isExplicitSong(Map song) {
  final title = song['title']?.toString() ?? '';
  if (_cleanTitle.hasMatch(title)) return false;
  return song['isExplicit'] == true || _adultTitle.hasMatch(title);
}

/// Whether the filter keeps [song] away from the user.
bool isFilteredOut(dynamic song) =>
    hideExplicit.value && song is Map && isExplicitSong(song);

String _plain(String text) =>
    text.toLowerCase().replaceAll(RegExp(r'[^\p{L}\p{N}]', unicode: true), '');

/// Removes the songs from [songs] that [explicit] lists, a list of what the
/// music catalogue marks as explicit for the same search.
List<T> withoutExplicit<T>(
  Iterable<T> songs,
  List<({String id, String title, String artist})> explicit,
) => songs.where((song) {
  if (song is! Map) return true;
  if (isExplicitSong(song)) return false;
  if (_cleanTitle.hasMatch(song['title']?.toString() ?? '')) return true;
  final title = _plain(song['title']?.toString() ?? '');
  final names = _plain('${song['artist']} ${song['videoAuthor']} $title');
  return !explicit.any((other) {
    if (song['ytid'] == other.id) return true;
    final otherTitle = _plain(other.title);
    final otherArtist = _plain(other.artist);
    return otherTitle.isNotEmpty &&
        otherArtist.isNotEmpty &&
        title.contains(otherTitle) &&
        names.contains(otherArtist);
  });
}).toList();
