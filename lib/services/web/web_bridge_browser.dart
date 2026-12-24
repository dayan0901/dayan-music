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
import 'dart:convert';
import 'dart:js_interop';

import 'package:flutter/foundation.dart';
import 'package:just_audio_platform_interface/just_audio_platform_interface.dart';
import 'package:just_audio_web/just_audio_web.dart';

// The other half is in web/dayan.js.
@JS('dayanWeb')
external _DayanWeb get _web;

extension type _DayanWeb._(JSObject _) implements JSObject {
  external void load(String kind, String address, double start);
  external void play();
  external void pause();
  external void seek(double seconds);
  external void stop();
  external void setRate(double value);
  external void setVolume(double value);
  external void place(
    double x,
    double y,
    double width,
    double height,
    double radius,
  );
  external void onEvent(JSFunction callback);
  external bool canListen();
  external bool isInstalled();
  external bool isApple();
  external JSArray<JSNumber> safeArea();
  external JSPromise<JSString> listen(String? language);
  external JSPromise<JSBoolean> speak(String text, String language);
  external JSPromise<JSBoolean> startRecording();
  external JSPromise<_Recording?> stopRecording();
  external void cancelRecording();
  external JSPromise<_Picture> shrink(JSUint8Array bytes, int side);
  external String fileAddress(JSUint8Array bytes, String type);
  external void ready();
}

extension type _Recording._(JSObject _) implements JSObject {
  external JSUint8Array get bytes;
  external int get milliseconds;
}

extension type _Picture._(JSObject _) implements JSObject {
  external JSUint8Array get bytes;
  external int get width;
  external int get height;
}

void Function(String id, int code)? onWebPlayerError;
void Function({required bool isBlocked})? onWebPlayerBlocked;

JustAudioPlatform? createWebAudio() => _WebAudio();

void replaceWebVideo(String id) {
  _web
    ..load('video', id, 0)
    ..play();
}

void placeWebVideo(
  double x,
  double y,
  double width,
  double height,
  double radius,
) => _web.place(x, y, width, height, radius);

void hideLoadingScreen() => _web.ready();

bool get isInstalledWebApp => _web.isInstalled();

bool get isAppleBrowser => _web.isApple();

(double, double) get webSafeArea {
  final area = _web.safeArea().toDart;
  return (area[0].toDartDouble, area[1].toDartDouble);
}

bool get canListenInBrowser => _web.canListen();

Future<String?> listenInBrowser(String? language) async {
  final text = (await _web.listen(language).toDart).toDart.trim();
  return text.isEmpty ? null : text;
}

Future<bool> speakInBrowser(String text, String language) async =>
    (await _web.speak(text, language).toDart).toDart;

Future<bool> startWebRecording() async =>
    (await _web.startRecording().toDart).toDart;

Future<({Uint8List bytes, Duration length})?> stopWebRecording() async {
  final result = await _web.stopRecording().toDart;
  if (result == null) return null;
  return (
    bytes: result.bytes.toDart,
    length: Duration(milliseconds: result.milliseconds),
  );
}

void cancelWebRecording() => _web.cancelRecording();

Future<({Uint8List bytes, int width, int height})?> shrinkInBrowser(
  Uint8List bytes,
  int maxSide,
) async {
  final result = await _web.shrink(bytes.toJS, maxSide).toDart;
  return (
    bytes: result.bytes.toDart,
    width: result.width,
    height: result.height,
  );
}

String webFileAddress(Uint8List bytes, String type) =>
    _web.fileAddress(bytes.toJS, type);

@JS('dayanStartHash')
external String? get _startHash;

String get webStartHash => _startHash ?? '';

/// The first player is the one for music. Voice messages use the usual one.
class _WebAudio extends JustAudioPlatform {
  final _others = JustAudioPlugin();
  _MusicPlayer? _music;

  @override
  Future<AudioPlayerPlatform> init(InitRequest request) async {
    if (_music != null) return _others.init(request);
    return _music = _MusicPlayer(request.id);
  }

  @override
  Future<DisposePlayerResponse> disposePlayer(
    DisposePlayerRequest request,
  ) async {
    if (_music?.id != request.id) return _others.disposePlayer(request);
    _web.stop();
    _music = null;
    return DisposePlayerResponse();
  }

  @override
  Future<DisposeAllPlayersResponse> disposeAllPlayers(
    DisposeAllPlayersRequest request,
  ) async {
    _web.stop();
    _music = null;
    return _others.disposeAllPlayers(request);
  }
}

class _MusicPlayer extends AudioPlayerPlatform {
  _MusicPlayer(super.id) {
    _web.onEvent(_onEvent.toJS);
  }

  final _events = StreamController<PlaybackEventMessage>.broadcast();
  final _data = StreamController<PlayerDataMessage>.broadcast();
  bool? _wasPlaying;

  @override
  Stream<PlaybackEventMessage> get playbackEventMessageStream => _events.stream;

  @override
  Stream<PlayerDataMessage> get playerDataMessageStream => _data.stream;

  static Duration _duration(Object? seconds) =>
      Duration(milliseconds: ((seconds! as num) * 1000).round());

  void _onEvent(String text) {
    final event = jsonDecode(text) as Map<String, dynamic>;
    switch (event['type']) {
      case 'blocked':
        onWebPlayerBlocked?.call(isBlocked: event['value'] == true);
      case 'error':
        onWebPlayerError?.call('${event['id']}', event['code'] as int);
      case 'state':
        final length = _duration(event['duration']);
        _events.add(
          PlaybackEventMessage(
            processingState: ProcessingStateMessage.values.byName(
              event['state'] as String,
            ),
            updateTime: DateTime.now(),
            updatePosition: _duration(event['position']),
            bufferedPosition: _duration(event['buffered']),
            duration: length > Duration.zero ? length : null,
            icyMetadata: null,
            currentIndex: 0,
            androidAudioSessionId: null,
          ),
        );
        final isPlaying = event['playing'] == true;
        if (isPlaying == _wasPlaying) return;
        _wasPlaying = isPlaying;
        _data.add(PlayerDataMessage(playing: isPlaying));
    }
  }

  @override
  Future<LoadResponse> load(LoadRequest request) async {
    final address = _addressOf(request.audioSourceMessage);
    final start = (request.initialPosition ?? Duration.zero).inMilliseconds;
    final isVideo = address.scheme == 'youtube';
    _web.load(
      isVideo ? 'video' : 'audio',
      isVideo ? address.path : address.toString(),
      start / 1000,
    );
    return LoadResponse(duration: null);
  }

  static Uri _addressOf(AudioSourceMessage source) => switch (source) {
    ConcatenatingAudioSourceMessage(:final children) => _addressOf(
      children.first,
    ),
    ClippingAudioSourceMessage(:final child) => _addressOf(child),
    UriAudioSourceMessage(:final uri) => Uri.parse(uri),
    _ => throw UnsupportedError('$source'),
  };

  @override
  Future<PlayResponse> play(PlayRequest request) async {
    _wasPlaying = true;
    _web.play();
    return PlayResponse();
  }

  @override
  Future<PauseResponse> pause(PauseRequest request) async {
    _wasPlaying = false;
    _web.pause();
    return PauseResponse();
  }

  @override
  Future<SeekResponse> seek(SeekRequest request) async {
    _web.seek((request.position ?? Duration.zero).inMilliseconds / 1000);
    return SeekResponse();
  }

  @override
  Future<SetVolumeResponse> setVolume(SetVolumeRequest request) async {
    _web.setVolume(request.volume);
    return SetVolumeResponse();
  }

  @override
  Future<SetSpeedResponse> setSpeed(SetSpeedRequest request) async {
    _web.setRate(request.speed);
    return SetSpeedResponse();
  }

  @override
  Future<DisposeResponse> dispose(DisposeRequest request) async {
    _web.stop();
    return DisposeResponse();
  }

  // Nothing in the app needs these in a browser, but the player sets them.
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
}
