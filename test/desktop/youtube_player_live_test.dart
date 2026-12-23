import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:just_audio_media_kit/just_audio_media_kit.dart';
import 'package:media_kit/media_kit.dart';
import 'package:musify/services/audio_service.dart';
import 'package:musify/services/settings_manager.dart';

/// Plays real songs with the real player and measures how long it takes.
void main() {
  final library = Platform.environment['MUSIFY_TEST_LIBMPV'];
  final skip = Platform.environment['DAYAN_TEST_YOUTUBE'] == null;
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'a tapped song is heard',
    (tester) async {
      await tester.runAsync(() async {
        HttpOverrides.global = null;
        NativePlayer.test = true;
        JustAudioMediaKit.ensureInitialized(libmpv: library);
        final directory = await Directory.systemTemp.createTemp('dayan_play');
        Hive.init(directory.path);
        for (final name in ['settings', 'user', 'userNoBackup', 'cache']) {
          await Hive.openBox(name);
        }
        playNextSongAutomatically.value = false;
        final handler = MusifyAudioHandler();
        var heard = 0;
        for (final id in [
          'YQHsXMglC9A', '2Vv-BfVoq4g', 'Umqb9KENgmk', 'fJ9rUzIMcZQ', //
          'JGwWNGJdvx8', 'RgKAFK5djSk', '60ItHLz5WEA', 'cNGjD0VG4R8',
        ]) {
          final watch = Stopwatch()..start();
          unawaited(
            handler.playNow({
              'ytid': id,
              'title': id,
              'artist': 'Test',
              'highResImage': '',
              'lowResImage': '',
              'isLive': false,
            }),
          );
          var isHeard = false;
          while (!isHeard && watch.elapsedMilliseconds < 25000) {
            await Future<void>.delayed(const Duration(milliseconds: 10));
            isHeard =
                handler.mediaItem.value?.title == id &&
                handler.audioPlayer.playing &&
                handler.currentPositionData.position >
                    const Duration(milliseconds: 100);
          }
          final started = watch.elapsedMilliseconds;
          if (isHeard) {
            heard++;
            await handler.seek(const Duration(seconds: 120));
            await Future<void>.delayed(const Duration(milliseconds: 1200));
          }
          // ignore: avoid_print
          print(
            '$id ${isHeard ? 'heard after $started ms' : 'NOT heard'}, '
            'after skipping to 2:00: ${handler.currentPositionData.position}',
          );
        }
        // ignore: avoid_print
        print('heard $heard of 8');
        expect(heard, greaterThan(6));
        await handler.stop();
        await handler.audioPlayer.dispose();
      });
    },
    skip: skip || library == null,
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
