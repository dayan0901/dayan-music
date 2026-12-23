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

import 'package:musify/services/common_services.dart';
import 'package:musify/services/listening_stats_service.dart';
import 'package:musify/services/taste_profile.dart';

enum SmartPlaylist { onRepeat, mostPlayed, forgottenFavourites, topPicks }

const _maxSongs = 50;
const _forgottenAfter = Duration(days: 21);

/// Liked songs that were not played for a while, or never.
List<Map> findForgottenFavourites({
  required List<dynamic> liked,
  required List<dynamic> recent,
  required DateTime now,
}) {
  final playedLately = {
    for (final song in recent.whereType<Map>())
      if (_readDate(song['lastPlayed']) case final played?
          when now.difference(played) < _forgottenAfter)
        song['ytid'],
  };
  return liked
      .whereType<Map>()
      .where((song) => !playedLately.contains(song['ytid']))
      .toList();
}

DateTime? _readDate(dynamic value) => switch (value) {
  final DateTime date => date,
  final String text => DateTime.tryParse(text),
  final int milliseconds => DateTime.fromMillisecondsSinceEpoch(milliseconds),
  _ => null,
};

/// The current songs of [playlist]; worked out anew each time it is opened.
List<Map> loadSmartPlaylist(SmartPlaylist playlist) {
  final songs = switch (playlist) {
    SmartPlaylist.onRepeat =>
      switch (listeningStatsService.availableMonthKeys.firstOrNull) {
        final month? => listeningStatsService.monthTopSongs(month),
        null => const <Map>[],
      },
    SmartPlaylist.mostPlayed => listeningStatsService.yearTopSongs(),
    SmartPlaylist.forgottenFavourites => findForgottenFavourites(
      liked: userLikedSongsList.value,
      recent: userRecentlyPlayed.value,
      now: DateTime.now(),
    )..shuffle(),
    SmartPlaylist.topPicks => pickWeighted(loadSongTaste(), 30),
  };
  return songs.take(_maxSongs).toList();
}
