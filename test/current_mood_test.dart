import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:musify/services/current_mood.dart';
import 'package:musify/services/mood_guide.dart';
import 'package:musify/services/taste_profile.dart';
import 'package:musify/utilities/fade_utils.dart';

/// A small world of music. Related songs come mostly from the same kind, and
/// sometimes from a neighbour, as on YouTube Music.
class _World {
  static const kinds = ['phonk', 'ghazal', 'sad rock', 'party'];
  static const _neighbours = {
    'phonk': 'party',
    'party': 'phonk',
    'ghazal': 'sad rock',
    'sad rock': 'ghazal',
  };

  final random = Random(7);
  int requests = 0;

  Map song(String kind, int number) => {
    'ytid': '$kind-$number',
    'title': '$kind number $number',
    'artist': '$kind artist ${number % 9}',
  };

  static String kindOf(Map? song) => song!['ytid'].toString().split('-').first;

  Future<List<Map>> related(Map to) async {
    requests++;
    final kind = kindOf(to);
    return [
      for (var i = 0; i < 25; i++)
        song(
          random.nextDouble() < 0.12 ? _neighbours[kind]! : kind,
          random.nextInt(60),
        ),
    ].where((song) => song['ytid'] != to['ytid']).toList();
  }
}

void main() {
  late _World world;
  late DateTime now;
  late MoodGuide guide;
  late List<Weighted<Map>> taste;
  late List<Map> played;

  setUp(() async {
    Hive.init('.dart_tool/mood_test');
    await Hive.openBox('user');
    await Hive.openBox('settings');
    await Hive.box('user').clear();
    world = _World();
    now = DateTime(2026, 12, 24, 21);
    played = [];
    taste = [
      for (final kind in _World.kinds)
        for (var i = 0; i < 6; i++) (value: world.song(kind, i), weight: 1.0),
    ];
    guide = MoodGuide(
      fetchRelated: world.related,
      loadTaste: () => taste,
      now: () => now,
      random: Random(3),
    );
  });

  void hear(Map song, double share, {bool isChosen = false, String? mood}) {
    now = now.add(Duration(seconds: 15 + (share * 200).round()));
    guide.record(
      HeardSong(
        song,
        share: share,
        at: now,
        wasChosen: isChosen,
        isTester: song['isTester'] == true,
        mood: mood,
      ),
    );
  }

  /// Plays on by itself: the user hears songs of the kinds in [wanted] and
  /// skips all others. Returns what was offered.
  Future<List<String>> listen(
    Map first,
    Set<String> wanted, {
    int songs = 20,
  }) async {
    final offered = <String>[];
    var song = first;
    var isChosen = true;
    for (var i = 0; i < songs; i++) {
      played.add(song);
      final isTester = song['isTester'] == true;
      offered.add('${_World.kindOf(song)}${isTester ? '?' : ''}');
      final next = await guide.next(
        song,
        isChosen: isChosen,
        isTester: isTester,
        heard: played,
      );
      final isWanted = wanted.contains(_World.kindOf(song));
      hear(song, isWanted ? 1 : 0.1, isChosen: isChosen);
      final following = isWanted
          ? next.ifHeard
          : next.ifSkipped ?? next.ifHeard;
      expect(following, isNotNull, reason: 'after $song');
      song = following!;
      isChosen = false;
    }
    return offered;
  }

  test('one kind of sad song leads to more of that kind', () async {
    final offered = await listen(world.song('ghazal', 1), {'ghazal'});
    final plain = offered.where((kind) => !kind.endsWith('?'));
    expect(
      plain.where((kind) => kind == 'ghazal').length / plain.length,
      greaterThan(0.85),
      reason: '$offered',
    );
  });

  test('something else is tried now and then, and accepted if liked', () async {
    final offered = await listen(world.song('ghazal', 1), {
      'ghazal',
      'party',
    }, songs: 40);
    final testers = offered.where((kind) => kind.endsWith('?'));
    expect(testers, isNotEmpty);
    expect(testers.length, lessThanOrEqualTo(7));
    expect(testers, everyElement(isNot('ghazal?')));
  });

  test('two skips are enough to get away from phonk', () async {
    // Phonk started by itself, and the user is not in the mood for it.
    final offered = await listen(world.song('phonk', 1), {
      'ghazal',
      'sad rock',
    });
    expect(
      offered.skip(3).where((kind) => kind.startsWith('phonk')).length,
      lessThanOrEqualTo(1),
      reason: '$offered',
    );
    expect(
      offered.skip(8).where((kind) => !kind.endsWith('?')),
      everyElement(anyOf('ghazal', 'sad rock')),
      reason: '$offered',
    );
  });

  test('nothing comes twice, and few artists come back at once', () async {
    await listen(world.song('ghazal', 1), {'ghazal'}, songs: 25);
    final ids = played.map((song) => song['ytid']).toList();
    expect(ids.toSet(), hasLength(ids.length));
    var repeats = 0;
    for (var i = 1; i < played.length; i++) {
      if (played[i]['artist'] == played[i - 1]['artist']) repeats++;
    }
    expect(repeats, lessThanOrEqualTo(4));
  });

  test('it asks YouTube about twice for a song at most', () async {
    await listen(world.song('ghazal', 1), {'ghazal'}, songs: 20);
    expect(world.requests, lessThanOrEqualTo(44));
  });

  test('a new sitting starts without the old mood', () {
    hear(world.song('phonk', 1), 0.1);
    hear(world.song('ghazal', 1), 1);
    expect(guide.mood.liked(), hasLength(1));
    now = now.add(const Duration(hours: 3));
    guide.mood.forgetIfOver();
    expect(guide.mood.heard, isEmpty);
  });

  test('songs passed before they began count less than skipped ones', () {
    double opinion(double share, {bool wasChosen = false}) => HeardSong(
      world.song('phonk', 1),
      share: share,
      at: now,
      wasChosen: wasChosen,
    ).opinion;
    expect(opinion(0), greaterThan(opinion(0.1)));
    expect(opinion(0.2, wasChosen: true), greaterThan(opinion(0.2)));
    expect(opinion(1), greaterThan(opinion(0.5)));
  });

  test('the home row follows the last hour', () async {
    expect(await guide.songsForNow(), isNull, reason: 'nothing is known');
    hear(world.song('phonk', 1), 0.05);
    hear(world.song('ghazal', 1), 1);
    hear(world.song('ghazal', 2), 1);
    final row = (await guide.songsForNow())!;
    expect(row.isFromHabit, isFalse);
    expect(
      row.songs.where((song) => _World.kindOf(song) == 'ghazal').length,
      greaterThan(row.songs.length * 0.7),
    );
    expect(row.songs.map(_World.kindOf), isNot(contains('phonk')));
  });

  test('later it follows what is usual at this time of the day', () async {
    for (var day = 0; day < 6; day++) {
      now = DateTime(2026, 12, 10 + day, 8);
      for (var i = 0; i < 4; i++) {
        hear(world.song('party', i), 1);
      }
      now = DateTime(2026, 12, 10 + day, 22);
      for (var i = 0; i < 4; i++) {
        hear(world.song('ghazal', i), 1);
      }
    }
    Future<Set<String>> at(int hour) async {
      now = DateTime(2026, 12, 17, hour);
      final row = (await guide.songsForNow())!;
      expect(row.isFromHabit, isTrue);
      final kinds = row.songs.map(_World.kindOf).toList();
      return {
        for (final kind in _World.kinds)
          if (kinds.where((k) => k == kind).length > kinds.length / 2) kind,
      };
    }

    expect(await at(8), {'party'});
    expect(await at(22), {'ghazal'});
  });

  test('an artist who is always skipped fades, slowly', () {
    final song = world.song('phonk', 1);
    expect(guide.habits.patienceWith(song), 1);
    hear(song, 0.1);
    expect(guide.habits.patienceWith(song), greaterThan(0.8));
    for (var i = 0; i < 12; i++) {
      hear(song, 0.1);
    }
    expect(guide.habits.patienceWith(song), lessThan(0.35));
    expect(guide.habits.patienceWith(world.song('ghazal', 1)), 1);
  });

  test('the diary is kept', () async {
    hear(world.song('ghazal', 1), 1, mood: 'sad');
    await Future<void>.delayed(const Duration(milliseconds: 200));
    final again = MoodGuide(
      fetchRelated: world.related,
      loadTaste: () => taste,
      now: () => now,
    );
    expect(again.habits.enjoyedIn('sad'), {'ghazal-1'});
    expect(again.habits.enjoyedIn('party'), isEmpty);
    expect(DiaryEntry.fromStorage({'i': 1}), isNull);
    expect(DiaryEntry.fromStorage('broken'), isNull);
  });

  test('a mix moves what is not wanted to its end', () async {
    final mix = [
      for (var i = 10; i < 16; i++) ...[
        world.song('phonk', i),
        world.song('ghazal', i),
      ],
    ];
    expect(guide.steer(mix), isNull, reason: 'nothing was skipped yet');
    for (final i in [1, 2]) {
      final song = world.song('phonk', i);
      await guide.relatedTo(song);
      hear(song, 0.1);
    }
    final steered = guide.steer(mix)!;
    expect(steered, hasLength(mix.length));
    expect(steered.toSet(), mix.toSet());
    expect(
      steered.take(6).where((s) => _World.kindOf(s) == 'phonk').length,
      lessThanOrEqualTo(1),
    );
  });

  test('no two songs in a row are by the same artist when avoidable', () {
    final songs = spreadArtists([
      for (final artist in ['a', 'a', 'a', 'b', 'b', 'c'])
        {'ytid': '${artist}1', 'artist': artist, 'title': artist},
    ], distance: 1);
    final artists = songs.map((song) => song['artist']).toList();
    for (var i = 1; i < artists.length; i++) {
      expect(artists[i], isNot(artists[i - 1]));
    }
  });

  test('sleep comes softly', () {
    expect(sleepFadeVolume(1), 1);
    expect(sleepFadeVolume(0), 0);
    expect(sleepFadeVolume(-1), 0);
    expect(sleepFadeVolume(0.5), inInclusiveRange(0.2, 0.35));
    // No step is big enough to be heard as one, at five steps a second.
    for (var i = 0; i < 300; i++) {
      final step =
          sleepFadeVolume(1 - i / 300) - sleepFadeVolume(1 - (i + 1) / 300);
      expect(step, inInclusiveRange(0, 0.0061));
    }
  });
}
