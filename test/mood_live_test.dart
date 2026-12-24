import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:musify/services/current_mood.dart';
import 'package:musify/services/mood_guide.dart';
import 'package:musify/services/youtube/song_engine.dart';

/// Shows what the app would play after real songs. Needs the internet:
/// `DAYAN_TEST_YOUTUBE=1 flutter test test/mood_live_test.dart`
void main() {
  final isOn = Platform.environment['DAYAN_TEST_YOUTUBE'] == '1';

  test(
    'real songs',
    () async {
      HttpOverrides.global = null;
      Hive.init('.dart_tool/mood_live');
      await Hive.openBox('user');
      await Hive.openBox('settings');
      await Hive.box('user').clear();
      const chosen = {
        'phonk': ('qjsdgBxYsN8', 'Phonk'),
        'sad hindi': ('bzSTpdcs-EI', 'Channa Mereya'),
        'sad english': ('hLQl3WQQoQ0', 'Someone Like You'),
      };
      final guide = MoodGuide(loadTaste: () => const []);

      void show(String title, Iterable<Map> songs) {
        // ignore: avoid_print
        print('\n$title');
        for (final song in songs) {
          // ignore: avoid_print
          print('   ${song['title']} | ${song['artist']}');
        }
      }

      Map song(String kind) => {
        'ytid': chosen[kind]!.$1,
        'title': chosen[kind]!.$2,
        'artist': '',
      };
      for (final kind in chosen.keys) {
        show(
          'YouTube after $kind',
          (await guide.relatedTo(song(kind))).take(6),
        );
      }
      for (final (liked, skipped) in [
        ('sad hindi', 'phonk'),
        ('sad english', 'sad hindi'),
      ]) {
        guide.mood.clear();
        guide
          ..record(HeardSong(song(skipped), share: 0.1, at: DateTime.now()))
          ..record(HeardSong(song(liked), share: 1, at: DateTime.now()));
        final row = await guide.songsForNow();
        show(
          'Home row, liked $liked, skipped $skipped',
          row?.songs ?? const [],
        );
        final next = await guide.next(song(liked), isChosen: true);
        show('Next / if skipped', [?next.ifHeard, ?next.ifSkipped]);
      }
      songEngine.startFresh();
    },
    skip: !isOn,
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
