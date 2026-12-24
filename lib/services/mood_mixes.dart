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
import 'dart:math';

import 'package:musify/main.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/services/data_manager.dart';
import 'package:musify/services/lyrics/lyrics_query.dart';
import 'package:musify/services/mood_guide.dart';
import 'package:musify/services/playlists_manager.dart';
import 'package:musify/services/song_assistant.dart';
import 'package:musify/services/taste_feedback.dart';
import 'package:musify/services/taste_profile.dart';

/// A feeling to build a page of songs for. [search] is added to an artist's
/// name; [words] in a title hint that a song fits.
enum Mood {
  romantic('romantic songs', {
    'love', 'romantic', 'ishq', 'pyaar', 'pyar', 'mohabbat', 'dil', 'jaan',
    'sanam', 'heart', 'kiss', 'perfect', //
  }),
  party('party dance songs', {
    'party', 'dance', 'club', 'dj', 'nachle', 'naach', 'beat', 'remix', //
  }),
  sad('sad songs', {
    'sad', 'alone', 'breakup', 'tears', 'cry', 'judaai', 'bewafa', 'dard',
    'broken', 'goodbye', //
  }),
  workout('energetic workout songs', {
    'workout', 'gym', 'power', 'run', 'fight', 'warrior', 'champion', //
  }),
  chill('chill songs', {'chill', 'lofi', 'acoustic', 'unplugged', 'soft'}),
  focus('soft lofi songs', {'lofi', 'instrumental', 'piano', 'focus'}),
  throwback('old hit songs', {'classic', 'retro', '90s', '80s', '2000s'});

  const Mood(this.search, this.words);

  final String search;
  final Set<String> words;

  /// The mood behind a request such as "romantic songs".
  static Mood? fromRequest(String query) {
    final text = query.toLowerCase();
    for (final (pattern, mood) in [
      (RegExp(r'^(?:romantic|love|रोमांटिक)\b'), Mood.romantic),
      (RegExp(r'^(?:party|dance|पार्टी)\b'), Mood.party),
      (RegExp('^(?:sad|उदास|दर्द भरे)'), Mood.sad),
      (RegExp(r'^(?:workout|gym|motivational)\b'), Mood.workout),
      (RegExp(r'^(?:chill|relaxing|calm|acoustic)\b'), Mood.chill),
      (RegExp(r'^(?:focus|study|sleep|lofi|lo-fi)\b'), Mood.focus),
    ]) {
      // "romantic punjabi songs" asks for more than the mood.
      if (pattern.hasMatch(text) && text.split(' ').length <= 2) return mood;
    }
    return null;
  }
}

/// Songs by one artist that fit a page, shown as a card in its grid.
class ArtistMix {
  const ArtistMix(this.artist, this.songs);

  final String artist;
  final List<Map> songs;
}

/// Everything on a page of recommendations.
class SongCollection {
  const SongCollection({
    this.yours = const [],
    this.discover = const [],
    this.mixes = const [],
  });

  factory SongCollection.fromStorage(Map stored) {
    List<Map> songs(dynamic value) =>
        value is List ? value.whereType<Map>().toList() : const [];
    return SongCollection(
      yours: songs(stored['yours']),
      discover: songs(stored['discover']),
      mixes: [
        for (final mix in songs(stored['mixes']))
          ArtistMix(mix['artist']?.toString() ?? '', songs(mix['songs'])),
      ],
    );
  }

  /// Songs the user already plays, likes or keeps in a playlist.
  final List<Map> yours;

  /// Songs that are new to the user.
  final List<Map> discover;
  final List<ArtistMix> mixes;

  bool get isEmpty => yours.isEmpty && discover.isEmpty;

  /// Known and new songs taking turns, for playing the whole page.
  List<Map> get all => takeTurns([yours, discover]);

  Map<String, dynamic> toStorage() => {
    'yours': yours,
    'discover': discover,
    'mixes': [
      for (final mix in mixes) {'artist': mix.artist, 'songs': mix.songs},
    ],
  };

  SongCollection without(TasteFeedback feedback) => SongCollection(
    yours: feedback.visible(yours),
    discover: feedback.visible(discover),
    mixes: [
      for (final mix in mixes)
        if (feedback.visible(mix.songs) case final songs when songs.isNotEmpty)
          ArtistMix(mix.artist, songs),
    ],
  );
}

/// Merges [lists] by taking one item from each in turn, so that no artist
/// fills the start of a page.
List<Map> takeTurns(List<List<Map>> lists) {
  final seen = <String>{};
  final longest = lists.fold(0, (length, list) => max(length, list.length));
  return [
    for (var i = 0; i < longest; i++)
      for (final list in lists)
        if (i < list.length && seen.add(list[i]['ytid'].toString())) list[i],
  ];
}

String _plain(String text) =>
    foldDiacritics(text)
        .replaceAll(RegExp(r'[^\p{L}\p{M}\p{N}]+', unicode: true), ' ')
        .trim();

String _titleKey(Map song) =>
    _plain(cleanTitle(song['title']?.toString() ?? ''));

/// Whether [artist] is named anywhere on a search result.
bool isByArtist(Map song, String artist) {
  final name = _plain(artist);
  return name.isNotEmpty &&
      ['title', 'artist', 'videoAuthor']
          .map((field) => ' ${_plain(song[field]?.toString() ?? '')} ')
          .any((text) => text.contains(' $name '));
}

/// Builds a page from the user's [taste] and what a search found for each
/// favourite artist. A known song fits when that search also found it, or when
/// its title contains one of [words].
SongCollection buildCollection({
  required List<Weighted<Map>> taste,
  required Map<String, List<Map>> found,
  Set<String> words = const {},
  Set<String> fittingIds = const {},
  bool keepAllKnown = false,
}) {
  final foundIds = <String>{};
  final foundTitles = <String>{};
  for (final song in found.values.expand((songs) => songs)) {
    foundIds.add(song['ytid'].toString());
    foundTitles.add(_titleKey(song));
  }

  bool fits(Map song) {
    final id = song['ytid'].toString();
    if (keepAllKnown || foundIds.contains(id) || fittingIds.contains(id)) {
      return true;
    }
    final title = _titleKey(song);
    return (title.length > 2 && foundTitles.contains(title)) ||
        title.split(' ').any(words.contains);
  }

  final known = [for (final item in taste) item.value];
  final knownIds = {for (final song in known) song['ytid'].toString()};
  final knownTitles = {for (final song in known) _titleKey(song)};
  final yours = known.where(fits).take(25).toList();

  // Other uploads of a song the user knows are not a discovery.
  final fresh = {
    for (final MapEntry(key: artist, value: songs) in found.entries)
      artist: _uniqueTitles(songs)
          .where(
            (song) =>
                !knownIds.contains(song['ytid'].toString()) &&
                !knownTitles.contains(_titleKey(song)),
          )
          .toList(),
  };

  return SongCollection(
    yours: yours,
    discover: takeTurns(fresh.values.toList()).take(30).toList(),
    mixes: [
      for (final MapEntry(key: artist, value: songs) in fresh.entries)
        if (takeTurns([
              yours.where((song) => isByArtist(song, artist)).toList(),
              songs,
            ])
            case final mix when mix.length >= 4)
          ArtistMix(artist, mix),
    ],
  );
}

List<Map> _uniqueTitles(List<Map> songs) {
  final seen = <String>{};
  return songs.where((song) => seen.add(_titleKey(song))).toList();
}

/// Channels that upload for many artists. They are not anyone's favourite
/// artist, even when most of a user's songs come from them.
const _labels = {
  't series', 'sony music india', 'zee music company', 'tips official',
  'saregama music', 'yrf', 'speed records', 'eros now music', 'shemaroo',
  'desi music factory', 'white hill music', 'geet mp3', 'jjust music',
  'various artists', //
};

Future<List<String>>? _favouriteArtists;
String? _favouritesKey;

/// The user's favourite artists, checked against YouTube Music. Names read
/// from video titles are sometimes a song title or a channel instead.
Future<List<String>> loadFavouriteArtists({int limit = 6}) {
  final names = rankArtists(loadSongTaste())
      .where((name) => !_labels.contains(_plain(name)))
      .take(limit * 2)
      .toList();
  final key = names.join('|');
  if (_favouritesKey == key && _favouriteArtists != null) {
    return _favouriteArtists!;
  }
  _favouritesKey = key;
  return _favouriteArtists = _verify(names, limit);
}

Future<List<String>> _verify(List<String> names, int limit) async {
  final verified = await Future.wait(
    names.map((name) async {
      try {
        final match = (await searchArtists(name, limit: 1)).firstOrNull;
        final title = match?['title']?.toString() ?? '';
        final isSame =
            _plain(title) == _plain(name) || isByArtist({'title': name}, title);
        return title.isNotEmpty && isSame ? title : null;
      } catch (e, stackTrace) {
        logger.log('Artist check failed', error: e, stackTrace: stackTrace);
        return null;
      }
    }),
  );
  final result = verified.nonNulls.toSet().take(limit).toList();
  // Without an answer the unchecked names are still the best guess.
  return result.isEmpty ? names.take(limit).toList() : result;
}

Future<Map<String, List<Map>>> _searchEach(
  List<String> artists,
  String search,
) async {
  final results = await Future.wait(
    artists.map((artist) async {
      try {
        final songs = await findSingleSongs('$artist $search');
        return songs.where((song) => isByArtist(song, artist)).toList();
      } catch (e, stackTrace) {
        logger.log('Mood search failed', error: e, stackTrace: stackTrace);
        return const <Map>[];
      }
    }),
  );
  return {
    for (final (index, artist) in artists.indexed)
      if (results[index].isNotEmpty) artist: results[index],
  };
}

const _cacheAge = Duration(hours: 12);

/// Returns a stored page when there is a recent one, else builds it anew.
Future<SongCollection> _cached(
  String key,
  Future<SongCollection> Function() build, {
  required bool refresh,
}) async {
  final cacheKey = 'collection_v2_$key';
  if (!refresh) {
    final stored = await getData('cache', cacheKey, cachingDuration: _cacheAge);
    if (stored is Map) return SongCollection.fromStorage(stored);
  }
  final collection = await build();
  if (!collection.isEmpty) {
    unawaited(addOrUpdateData<Map>('cache', cacheKey, collection.toStorage()));
  }
  return collection;
}

/// Songs for [mood], picked around the artists and songs the user likes.
Future<SongCollection> loadMood(Mood mood, {bool refresh = false}) =>
    _cached('mood_${mood.name}', refresh: refresh, () async {
      final artists = await loadFavouriteArtists();
      final found = await _searchEach(artists, mood.search);
      if (found.isEmpty) {
        // Nothing is known about a new user yet.
        return SongCollection(discover: await findMix(mood.search));
      }
      final page = buildCollection(
        taste: loadSongTaste(),
        found: found,
        words: mood.words,
        fittingIds: moodGuide.habits.enjoyedIn(mood.name),
      );
      return _withMoreLikeYours(page, mood);
    });

/// Adds new songs like those the user plays for this [mood]: someone's sad
/// songs may be slow ghazals and someone else's loud rock.
Future<SongCollection> _withMoreLikeYours(
  SongCollection page,
  Mood mood,
) async {
  if (!canLearnMood || page.yours.isEmpty) return page;
  final enjoyed = moodGuide.habits.enjoyedIn(mood.name);
  final seeds = [
    ...page.yours.where((song) => enjoyed.contains(song['ytid'].toString())),
    ...page.yours.where((song) => !enjoyed.contains(song['ytid'].toString())),
  ];
  final alike = await moodGuide.songsLike(
    seeds,
    knownIds: {for (final song in page.yours) song['ytid'].toString()},
  );
  return SongCollection(
    yours: page.yours,
    discover: _uniqueTitles(takeTurns([alike, page.discover]))
        .take(36)
        .toList(),
    mixes: page.mixes,
  );
}

/// A blend of everything the user likes, new on every visit.
Future<SongCollection> loadSurprise({bool refresh = false}) async {
  final taste = loadSongTaste();
  final results = await Future.wait([
    getRecommendedSongs(),
    loadFavouriteArtists().then((artists) => _searchEach(artists, 'songs')),
  ]);
  final recommended = (results[0] as List).whereType<Map>().toList();
  final found = results[1] as Map<String, List<Map>>;
  final byArtists = buildCollection(
    taste: taste,
    found: found,
    keepAllKnown: true,
  );
  // What fits right now comes first.
  final now = canLearnMood ? await moodGuide.songsForNow() : null;
  return SongCollection(
    yours: pickWeighted(taste, 20),
    discover: takeTurns([
      if (now != null) now.songs,
      recommended,
      byArtists.discover,
    ]).take(30).toList(),
    mixes: byArtists.mixes,
  );
}

/// One of the mixes that are put together anew every day.
class DailyMix {
  const DailyMix(this.number, this.artists, this.cover);

  final int number;
  final List<String> artists;
  final String? cover;
}

/// Deals [artists] out over the mixes, so that each mix has a favourite.
List<List<String>> dealArtists(List<String> artists, {int maxMixes = 4}) {
  final count = min(maxMixes, (artists.length / 2).ceil());
  return [
    for (var mix = 0; mix < count; mix++)
      [for (var i = mix; i < artists.length; i += count) artists[i]],
  ];
}

Future<List<DailyMix>> loadDailyMixes() async {
  final taste = loadSongTaste();
  // A mix of one or two songs would not be worth opening.
  if (taste.length < 4) return const [];
  final artists = await loadFavouriteArtists(limit: 12);
  return [
    for (final (index, group) in dealArtists(artists).indexed)
      DailyMix(
        index + 1,
        group,
        taste
            .map((item) => item.value)
            .where((song) => isByArtist(song, group.first))
            .firstOrNull?['image']
            ?.toString(),
      ),
  ];
}

Future<SongCollection> loadDailyMix(DailyMix mix, {bool refresh = false}) {
  final now = DateTime.now();
  final day = '${now.year}-${now.month}-${now.day}';
  return _cached(
    'daily_${mix.number}_${day}_${mix.artists.join('_')}',
    refresh: refresh,
    () async {
      final found = await _searchEach(mix.artists, 'songs');
      final taste = loadSongTaste()
          .where(
            (item) =>
                mix.artists.any((artist) => isByArtist(item.value, artist)),
          )
          .toList();
      final collection = buildCollection(
        taste: taste,
        found: found,
        keepAllKnown: true,
      );
      return SongCollection(
        yours: pickWeighted(taste, 15),
        discover: collection.discover,
        mixes: collection.mixes,
      );
    },
  );
}
