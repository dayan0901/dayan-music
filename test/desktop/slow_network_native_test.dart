import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:just_audio_media_kit/just_audio_media_kit.dart';
import 'package:media_kit/media_kit.dart';
import 'package:musify/services/audio_service.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/services/youtube/song_engine.dart';

import '../support/audio_fixture.dart';

const _slowId = 'YQHsXMglC9A';

/// Plays songs from a server that answers as slowly as a bad connection.
void main() {
  final library = Platform.environment['MUSIFY_TEST_LIBMPV'];
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late HttpServer server;
  late MusifyAudioHandler handler;
  final wav = silentWav(size: 480000);

  /// Completed to let the server answer.
  late Completer<void> gate;

  /// How many more requests the server refuses, like YouTube with a dead
  /// address.
  var refusals = 0;

  Future<void> waitFor(bool Function() condition) async {
    final timeout = DateTime.now().add(const Duration(seconds: 15));
    while (!condition()) {
      if (DateTime.now().isAfter(timeout)) fail('Player state did not settle');
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
  }

  Map<String, dynamic> song(String id, {bool isLocal = false}) => {
    'ytid': id,
    'title': id,
    'artist': 'Test',
    'highResImage': '',
    'lowResImage': '',
    'isLive': false,
    if (isLocal) 'audioPath': '${directory.path}/local.wav',
  };

  /// The song that can really be heard.
  String? audible() {
    if (!handler.audioPlayer.playing) return null;
    final tag = handler.audioPlayer.sequenceState.currentSource?.tag;
    return tag is MediaItem ? tag.title : null;
  }

  group('slow network', () {
    setUpAll(() async {
      HttpOverrides.global = null;
      NativePlayer.test = true;
      JustAudioMediaKit.ensureInitialized(libmpv: library);
      directory = await Directory.systemTemp.createTemp('dayan_slow');
      Hive.init(directory.path);
      for (final name in ['settings', 'user', 'userNoBackup', 'cache']) {
        await Hive.openBox(name);
      }
      await File('${directory.path}/local.wav').writeAsBytes(wav);
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        if (refusals > 0) {
          if (request.method == 'GET') refusals--;
          request.response.statusCode = HttpStatus.forbidden;
          await request.response.close().catchError((_) {});
          return;
        }
        final response = request.response
          ..headers.contentType = ContentType('audio', 'wav')
          ..contentLength = wav.length;
        if (request.method == 'GET') response.add(wav);
        await response.close().catchError((_) {});
      });
    });
    tearDownAll(() async {
      await server.close(force: true);
      await Future<void>.delayed(const Duration(seconds: 2));
      await Hive.close();
      await directory.delete(recursive: true);
    });
    setUp(() async {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      offlineMode.value = false;
      playNextSongAutomatically.value = false;
      repeatNotifier.value = AudioServiceRepeatMode.none;
      gate = Completer<void>();
      refusals = 0;
      await Hive.box('cache').clear();
      await invalidateSongStreamCache(_slowId);
      songEngine = SongEngine(
        createClient: () => MockClient((request) async {
          await gate.future;
          return http.Response(
            jsonEncode({
              'playabilityStatus': {'status': 'OK'},
              'streamingData': {
                'adaptiveFormats': [
                  {
                    'itag': 140,
                    'url': 'http://127.0.0.1:${server.port}/slow.wav',
                    'mimeType': 'audio/mp4; codecs="mp4a.40.2"',
                    'bitrate': 130000,
                    'contentLength': '${wav.length}',
                  },
                ],
              },
            }),
            200,
          );
        }),
      );
      handler = MusifyAudioHandler();
      await handler.addPlaylistToQueue(
        [song('old', isLocal: true)],
        replace: true,
        startIndex: 0,
        shuffle: false,
      );
      await waitFor(() => audible() == 'old');
    });
    tearDown(() async {
      if (!gate.isCompleted) gate.complete();
      await handler.stop();
      await handler.audioPlayer.dispose();
      debugDefaultTargetPlatformOverride = null;
    });

    Future<void> startSlowSong() async {
      unawaited(handler.playNow(song(_slowId)));
      await waitFor(() => handler.mediaItem.value?.title == _slowId);
      await Future<void>.delayed(const Duration(milliseconds: 300));
    }

    test('play never brings back the old song while a new one loads', () async {
      await startSlowSong();
      expect(audible(), isNull);

      await handler.play();
      for (var i = 0; i < 20; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(audible(), isNull, reason: 'the screen shows the new song');
      }
      expect(
        handler.playbackState.value.processingState,
        AudioProcessingState.loading,
      );
      expect(handler.currentPositionData.position, Duration.zero);

      gate.complete();
      await waitFor(() => audible() == _slowId);
    });

    test('pausing while it loads keeps the new song paused', () async {
      await startSlowSong();
      await handler.pause();
      gate.complete();
      await waitFor(
        () =>
            handler.playbackState.value.processingState ==
            AudioProcessingState.ready,
      );
      await Future<void>.delayed(const Duration(milliseconds: 500));
      expect(audible(), isNull);

      await handler.play();
      await waitFor(() => audible() == _slowId);
    });

    test('an address that does not work is replaced', () async {
      refusals = 1;
      gate.complete();
      unawaited(handler.playNow(song(_slowId)));
      await waitFor(() => audible() == _slowId);
      expect(refusals, 0);
    });

    test('the old song never returns when a new one can not play', () async {
      refusals = 100;
      gate.complete();
      final problem = handler.loadProblems.first;
      unawaited(handler.playNow(song(_slowId)));
      expect(await problem.timeout(const Duration(seconds: 10)), _slowId);
      expect(handler.mediaItem.value?.title, _slowId);
      expect(audible(), isNull);

      // The play button tries again.
      refusals = 0;
      await handler.play();
      await waitFor(() => audible() == _slowId);
    });

    test('something else resuming the player cannot be heard', () async {
      await startSlowSong();
      // What Android does by itself after a notification sound.
      unawaited(handler.audioPlayer.play());
      await waitFor(() => !handler.audioPlayer.playing);
      gate.complete();
      await waitFor(() => audible() == _slowId);
    });
  }, skip: library == null ? 'Set MUSIFY_TEST_LIBMPV to run' : false);
}
