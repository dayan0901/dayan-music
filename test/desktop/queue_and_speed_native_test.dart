import 'dart:io';
import 'dart:math';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:just_audio_media_kit/just_audio_media_kit.dart';
import 'package:media_kit/media_kit.dart';
import 'package:musify/services/audio_service.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/utilities/platform_utils.dart';

import '../support/audio_fixture.dart';

void main() {
  final library = Platform.environment['MUSIFY_TEST_LIBMPV'];
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late MusifyAudioHandler handler;

  // One second of silence per song, so whole queues play out quickly.
  Map<String, dynamic> song(String id, {String file = 'short'}) => {
    'ytid': id,
    'title': id,
    'artist': 'Native test',
    'audioPath': '${directory.path}/$file.wav',
    'highResImage': '',
    'lowResImage': '',
    'isLive': false,
  };

  Future<void> waitFor(bool Function() condition) async {
    final timeout = DateTime.now().add(const Duration(seconds: 15));
    while (!condition()) {
      if (DateTime.now().isAfter(timeout)) fail('Player state did not settle');
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
  }

  group('queue and speed', () {
    setUpAll(() async {
      NativePlayer.test = true;
      JustAudioMediaKit.ensureInitialized(libmpv: library);
      directory = await Directory.systemTemp.createTemp('lehar_native');
      Hive.init(directory.path);
      for (final name in ['settings', 'user', 'userNoBackup', 'cache']) {
        await Hive.openBox(name);
      }
      await File('${directory.path}/short.wav')
          .writeAsBytes(silentWav(size: 16000));
      await File('${directory.path}/fade.wav')
          .writeAsBytes(silentWav(size: 16000 * 34));
      await File('${directory.path}/long.wav')
          .writeAsBytes(silentWav(size: 480000));
    });
    tearDownAll(() async {
      await Future<void>.delayed(const Duration(seconds: 2));
      await Hive.close();
      await directory.delete(recursive: true);
    });
    setUp(() {
      debugDefaultTargetPlatformOverride = isWindowsPlatform
          ? TargetPlatform.windows
          : TargetPlatform.linux;
      offlineMode.value = true;
      playNextSongAutomatically.value = false;
      repeatNotifier.value = AudioServiceRepeatMode.none;
      playbackSpeed.value = 1;
      handler = MusifyAudioHandler();
    });
    tearDown(() async {
      await handler.stop();
      await handler.audioPlayer.dispose();
      debugDefaultTargetPlatformOverride = null;
    });

    test('queued songs play in order, then the playlist resumes', () async {
      final played = <String>[];
      final items = handler.mediaItem.listen((item) {
        if (item != null && (played.isEmpty || played.last != item.title)) {
          played.add(item.title);
        }
      });
      addTearDown(items.cancel);

      await handler.addPlaylistToQueue(
        [song('one'), song('two'), song('three')],
        replace: true,
        startIndex: 0,
        shuffle: false,
      );
      await handler.queueAfterCurrent(song('a'));
      await handler.queueAfterCurrent(song('b'));

      await waitFor(() => played.length == 5);
      expect(played, ['one', 'a', 'b', 'two', 'three']);
    });

    test('playNow keeps the rest of the playlist', () async {
      await handler.addPlaylistToQueue(
        [song('one', file: 'long'), song('two')],
        replace: true,
        startIndex: 0,
        shuffle: false,
      );
      await handler.playNow(song('asked', file: 'long'));
      await waitFor(() => handler.mediaItem.value?.title == 'asked');
      await handler.skipToNext();
      await waitFor(() => handler.mediaItem.value?.title == 'two');
    });

    test('the last song waits in the bar and goes on where it was', () async {
      await handler.addPlaylistToQueue(
        [song('one', file: 'long'), song('two', file: 'long'), song('three')],
        replace: true,
        startIndex: 1,
        shuffle: false,
      );
      await waitFor(() => handler.audioPlayer.playing);
      await handler.seek(const Duration(seconds: 7));
      await handler.pause();
      final stored = Hive.box('userNoBackup').get('lastSession');
      final place = Hive.box('userNoBackup').get('lastPosition');
      await handler.audioPlayer.dispose();
      await Hive.box('userNoBackup').put('lastSession', stored);
      await Hive.box('userNoBackup').put('lastPosition', place);

      // The app was closed and is opened again.
      handler = MusifyAudioHandler();
      expect(handler.mediaItem.value, isNull);
      handler.restoreSession();
      await waitFor(() => handler.mediaItem.value != null);
      expect(handler.mediaItem.value!.title, 'two');
      expect(handler.audioPlayer.playing, isFalse);
      expect(handler.currentPositionData.position.inSeconds, 7);
      expect(handler.queue.value.map((item) => item.title), [
        'one',
        'two',
        'three',
      ]);

      // It can be moved before it plays.
      await handler.seek(const Duration(seconds: 9));
      expect(handler.currentPositionData.position.inSeconds, 9);
      await handler.play();
      await waitFor(
        () =>
            handler.audioPlayer.playing &&
            handler.audioPlayer.position > const Duration(seconds: 9),
      );
      expect(handler.audioPlayer.position.inSeconds, lessThan(12));

      await handler.closePlayer();
      expect(Hive.box('userNoBackup').get('lastSession'), isNull);
    });

    test('playNow starts playback from an empty queue', () async {
      await handler.playNow(song('asked', file: 'long'));
      await waitFor(() => handler.audioPlayer.playing);
      expect(handler.mediaItem.value?.title, 'asked');
    });

    test('the sleep timer fades out, stops and restores the volume', () async {
      await handler.playNow(song('one', file: 'long'));
      await waitFor(() => handler.audioPlayer.playing);
      await handler.setSleepTimer(const Duration(seconds: 4));
      final volumes = <double>[];
      final changes = handler.volumeStream.listen(volumes.add);
      addTearDown(changes.cancel);

      await Future<void>.delayed(const Duration(milliseconds: 1500));
      expect(handler.volume, 1);
      await waitFor(() => !handler.audioPlayer.playing);
      expect(volumes.reduce(min), lessThan(0.2));
      await waitFor(() => handler.volume == 1);
      expect(sleepTimerNotifier.value, isNull);
    });

    test('cancelling a sleep timer mid-fade restores the volume', () async {
      await handler.playNow(song('one', file: 'long'));
      await waitFor(() => handler.audioPlayer.playing);
      await handler.setSleepTimer(const Duration(seconds: 2));
      await waitFor(() => handler.volume < 0.8);
      handler.cancelSleepTimer();
      await waitFor(() => handler.volume == 1);
      await Future<void>.delayed(const Duration(seconds: 1));
      expect(handler.audioPlayer.playing, isTrue);
      expect(handler.volume, 1);
    });

    test('ducking keeps the volume the user chose', () async {
      await handler.setVolume(0.5);
      await handler.setDucked(true);
      expect(handler.volume, closeTo(0.11, 0.01));
      await handler.setDucked(false);
      expect(handler.volume, 0.5);
    });

    test('smooth fade lowers the end of a song and lifts the next', () async {
      smoothFade.value = true;
      addTearDown(() => smoothFade.value = false);
      await handler.addPlaylistToQueue(
        [song('one', file: 'fade'), song('two', file: 'fade')],
        replace: true,
        startIndex: 0,
        shuffle: false,
      );
      await waitFor(() => handler.audioPlayer.playing);
      await handler.seek(const Duration(seconds: 28));
      await waitFor(() => handler.volume == 1);
      await waitFor(() => handler.volume < 0.4);
      await waitFor(() => handler.mediaItem.value?.title == 'two');
      await waitFor(() => handler.volume == 1);
    });

    test('speed really changes and carries over to the next song', () async {
      await handler.addPlaylistToQueue(
        [song('one', file: 'long'), song('two', file: 'long')],
        replace: true,
        startIndex: 0,
        shuffle: false,
      );
      await handler.setSpeed(2);
      await handler.skipToNext();
      await waitFor(
        () => handler.audioPlayer.position > const Duration(seconds: 1),
      );
      expect(handler.audioPlayer.speed, 2);
      expect(Hive.box('settings').get('playbackSpeed'), 2);

      final start = handler.audioPlayer.position;
      final watch = Stopwatch()..start();
      await Future<void>.delayed(const Duration(seconds: 3));
      final advanced = handler.audioPlayer.position - start;
      expect(
        advanced.inMilliseconds / watch.elapsedMilliseconds,
        closeTo(2, 0.35),
      );
    });
  }, skip: library == null ? 'Set MUSIFY_TEST_LIBMPV to run' : false);

  test('speed stays within the supported range', () {
    expect(normalizePlaybackSpeed(9), 3);
    expect(normalizePlaybackSpeed(0.1), 0.25);
    expect(normalizePlaybackSpeed(1.25), 1.25);
    expect(normalizePlaybackSpeed(null), 1);
    expect(normalizePlaybackSpeed(double.nan), 1);
  });
}
