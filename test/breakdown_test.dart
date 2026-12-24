import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:just_audio_platform_interface/just_audio_platform_interface.dart';
import 'package:musify/services/audio_service.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/services/youtube/song_engine.dart';

const _id = 'YQHsXMglC9A';

/// Behaves like Android's player: when the address dies it goes idle, and
/// play does nothing from then on.
class _Players extends JustAudioPlatform {
  final loads = <({String url, Duration position})>[];
  final dead = <String>{};

  /// just_audio takes a new one after an error.
  _Player? last;

  bool get isHeard => last?.isHeard ?? false;

  @override
  Future<AudioPlayerPlatform> init(InitRequest request) async {
    return last = _Player(request.id, this);
  }

  @override
  Future<DisposePlayerResponse> disposePlayer(DisposePlayerRequest request) =>
      Future.value(DisposePlayerResponse());
}

class _Player extends AudioPlayerPlatform {
  _Player(super.id, this._all);

  final _Players _all;
  final _events = StreamController<PlaybackEventMessage>.broadcast();
  bool isPlaying = false;
  bool _isReady = false;
  Duration position = Duration.zero;

  bool get isHeard => isPlaying && _isReady;

  void _tell({int? errorCode}) => _events.add(
    PlaybackEventMessage(
      processingState: _isReady
          ? ProcessingStateMessage.ready
          : ProcessingStateMessage.idle,
      updateTime: DateTime.now(),
      updatePosition: position,
      bufferedPosition: position,
      duration: const Duration(minutes: 5),
      icyMetadata: null,
      currentIndex: 0,
      androidAudioSessionId: null,
      errorCode: errorCode,
      errorMessage: errorCode == null ? null : 'Source error',
    ),
  );

  void breakDown(Duration at) {
    position = at;
    _all.dead.add(_all.loads.last.url);
    _isReady = false;
    _tell(errorCode: 0);
  }

  @override
  Stream<PlaybackEventMessage> get playbackEventMessageStream => _events.stream;

  @override
  Future<LoadResponse> load(LoadRequest request) async {
    var source = request.audioSourceMessage;
    while (source is! UriAudioSourceMessage) {
      source = switch (source) {
        final ConcatenatingAudioSourceMessage list => list.children.first,
        final ClippingAudioSourceMessage clip => clip.child,
        _ => throw StateError('$source'),
      };
    }
    position = request.initialPosition ?? Duration.zero;
    _all.loads.add((url: source.uri, position: position));
    if (_all.dead.contains(source.uri)) {
      _tell(errorCode: 0);
      throw PlatformException(code: '0', message: 'Source error');
    }
    _isReady = true;
    _tell();
    return LoadResponse(duration: const Duration(minutes: 5));
  }

  @override
  Future<PlayResponse> play(PlayRequest request) async {
    isPlaying = true;
    return PlayResponse();
  }

  @override
  Future<PauseResponse> pause(PauseRequest request) async {
    isPlaying = false;
    return PauseResponse();
  }

  @override
  Future<SeekResponse> seek(SeekRequest request) async => SeekResponse();
  @override
  Future<SetVolumeResponse> setVolume(SetVolumeRequest request) async =>
      SetVolumeResponse();
  @override
  Future<SetSpeedResponse> setSpeed(SetSpeedRequest request) async =>
      SetSpeedResponse();
  @override
  Future<SetPitchResponse> setPitch(SetPitchRequest request) async =>
      SetPitchResponse();
  @override
  Future<SetSkipSilenceResponse> setSkipSilence(
    SetSkipSilenceRequest request,
  ) async => SetSkipSilenceResponse();
  @override
  Future<SetLoopModeResponse> setLoopMode(SetLoopModeRequest request) async =>
      SetLoopModeResponse();
  @override
  Future<SetShuffleModeResponse> setShuffleMode(
    SetShuffleModeRequest request,
  ) async => SetShuffleModeResponse();
  @override
  Future<SetShuffleOrderResponse> setShuffleOrder(
    SetShuffleOrderRequest request,
  ) async => SetShuffleOrderResponse();
  @override
  Future<SetAndroidAudioAttributesResponse> setAndroidAudioAttributes(
    SetAndroidAudioAttributesRequest request,
  ) async => SetAndroidAudioAttributesResponse();
  @override
  Future<AudioEffectSetEnabledResponse> audioEffectSetEnabled(
    AudioEffectSetEnabledRequest request,
  ) async => AudioEffectSetEnabledResponse();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Players players;
  late MusifyAudioHandler handler;
  late Directory directory;
  var addresses = 0;

  Future<void> waitFor(bool Function() condition) async {
    final timeout = DateTime.now().add(const Duration(seconds: 5));
    while (!condition()) {
      if (DateTime.now().isAfter(timeout)) fail('The player stays silent');
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
  }

  setUpAll(() async {
    directory = Directory.systemTemp.createTempSync('dayan_breakdown');
    Hive.init(directory.path);
    for (final name in ['settings', 'user', 'userNoBackup', 'cache']) {
      await Hive.openBox(name);
    }
  });
  setUp(() async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    JustAudioPlatform.instance = players = _Players();
    addresses = 0;
    playNextSongAutomatically.value = false;
    await invalidateSongStreamCache(_id);
    songEngine = SongEngine(
      pause: Duration.zero,
      createClient: () => MockClient((request) async {
        if (request.url.path != '/youtubei/v1/player') {
          return http.Response('', 206);
        }
        return http.Response(
          jsonEncode({
            'playabilityStatus': {'status': 'OK'},
            'streamingData': {
              'adaptiveFormats': [
                {
                  'itag': 140,
                  'url': 'https://audio.test/${++addresses}',
                  'mimeType': 'audio/mp4; codecs="mp4a.40.2"',
                  'bitrate': 130000,
                  'contentLength': '4000',
                },
              ],
            },
          }),
          200,
        );
      }),
    );
    handler = MusifyAudioHandler();
    unawaited(
      handler.playNow({
        'ytid': _id,
        'title': 'Hello',
        'artist': 'Adele',
        'highResImage': '',
        'lowResImage': '',
        'isLive': false,
      }),
    );
    await waitFor(() => players.isHeard && !handler.isLoadingSong);
  });
  tearDown(() async {
    await handler.stop();
    debugDefaultTargetPlatformOverride = null;
  });

  test('a song whose address dies goes on where it was', () async {
    const position = Duration(minutes: 2, seconds: 5);
    players.last!.breakDown(position);
    await waitFor(() => players.loads.length == 2 && players.isHeard);
    expect(players.loads.last.url, isNot(players.loads.first.url));
    expect(players.loads.last.position, position);
    expect(handler.mediaItem.value?.title, 'Hello');

    // The next song starts at its beginning again.
    await handler.playAgain();
    expect(handler.isLoadingSong, isFalse);
  });

  test('it gives up after a few times, and play tries again', () async {
    final problem = handler.loadProblems.first;
    for (var i = 0; i < 3; i++) {
      players.last!.breakDown(const Duration(minutes: 1));
      await waitFor(() => players.isHeard && !handler.isLoadingSong);
    }
    players.last!.breakDown(const Duration(minutes: 1));
    expect(await problem.timeout(const Duration(seconds: 5)), 'Hello');
    await waitFor(
      () =>
          !handler.playbackState.value.playing &&
          handler.playbackState.value.processingState ==
              AudioProcessingState.ready,
    );
    final tries = players.loads.length;
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(players.loads, hasLength(tries));
    expect(handler.currentPositionData.position, const Duration(minutes: 1));

    await handler.play();
    await waitFor(() => players.isHeard);
    expect(players.loads.last.position, const Duration(minutes: 1));
  });
}
