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

import 'package:musify/main.dart';
import 'package:musify/services/content_filter.dart';
import 'package:musify/services/home_cache.dart';
import 'package:musify/services/profile_service.dart';
import 'package:musify/services/proxy_manager.dart';
import 'package:musify/services/spoken/archive_books.dart';
import 'package:musify/services/spoken/spoken_word.dart';
import 'package:musify/services/web/web_music.dart';
import 'package:musify/services/web/web_podcasts.dart';
import 'package:musify/utilities/formatter.dart';
import 'package:musify/utilities/platform_utils.dart';

/// What podcasts are about. The words are what is searched for.
enum PodcastTopic {
  stories('storytelling podcast full episode'),
  motivation('motivation self improvement podcast'),
  urduHindi('urdu hindi podcast full episode'),
  science('science explained podcast'),
  trueCrime('true crime podcast full episode', isForAdults: true),
  history('history podcast full episode'),
  technology('technology ai podcast'),
  business('business startup podcast interview'),
  faith('islamic podcast full episode'),
  health('health mind podcast'),
  comedy('funny comedy podcast full episode', isForAdults: true),
  sport('sports podcast full episode');

  const PodcastTopic(this.words, {this.isForAdults = false});

  final String words;

  /// Left out when explicit content is hidden.
  final bool isForAdults;
}

/// Books that are read on YouTube, for languages LibriVox hardly has.
const _spokenStories = 'urdu hindi audiobook full kahani';

/// A video as an episode: the channel is the show, and the title stays whole.
Map<String, dynamic> episodeFrom({
  required String id,
  required String title,
  required String show,
  String? showId,
  int? seconds,
  String? topic,
  SpokenKind kind = SpokenKind.podcast,
}) => {
  ...songLayoutFrom(id: id, videoTitle: title, author: show, artistId: showId),
  'title': title.trim(),
  'artist': show.trim(),
  'duration': seconds,
  'spoken': kind.name,
  'topic': ?topic,
};

/// Longer spoken programmes for [words].
Future<List<Map<String, dynamic>>> searchEpisodes(
  String words, {
  String? topic,
  SpokenKind kind = SpokenKind.podcast,
  Duration shortest = const Duration(minutes: 8),
  int limit = 20,
}) async {
  // A browser may not search YouTube, so it has a list. Audius has shows too.
  if (isWeb) {
    final podcasts = await webPodcasts;
    if (topic != null) {
      return podcasts
          .about(topic, kind: kind, now: DateTime.now())
          .where((episode) => !isFilteredOut(episode))
          .take(limit)
          .toList();
    }
    return [
      ...podcasts
          .search(words, kind: kind)
          .where((episode) => !isFilteredOut(episode))
          .take(limit),
      for (final show in await searchAudius(words))
        if ((show['duration'] as int) >= shortest.inSeconds)
          {...show, 'spoken': kind.name},
    ];
  }
  final videos = await ytClient.search
      .search(words)
      .timeout(const Duration(seconds: 15));
  return [
    for (final video in videos)
      if (!video.isLive && (video.duration ?? Duration.zero) >= shortest)
        episodeFrom(
          id: video.id.toString(),
          title: video.title,
          show: video.author,
          showId: video.channelId.toString(),
          seconds: video.duration?.inSeconds,
          topic: topic,
          kind: kind,
        ),
  ].where((episode) => !isFilteredOut(episode)).take(limit).toList();
}

/// Topics in the order the user likes them, new ones behind.
List<T> topicsByTaste<T extends Enum>(Iterable<T> topics, SpokenTaste taste) {
  final all = topics.toList();
  double score(T topic) =>
      (taste.topics[topic.name] ?? 0) * 10 - all.indexOf(topic) * 0.1;
  return [...all]..sort((a, b) => score(b).compareTo(score(a)));
}

List<PodcastTopic> get podcastTopics => topicsByTaste(
  PodcastTopic.values.where(
    (topic) => !topic.isForAdults || !hideExplicit.value,
  ),
  spokenLibrary.tasteFor(SpokenKind.podcast),
);

List<BookGenre> get bookGenres => topicsByTaste(
  BookGenre.values.where(
    (genre) => genre != BookGenre.horror || !hideExplicit.value,
  ),
  spokenLibrary.tasteFor(SpokenKind.book),
);

Future<List<Map<String, dynamic>>> _cached(
  String key,
  Future<List<Map<String, dynamic>>> Function() load, {
  bool refresh = false,
}) async {
  final items = await loadWithHomeCache<List<Map<String, dynamic>>>(
    'spoken_$key',
    refresh: refresh,
    load: () async {
      final items = await load();
      return items.isEmpty ? null : items;
    },
    encode: (items) => items,
    decode: (stored) => stored is! List || stored.isEmpty
        ? null
        : [
            for (final item in stored)
              if (item is Map && isSpoken(item) && !isFilteredOut(item))
                Map<String, dynamic>.from(item),
          ],
  );
  return [
    for (final item in items ?? const <Map<String, dynamic>>[])
      if (!spokenLibrary.isHidden(item)) item,
  ];
}

Future<List<Map<String, dynamic>>> loadPodcastTopic(
  PodcastTopic topic, {
  bool refresh = false,
}) => _cached(
  'podcast_${topic.name}',
  () => searchEpisodes(topic.words, topic: topic.name),
  refresh: refresh,
);

Future<List<Map<String, dynamic>>> loadBookGenre(
  BookGenre genre, {
  bool refresh = false,
}) => _cached(
  'book_${genre.name}',
  () => popularBooks(genre: genre),
  refresh: refresh,
);

/// Popular books in the language of the app, when it is not English.
Future<List<Map<String, dynamic>>> loadBooksIn(
  String language, {
  bool refresh = false,
}) => _cached(
  'book_in_$language',
  () => popularBooks(language: language),
  refresh: refresh,
);

/// Stories in Urdu and Hindi.
Future<List<Map<String, dynamic>>> loadUrduStories({bool refresh = false}) =>
    _cached(
      'book_urdu',
      () => searchEpisodes(
        _spokenStories,
        kind: SpokenKind.book,
        topic: 'urduHindi',
        shortest: const Duration(minutes: 12),
      ),
      refresh: refresh,
    );

Future<List<Map<String, dynamic>>> _quietly(
  Future<List<Map<String, dynamic>>> list,
) async {
  try {
    return await list;
  } catch (e, stackTrace) {
    logger.log('Spoken list failed', error: e, stackTrace: stackTrace);
    return const [];
  }
}

/// Picks for the user: more of the shows and authors they stay with, more on
/// the same subjects, and something from what most people like.
Future<List<Map<String, dynamic>>> loadSpokenForYou(
  SpokenKind kind, {
  bool refresh = false,
}) async {
  final taste = spokenLibrary.tasteFor(kind);
  final List<Future<List<Map<String, dynamic>>>> lists;
  if (kind == SpokenKind.podcast) {
    final topics = topicsByTaste(podcastTopics, taste);
    lists = [
      for (final show in taste.bestMakers(3))
        _cached(
          'show_$show',
          () => searchEpisodes('$show podcast'),
          refresh: refresh,
        ),
      for (final topic in topics.take(taste.isEmpty ? 5 : 3))
        loadPodcastTopic(topic, refresh: refresh),
    ];
  } else {
    final genres = topicsByTaste(bookGenres, taste);
    lists = [
      for (final author in taste.bestMakers(2))
        _cached('author_$author', () => booksBy(author), refresh: refresh),
      if (taste.isEmpty)
        _cached('book_popular', popularBooks, refresh: refresh),
      for (final genre in genres.take(taste.isEmpty ? 2 : 3))
        loadBookGenre(genre, refresh: refresh),
      if (taste.topics.containsKey('urduHindi')) loadUrduStories(),
    ];
  }
  final loaded = await Future.wait(lists.map(_quietly));
  return rankSpoken(loaded, taste);
}

Future<List<Map<String, dynamic>>> searchSpoken(
  SpokenKind kind,
  String words,
) async {
  if (kind == SpokenKind.podcast) return searchEpisodes('$words podcast');
  final found = await Future.wait([
    _quietly(searchBooks(words)),
    _quietly(
      searchEpisodes(
        '$words audiobook',
        kind: SpokenKind.book,
        shortest: const Duration(minutes: 20),
        limit: 10,
      ),
    ),
  ]);
  return [...found.first, ...found.last];
}
