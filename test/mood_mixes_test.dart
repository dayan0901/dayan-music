import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:musify/services/mood_mixes.dart';
import 'package:musify/services/taste_feedback.dart';
import 'package:musify/services/taste_profile.dart';
import 'package:musify/utilities/dj_lines.dart';

void main() {
  Map song(String id, String title, String artist) => {
    'ytid': id,
    'title': title,
    'artist': artist,
  };
  List<Object?> ids(List<Map> songs) => [for (final s in songs) s['ytid']];
  List<Weighted<Map>> taste(List<Map> songs) => [
    for (final s in songs) (value: s, weight: 1),
  ];

  group('buildCollection', () {
    final known = [
      song('k1', 'Tum Hi Ho', 'Arijit Singh'),
      song('k2', 'Ghungroo', 'Arijit Singh'),
      song('k3', 'Love Me Like You Do', 'Ellie Goulding'),
    ];
    final found = {
      'Arijit Singh': [
        // Another upload of a song the user already plays.
        song('n1', 'Tum Hi Ho (Official Video)', 'Arijit Singh'),
        song('n2', 'Raabta', 'Arijit Singh'),
        song('n3', 'Raabta (Lyrics)', 'Arijit Singh'),
        song('n4', 'Hawayein', 'Arijit Singh'),
        song('n5', 'Khairiyat', 'Arijit Singh'),
      ],
      'Adele': [song('n6', 'Make You Feel My Love', 'Adele')],
    };

    test('splits songs into known and new ones', () {
      final page = buildCollection(
        taste: taste(known),
        found: found,
        words: {'love'},
      );
      // k1 was found by the search, k3 has a matching word, k2 has neither.
      expect(ids(page.yours), ['k1', 'k3']);
      expect(ids(page.discover), ['n2', 'n6', 'n4', 'n5']);
    });

    test('makes a mix only for artists with enough songs', () {
      final page = buildCollection(taste: taste(known), found: found);
      expect(page.mixes.map((mix) => mix.artist), ['Arijit Singh']);
      expect(ids(page.mixes.single.songs), contains('k1'));
    });

    test('survives being stored', () {
      final page = buildCollection(taste: taste(known), found: found);
      final restored = SongCollection.fromStorage(page.toStorage());
      expect(ids(restored.discover), ids(page.discover));
      expect(ids(restored.mixes.single.songs), ids(page.mixes.single.songs));
    });
  });

  test('only accepts results that name the artist', () {
    expect(isByArtist(song('1', 'Hello', 'Adele'), 'Adele'), isTrue);
    expect(
      isByArtist(song('1', 'Arijit Singh', 'Jaise Mera Tu'), 'Arijit Singh'),
      isTrue,
    );
    expect(
      isByArtist(song('1', 'Sing', 'Ed Sheeran'), 'Arijit Singh'),
      isFalse,
    );
    expect(
      isByArtist(song('1', 'Adeles Lied', 'Kinderchor'), 'Adele'),
      isFalse,
    );
    expect(isByArtist(song('1', 'Halo', 'Beyonce'), 'Beyoncé'), isTrue);
  });

  test('takes turns without repeating a song', () {
    final a = [song('1', '', ''), song('2', '', ''), song('3', '', '')];
    final b = [song('9', '', ''), song('2', '', '')];
    expect(ids(takeTurns([a, b])), ['1', '9', '2', '3']);
    expect(takeTurns([]), isEmpty);
  });

  test('deals artists so that every mix starts with a favourite', () {
    expect(dealArtists(['a', 'b', 'c', 'd', 'e']), [
      ['a', 'd'],
      ['b', 'e'],
      ['c'],
    ]);
    expect(dealArtists([]), isEmpty);
    expect(dealArtists(List.generate(12, (i) => '$i')), hasLength(4));
  });

  test('knows moods from requests but not from specific ones', () {
    expect(Mood.fromRequest('romantic songs'), Mood.romantic);
    expect(Mood.fromRequest('Gym songs'), Mood.workout);
    expect(Mood.fromRequest('दर्द भरे songs'), isNull);
    expect(Mood.fromRequest('romantic punjabi songs'), isNull);
    expect(Mood.fromRequest('Arijit Singh songs'), isNull);
  });

  test('credits guests, but less than the main artist', () {
    final artists = rankArtists(
      taste([
        song('1', '', 'Pritam, Arijit Singh'),
        song('2', '', 'Arijit Singh feat. Shreya Ghoshal'),
      ]),
    );
    expect(artists, ['Arijit Singh', 'Pritam', 'Shreya Ghoshal']);
  });

  group('not for me', () {
    final disliked = song('x', 'Song', 'Some Band');

    test('hides the song and lowers its artist', () {
      final feedback = const TasteFeedback().withSong(disliked, isHidden: true);
      expect(feedback.isHidden(disliked), isTrue);
      expect(feedback.weightOf(song('y', 'Other', 'some band')), 0.5);
      expect(feedback.weightOf(song('z', 'Other', 'Else')), 1);
      expect(
        feedback.withSong(disliked, isHidden: true).weightOf(disliked),
        0.5,
        reason: 'the same song only counts once',
      );
    });

    test('can be undone and stored', () {
      final feedback = const TasteFeedback().withSong(disliked, isHidden: true);
      final restored = TasteFeedback.fromStorage(feedback.toStorage());
      expect(restored.isHidden(disliked), isTrue);
      final undone = restored.withSong(disliked, isHidden: false);
      expect(undone.isHidden(disliked), isFalse);
      expect(undone.weightOf(disliked), 1);
      expect(TasteFeedback.fromStorage('broken').songIds, isEmpty);
    });
  });

  test('the DJ only says what is true', () {
    final now = DateTime(2026, 12, 24, 9);
    Set<String> lines(DjFacts facts) => {
      for (var i = 0; i < 40; i++) djLine(facts, random: Random(i)),
    };

    for (final line in lines(
      DjFacts(name: 'Hello by Adele', now: now, isFirst: true),
    )) {
      expect(line, startsWith('Good morning.'));
      expect(line, contains('Hello by Adele'));
    }
    expect(
      lines(DjFacts(name: 'X', now: now, playCount: 12)),
      contains('You’ve played this one 12 times. X.'),
    );
    expect(
      lines(
        DjFacts(
          name: 'X',
          now: now,
          playCount: 9,
          lastPlayed: now.subtract(const Duration(days: 45)),
        ),
      ),
      contains('Remember this? X.'),
    );
    expect(
      lines(DjFacts(name: 'X', now: now)).join(),
      isNot(contains('favourite')),
    );
  });
}
