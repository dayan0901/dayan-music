import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:musify/services/recent_searches.dart';
import 'package:musify/services/smart_playlists.dart';
import 'package:musify/services/taste_profile.dart';

void main() {
  Map song(String id, {String artist = '', int? seconds}) => {
    'ytid': id,
    'artist': artist,
    if (seconds != null) 'seconds': seconds,
  };

  test('listening time outweighs a recent play', () {
    final taste = buildSongTaste(
      recent: [song('tried once')],
      liked: const [],
      inPlaylists: const [],
      listened: [
        song('loved', seconds: 3 * 3600),
        song('skipped', seconds: 5),
      ],
    );
    expect(taste.map((item) => item.value['ytid']), [
      'loved',
      'tried once',
      'skipped',
    ]);
  });

  test('sources add up and unusable songs are ignored', () {
    final taste = buildSongTaste(
      recent: [
        song('a'),
        song('b'),
        {'title': 'no id'},
        {'ytid': 'r', 'isLive': true},
      ],
      liked: [song('b')],
      inPlaylists: [song('b'), song('c')],
      listened: const [],
    );
    expect(taste.first.value['ytid'], 'b');
    expect(taste, hasLength(3));
  });

  test('ranks artists over all their songs, ignoring case', () {
    expect(
      rankArtists([
        (value: song('1', artist: 'Adele'), weight: 1.5),
        (value: song('2', artist: 'arijit singh'), weight: 1),
        (value: song('3', artist: 'Arijit Singh'), weight: 1),
        (value: song('4'), weight: 9),
      ]),
      ['arijit singh', 'Adele'],
    );
  });

  test('weighted picks favour heavy items but never repeat one', () {
    final random = Random(7);
    var heavyFirst = 0;
    for (var i = 0; i < 500; i++) {
      final picks = pickWeighted(
        [
          (value: 'heavy', weight: 9),
          (value: 'light', weight: 1),
          (value: 'never', weight: 0),
        ],
        5,
        random: random,
      );
      expect(picks.toSet(), {'heavy', 'light'});
      if (picks.first == 'heavy') heavyFirst++;
    }
    expect(heavyFirst, inInclusiveRange(420, 480));
  });

  test('forgotten favourites are liked songs not played lately', () {
    final now = DateTime(2026, 12, 23);
    final result = findForgottenFavourites(
      liked: [song('new'), song('old'), song('never')],
      recent: [
        {'ytid': 'new', 'lastPlayed': now.subtract(const Duration(days: 2))},
        {'ytid': 'old', 'lastPlayed': '2026-10-01T10:00:00'},
      ],
      now: now,
    );
    expect(result.map((s) => s['ytid']), ['old', 'never']);
  });

  test('recent searches keep the newest first without repeats', () {
    var songs = <Map>[];
    for (var i = 0; i < 25; i++) {
      songs = withRecentSong(songs, song('$i'));
    }
    songs = withRecentSong(songs, song('10'));
    expect(songs, hasLength(maxRecentSearchSongs));
    expect(songs.first['ytid'], '10');
    expect(songs.where((s) => s['ytid'] == '10'), hasLength(1));
  });
}
