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

import 'package:flutter/foundation.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:musify/main.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/services/current_mood.dart';
import 'package:musify/services/data_manager.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/services/song_assistant.dart';
import 'package:musify/services/taste_feedback.dart';
import 'package:musify/services/taste_profile.dart';

const _diaryKey = 'songDiary';
const _diaryLength = 600;

/// What to play after a song, when the user stays with it and when not.
typedef NextSongs = ({Map? ifHeard, Map? ifSkipped});

/// Songs for this moment, for the home page.
typedef SongsForNow = ({List<Map> songs, bool isFromHabit});

/// Chooses songs that fit what the user is in the mood for. Everything is
/// worked out on the phone, from what is played and skipped there.
class MoodGuide {
  MoodGuide({
    Future<List<Map>> Function(Map song)? fetchRelated,
    List<Weighted<Map>> Function()? loadTaste,
    DateTime Function()? now,
    Random? random,
  }) : _fetchRelated = fetchRelated ?? _relatedSongs,
       _loadTaste = loadTaste ?? loadSongTaste,
       _now = now ?? DateTime.now,
       _random = random ?? Random(),
       mood = CurrentMood(now: now);

  final Future<List<Map>> Function(Map song) _fetchRelated;
  final List<Weighted<Map>> Function() _loadTaste;
  final DateTime Function() _now;
  final Random _random;
  final CurrentMood mood;

  /// Counts up whenever something new is known about the mood.
  final ValueNotifier<int> changes = ValueNotifier(0);

  static Future<List<Map>> _relatedSongs(Map song) async =>
      (await relatedSongsOf(song)).toList();

  // -- related songs

  static const _maxRelated = 80;
  final Map<String, List<Map>> _related = {};
  final Map<String, Future<List<Map>>> _loading = {};

  Future<List<Map>> relatedTo(Map song) {
    final id = song['ytid']?.toString() ?? '';
    final known = _related.remove(id);
    if (known != null) {
      _related[id] = known;
      return Future.value(known);
    }
    return _loading[id] ??= () async {
      try {
        final songs = await _fetchRelated(song)
            .timeout(const Duration(seconds: 10));
        if (songs.isNotEmpty) {
          _related[id] = songs;
          if (_related.length > _maxRelated) {
            _related.remove(_related.keys.first);
          }
        }
        return songs;
      } catch (e, stackTrace) {
        logger.log('Related songs failed', error: e, stackTrace: stackTrace);
        return const <Map>[];
      } finally {
        unawaited(_loading.remove(id));
      }
    }();
  }

  Future<void> _loadRelated(Iterable<Weighted<Map>> songs) =>
      Future.wait([for (final item in songs) relatedTo(item.value)]);

  // -- diary

  Habits? _habits;

  Habits get habits => _habits ??= Habits([
    if (_storedDiary() case final List stored)
      for (final entry in stored) ?DiaryEntry.fromStorage(entry),
  ]);

  static dynamic _storedDiary() =>
      Hive.isBoxOpen('user') ? Hive.box('user').get(_diaryKey) : null;

  void record(HeardSong heard) {
    if (heard.id.isEmpty || heard.song['isLive'] == true) return;
    mood.add(heard);
    // A song that never began says nothing about the user in general.
    if (heard.share > 0) {
      final entries = [
        DiaryEntry(
          id: heard.id,
          artists: artistKeys(heard.song).toList(),
          at: heard.at,
          share: heard.share,
          mood: heard.mood,
        ),
        ...habits.entries,
      ].take(_diaryLength).toList();
      _habits = Habits(entries);
      if (Hive.isBoxOpen('user')) {
        unawaited(
          addOrUpdateData<List>('user', _diaryKey, [
            for (final entry in entries) entry.toStorage(),
          ]),
        );
      }
    }
    changes.value++;
  }

  void forgetDiary() {
    mood.clear();
    _habits = Habits(const []);
    changes.value++;
  }

  // -- choosing

  Map<String, double> _artistTaste(List<Weighted<Map>> taste) {
    final weights = <String, double>{};
    for (final (:value, :weight) in taste) {
      for (final key in artistKeys(value)) {
        weights[key] = (weights[key] ?? 0) + weight;
      }
    }
    final most = weights.values.fold(0.0, max);
    return most == 0
        ? const {}
        : weights.map((key, value) => MapEntry(key, value / most));
  }

  List<Weighted<Map>> _rank({
    required List<Weighted<Map>> liked,
    required List<Weighted<Map>> skipped,
    required List<Weighted<Map>> taste,
    required Set<String> knownIds,
    required Set<String> knownTitles,
  }) {
    // Someone who listens to slowed songs wants more of them.
    final allowsVersions = liked.any((song) => isAlternateVersion(song.value));
    return rankForMood(
      liked: liked,
      skipped: skipped,
      related: _related,
      artistTaste: _artistTaste(taste),
      patience: habits.patienceWith,
      isAllowed: (song) =>
          !tasteFeedback.value.isHidden(song) &&
          (allowsVersions || !isAlternateVersion(song)),
      knownIds: knownIds,
      knownTitles: knownTitles,
    );
  }

  /// One of the best, so that not every evening sounds the same.
  Map? _pick(List<Weighted<Map>> ranked, Set<String> recentArtists) {
    final good = [
      for (final (:value, :weight) in ranked)
        if (weight > 0.05)
          (
            value: value,
            weight:
                weight *
                (artistKeys(value).any(recentArtists.contains) ? 0.6 : 1),
          ),
    ]..sort((a, b) => b.weight.compareTo(a.weight));
    if (good.isEmpty) return null;
    final close = [
      for (final item in good.take(4))
        if (item.weight > good.first.weight * 0.7)
          (value: item.value, weight: pow(item.weight, 2).toDouble()),
    ];
    return pickWeighted(close, 1, random: _random).firstOrNull;
  }

  /// Songs from the user's taste that are nothing like [avoid].
  List<Weighted<Map>> _otherTaste(
    List<Weighted<Map>> taste,
    List<Weighted<Map>> avoid,
  ) {
    final artists = <String>{};
    final ids = <String>{};
    for (final (value: song, weight: _) in avoid) {
      ids.add(song['ytid'].toString());
      artists.addAll(artistKeys(song));
      for (final other in (_related[song['ytid'].toString()] ?? const []).take(
        25,
      )) {
        ids.add(other['ytid'].toString());
        artists.addAll(artistKeys(other));
      }
    }
    return [
      for (final item in taste.take(60))
        if (!ids.contains(item.value['ytid'].toString()) &&
            artistKeys(item.value).intersection(artists).isEmpty)
          item,
    ];
  }

  /// Finds songs to go on with after [current], which has just started.
  /// [heard] are songs that should not come again.
  Future<NextSongs> next(
    Map current, {
    required bool isChosen,
    bool isTester = false,
    Iterable<Map> heard = const [],
  }) async {
    mood.forgetIfOver();
    final id = current['ytid']?.toString() ?? '';
    final knownIds = {
      id,
      for (final song in heard) song['ytid'].toString(),
      for (final song in mood.heard) song.id,
    };
    final knownTitles = {
      for (final song in [current, ...heard])
        if (songTitleKey(song) case final key when key.length > 2) key,
    };
    final recentArtists = {
      ...artistKeys(current),
      if (mood.heard.firstOrNull case final last?) ...artistKeys(last.song),
    };
    final taste = _loadTaste();
    bool isOther(Weighted<Map> item) => item.value['ytid'].toString() != id;
    final liked = mood.liked().where(isOther).toList();
    final skipped = mood.skipped().where(isOther).toList();
    final wasSkipped =
        mood.heard.firstOrNull?.id == id && mood.heard.first.opinion < 0;

    final wasEnjoyed =
        mood.heard.firstOrNull?.id == id && mood.heard.first.wasEnjoyed;

    // Until it is heard, a song says only as much as whoever picked it.
    final now = (
      value: current,
      weight: isChosen || wasEnjoyed
          ? 1.4
          : isTester
          ? 0.1
          : liked.isEmpty
          ? 0.8
          : 0.4,
    );
    await _loadRelated([now, ...liked, ...skipped.take(3)]);

    List<Weighted<Map>> rank(
      List<Weighted<Map>> liked,
      List<Weighted<Map>> skipped,
    ) => _rank(
      liked: liked,
      skipped: skipped,
      taste: taste,
      knownIds: knownIds,
      knownTitles: knownTitles,
    );

    /// Starts anew from what the user likes in general.
    Future<Map?> fromTaste(List<Weighted<Map>> avoid) async {
      final seeds = pickWeighted(_otherTaste(taste, avoid), 2, random: _random);
      final weighted = [for (final seed in seeds) (value: seed, weight: 1.0)];
      await _loadRelated(weighted);
      return _pick(rank(weighted, avoid), recentArtists);
    }

    final rejected = [(value: current, weight: 1.0), ...skipped];
    Future<Map?> findIfSkipped() async =>
        _pick(
          liked.isEmpty ? const [] : rank(liked, rejected),
          recentArtists,
        ) ??
        await fromTaste(rejected);

    if (wasSkipped) {
      final song = await findIfSkipped();
      return (ifHeard: song, ifSkipped: null);
    }

    Map? tester;
    if (!isTester && mood.isTimeForTester) {
      tester = await fromTaste([now, ...liked, ...skipped]);
      if (tester != null) tester = {...tester, 'isTester': true};
    }
    final ifHeard =
        tester ?? _pick(rank([now, ...liked], skipped), recentArtists);
    final ifSkipped = await findIfSkipped();
    return (
      ifHeard: ifHeard,
      ifSkipped: ifSkipped?['ytid'] == ifHeard?['ytid'] ? null : ifSkipped,
    );
  }

  /// A new order for the songs of a mix after some were skipped, or null.
  List<T>? steer<T extends Map>(List<T> upcoming) {
    final latest = mood.heard.take(5).where((song) => song.wasSkipped);
    if (latest.length < 2) return null;
    return steerAway(
      upcoming,
      liked: mood.liked(),
      skipped: mood.skipped(),
      related: _related,
    );
  }

  /// Songs that go with the last hour, or with what the user usually plays at
  /// this time of the day. Null when neither is known.
  Future<SongsForNow?> songsForNow({int count = 14}) async {
    mood.forgetIfOver();
    final taste = _loadTaste();
    var seeds = mood.liked(count: 5);
    final isFromHabit = seeds.isEmpty;
    if (isFromHabit) {
      if (habits.entries.length < 15) return null;
      final songs = {
        for (final item in taste) item.value['ytid'].toString(): item.value,
      };
      final usual = [
        for (final (:value, :weight) in habits.usualAround(_now()))
          if (songs[value] case final song?) (value: song, weight: weight),
      ];
      if (usual.length < 3) return null;
      seeds = [
        for (final song in pickWeighted(
          usual.take(12).toList(),
          4,
          random: _random,
        ))
          (value: song, weight: 1.0),
      ];
    }
    final skipped = mood.skipped();
    await _loadRelated([...seeds, ...skipped.take(3)]);
    final ranked = _rank(
      liked: seeds,
      skipped: skipped,
      taste: taste,
      knownIds: {for (final song in mood.heard) song.id},
      knownTitles: {for (final song in mood.heard) songTitleKey(song.song)},
    );
    final songs = spreadArtists([
      for (final (:value, :weight) in ranked.take(count * 2))
        if (weight > 0) value,
    ]).take(count).toList();
    return songs.length < 4 ? null : (songs: songs, isFromHabit: isFromHabit);
  }

  /// New songs like [seeds], for a page about one feeling.
  Future<List<Map>> songsLike(
    List<Map> seeds, {
    Set<String> knownIds = const {},
    int count = 20,
  }) async {
    final weighted = [
      for (final (index, seed) in seeds.take(5).indexed)
        (value: seed, weight: 1 - index * 0.12),
    ];
    if (weighted.isEmpty) return const [];
    await _loadRelated(weighted);
    final ranked = _rank(
      liked: weighted,
      skipped: const [],
      taste: _loadTaste(),
      knownIds: {
        ...knownIds,
        for (final seed in seeds) seed['ytid'].toString(),
      },
      knownTitles: {for (final seed in seeds) songTitleKey(seed)},
    );
    return spreadArtists([
      for (final item in ranked.take(count * 2)) item.value,
    ]).take(count).toList();
  }
}

final moodGuide = MoodGuide();

/// Whether the app may learn from what is played.
bool get canLearnMood => externalRecommendations.value;
