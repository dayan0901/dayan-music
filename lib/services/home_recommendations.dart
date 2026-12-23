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

import 'package:musify/main.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/services/playlists_manager.dart';
import 'package:musify/services/taste_feedback.dart';
import 'package:musify/services/taste_profile.dart';

/// One row of the home screen, e.g. "More from Arijit Singh".
class SongShelfData {
  const SongShelfData(this.basedOn, this.songs);

  /// The song title or artist name the row was built from.
  final String basedOn;
  final List<Map<String, dynamic>> songs;

  Map<String, dynamic> toStorage() => {'basedOn': basedOn, 'songs': songs};

  static SongShelfData? fromStorage(dynamic stored) {
    if (stored is! Map || stored['songs'] is! List) return null;
    final songs = tasteFeedback.value.visible(_songs(stored['songs'] as List));
    if (songs.isEmpty) return null;
    return SongShelfData(stored['basedOn']?.toString() ?? '', songs);
  }
}

const _shelfSize = 12;
const _artistsShown = 10;

String _artistOf(Map song) => song['artist']?.toString().trim() ?? '';

List<Map<String, dynamic>> _songs(Iterable<dynamic> source) =>
    source.whereType<Map>().map(Map<String, dynamic>.from).toList();

/// Songs related to the most recent play.
Future<SongShelfData?> loadBecauseYouPlayed() async {
  final last = userRecentlyPlayed.value.whereType<Map>().firstOrNull;
  if (last == null) return null;
  final songs = _songs(await getSongsRelatedTo(last)).take(_shelfSize).toList();
  if (songs.isEmpty) return null;
  return SongShelfData(last['title']?.toString() ?? '', songs);
}

/// Songs that fit one of the user's own or liked playlists.
Future<SongShelfData?> loadBasedOnPlaylist() async {
  final playlists = [
    ...getUserCustomPlaylists(),
    ...userLikedPlaylists.value.where((p) => !isArtistPlaylist(p)),
  ]..shuffle();

  // A few attempts, as some liked playlists have no songs loaded.
  for (final playlist in playlists.take(3)) {
    final id = playlist['ytid']?.toString() ?? '';
    if (id.isEmpty) continue;
    var songs = playlist['list'] as List? ?? const [];
    if (songs.isEmpty) {
      songs =
          (await getPlaylistInfoForWidget(id))?['list'] as List? ?? const [];
    }
    if (songs.isEmpty) continue;
    final picks = _songs(await getRecommendedSongsForPlaylist(id, songs))
        .take(_shelfSize)
        .toList();
    if (picks.isNotEmpty) {
      return SongShelfData(playlist['title']?.toString() ?? '', picks);
    }
  }
  return null;
}

/// Songs by one of the user's favourite artists that were not played recently.
Future<SongShelfData?> loadMoreFromFavouriteArtist() async {
  final favourites = rankArtists(loadSongTaste());
  if (favourites.isEmpty) return null;

  // Rotate between the top artists so the row changes between visits.
  final artist = favourites[Random().nextInt(min(3, favourites.length))];
  final recentIds = {
    for (final song in userRecentlyPlayed.value.whereType<Map>()) song['ytid'],
  };
  final songs = _songs(await fetchSongsList('$artist songs'))
      .where((song) {
        final seconds = song['duration'];
        final isSong = seconds is! int || (seconds >= 60 && seconds <= 600);
        return isSong && !recentIds.contains(song['ytid']);
      })
      .take(_shelfSize)
      .toList();
  return songs.isEmpty ? null : SongShelfData(artist, songs);
}

/// Mixes favourite artists with the artists behind [related] songs, which are
/// usually new to the user.
List<String> pickArtistNames(List<String> favourites, List<dynamic> related) {
  final seen = <String>{};
  final result = <String>[];
  void add(String name) {
    if (name.isNotEmpty && seen.add(name.toLowerCase())) result.add(name);
  }

  favourites.take(4).forEach(add);
  related.whereType<Map>().map(_artistOf).forEach(add);
  favourites.skip(4).forEach(add);
  return result;
}

Future<List<Map<String, dynamic>>> loadArtistsForYou(
  Future<List> recommendedSongs,
) async {
  final names = pickArtistNames(
    rankArtists(loadSongTaste()),
    await recommendedSongs,
  );

  // Look up a few extra: names taken from video titles do not always resolve.
  final matches = await Future.wait(
    names.take(_artistsShown + 4).map((name) async {
      try {
        return (await searchArtists(name, limit: 1)).firstOrNull;
      } catch (e, stackTrace) {
        logger.log('Artist lookup failed', error: e, stackTrace: stackTrace);
        return null;
      }
    }),
  );

  final seen = <String>{};
  return [
    for (final artist in matches.nonNulls)
      if (seen.add(artist['ytid']?.toString() ?? '')) artist,
  ].take(_artistsShown).toList();
}
