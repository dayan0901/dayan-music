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
import 'package:musify/services/content_filter.dart';
import 'package:musify/services/mood_mixes.dart';
import 'package:musify/services/proxy_manager.dart';
import 'package:musify/services/song_assistant.dart';
import 'package:musify/services/taste_feedback.dart';
import 'package:musify/services/taste_profile.dart';
import 'package:musify/services/web/web_music.dart';
import 'package:musify/utilities/formatter.dart';
import 'package:musify/utilities/platform_utils.dart';

/// What the assistant offers besides finding a song. Everything is worked out
/// on the phone from the user's own listening, so nothing costs money.
enum AssistantActivity {
  mix,
  artists,
  playlist,
  podcasts,
  listening,
  improve,
  deepDive;

  /// The activity behind a request such as "make me a party playlist", or
  /// null when it is something else.
  static AssistantActivity? fromRequest(String request) {
    final text = request.toLowerCase().trim();
    for (final (pattern, activity) in [
      (r'\bpodcasts?\b', podcasts),
      (r'^(?:make|build|create|banao)\b.*\bplaylist\b', playlist),
      (r'\bplaylist banao\b', playlist),
      (r'\b(?:new|discover|find) artists?\b', artists),
      (r'\bmy (?:stats|listening|top songs|favou?rite songs)\b', listening),
      (r'\b(?:improve|better) (?:my )?recommendations?\b', improve),
      (r'\b(?:about|tell me about) this song\b', deepDive),
    ]) {
      if (RegExp(pattern).hasMatch(text)) return activity;
    }
    return null;
  }
}

/// Songs from [songs] by artists the user does not know well yet, one each.
List<Map> newArtists(Iterable<Map> songs, List<String> known, {int limit = 8}) {
  final skipped = {for (final name in known) name.toLowerCase()};
  return [
    for (final song in songs)
      if (splitArtists(song).firstOrNull case final name?)
        if (skipped.add(name.toLowerCase())) song,
  ].take(limit).toList();
}

/// Artists the user may like, each with a song to start with.
Future<List<Map>> discoverArtists() async {
  final taste = loadSongTaste();
  final seeds = pickWeighted([
    for (final (:value, :weight) in taste.take(12))
      (value: value, weight: weight),
  ], 3);
  final related = await Future.wait([
    for (final seed in seeds) getSongsRelatedTo(seed),
  ]);
  final songs = related.expand((songs) => songs).whereType<Map>().toList();
  return newArtists(
    songs.isEmpty ? (await loadSurprise()).discover : songs,
    rankArtists(taste).take(12).toList(),
  );
}

/// Songs for a new playlist about [mood], or about one [artist].
Future<List<Map>> songsForPlaylist({
  Mood? mood,
  String? artist,
  required int count,
}) async {
  final songs = artist != null
      ? await findMix('$artist songs', limit: count * 2)
      : mood == null
      ? (await loadSurprise(refresh: true)).without(tasteFeedback.value).all
      : (await loadMood(mood, refresh: true)).without(tasteFeedback.value).all;
  final result = [...songs];
  // A new user's page can be short.
  if (result.length < count && mood != null) {
    final ids = {for (final song in result) song['ytid']};
    result.addAll([
      for (final song in await findMix(mood.search, limit: count))
        if (ids.add(song['ytid'])) song,
    ]);
  }
  return result.where((song) => !isFilteredOut(song)).take(count).toList();
}

/// What is left of a request such as "find me a podcast about space".
String podcastTopic(String request) => request
    .replaceAll(
      RegExp(
        r'\b(?:find|play|search|show|give|me|some|an?|the|any|please|podcasts?|about|on|for)\b',
        caseSensitive: false,
      ),
      ' ',
    )
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

/// Longer spoken programmes about [topic].
Future<List<Map<String, dynamic>>> findPodcasts(String topic) async {
  // Audius has shows too, and a browser may not search YouTube.
  if (isWeb) return searchAudius('$topic podcast');
  final videos = await ytClient.search
      .search('$topic podcast')
      .timeout(const Duration(seconds: 15));
  return [
    for (final video in videos)
      if (!video.isLive && (video.duration ?? Duration.zero).inMinutes >= 8)
        returnSongLayout(0, video),
  ].where((episode) => !isFilteredOut(episode)).take(12).toList();
}

/// A look back at what the user listened to.
class ListeningSummary {
  const ListeningSummary({
    required this.minutes,
    required this.songs,
    required this.artists,
  });

  /// From songs with their listening time in `seconds`.
  factory ListeningSummary.of(List<Map> listened, {int? totalSeconds}) {
    final byArtist = <String, double>{};
    var sum = 0;
    for (final song in listened) {
      final seconds = song['seconds'] is num
          ? (song['seconds'] as num).toInt()
          : 0;
      sum += seconds;
      final artist = splitArtists(song).firstOrNull;
      if (artist != null) {
        byArtist[artist] = (byArtist[artist] ?? 0) + seconds;
      }
    }
    final artists = byArtist.keys.toList()
      ..sort((a, b) => byArtist[b]!.compareTo(byArtist[a]!));
    return ListeningSummary(
      minutes: ((totalSeconds ?? sum) / 60).round(),
      songs: listened.take(5).toList(),
      artists: artists.take(3).toList(),
    );
  }

  final int minutes;
  final List<Map> songs;
  final List<String> artists;

  bool get isEmpty => minutes < 1 || songs.isEmpty;
}

/// Songs to ask the user's opinion on: some they may like, all of them new.
Future<List<Map>> songsToRate() async {
  final page = (await loadSurprise(refresh: true)).without(tasteFeedback.value);
  final liked = {
    for (final song in userLikedSongsList.value.whereType<Map>()) song['ytid'],
  };
  return (page.discover.isEmpty ? page.all : page.discover)
      .where((song) => !liked.contains(song['ytid']))
      .take(6)
      .toList()
    ..shuffle(Random());
}

/// Moves songs the user is likely to mean up a little. Search results keep
/// their order otherwise, as the search engine knows best what fits the words.
List<T> rankForUser<T>(
  List<T> results, {
  required List<String> favouriteArtists,
  required Set<String> likedIds,
}) {
  final favourites = {for (final name in favouriteArtists) name.toLowerCase()};
  double place(int index) {
    final song = results[index];
    if (song is! Map) return index.toDouble();
    var place = index.toDouble();
    if (likedIds.contains(song['ytid']?.toString())) place -= 3.5;
    if (splitArtists(song)
        .any((name) => favourites.contains(name.toLowerCase()))) {
      place -= 2.5;
    }
    return place;
  }

  final order = List.generate(results.length, (index) => index)
    ..sort((a, b) {
      final byPlace = place(a).compareTo(place(b));
      return byPlace != 0 ? byPlace : a.compareTo(b);
    });
  return [for (final index in order) results[index]];
}

/// [rankForUser] with what the app knows about the user.
List<T> personalised<T>(List<T> results) {
  try {
    return rankForUser(
      results,
      favouriteArtists: rankArtists(loadSongTaste()).take(10).toList(),
      likedIds: {
        for (final song in userLikedSongsList.value.whereType<Map>())
          song['ytid'].toString(),
      },
    );
  } catch (e, stackTrace) {
    logger.log('Ranking failed', error: e, stackTrace: stackTrace);
    return results;
  }
}
