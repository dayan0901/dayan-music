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

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:musify/services/web/web_bridge.dart';
import 'package:musify/utilities/platform_utils.dart';

/// Features of the phone without a plugin: speech in and out, volume levelling,
/// network type and the home screen widget. All of them use what the phone
/// already has, so none needs a paid service.
class NativeBridge {
  const NativeBridge._();

  static const _channel = MethodChannel('dayan/native');

  /// Listens with the phone's own recogniser dialog. Returns the text, or null
  /// when nothing was said.
  ///
  /// Throws a [PlatformException] or [MissingPluginException] when the device
  /// has no speech recogniser.
  /// [done] and [cancel] name the buttons on an iPhone, which has no dialog of
  /// its own for this.
  static Future<String?> listen({
    String? languageTag,
    String? prompt,
    String? done,
    String? cancel,
  }) async {
    if (isWeb) {
      if (!canListenInBrowser) throw MissingPluginException();
      return listenInBrowser(languageTag);
    }
    final text = await _channel.invokeMethod<String>('listen', {
      'language': languageTag,
      'prompt': prompt,
      'done': done,
      'cancel': cancel,
    });
    final trimmed = text?.trim() ?? '';
    return trimmed.isEmpty ? null : trimmed;
  }

  /// Speaks [text] and completes when it is finished. Returns false when the
  /// phone could not speak it.
  static Future<bool> speak(String text, {required String languageTag}) async {
    if (isWeb) return speakInBrowser(text, languageTag);
    if (!isMobilePlatform) return false;
    return await _channel.invokeMethod<bool>('speak', {
          'text': text,
          'language': languageTag,
        }) ??
        false;
  }

  static Future<void> setVolumeLevelling(
    int sessionId, {
    required bool enabled,
  }) => _channel.invokeMethod<void>('setVolumeLevelling', {
    'sessionId': sessionId,
    'enabled': enabled,
  });

  /// Whether the phone is on Wi-Fi or another connection without a data limit.
  static Future<bool> isUnmeteredNetwork() async =>
      await _channel.invokeMethod<bool>('isUnmetered') ?? false;

  /// Whether this is a television or a box connected to one.
  static Future<bool> isTelevision() async {
    try {
      return await _channel.invokeMethod<bool>('isTelevision') ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  /// When the app was installed; updates do not change it.
  static Future<DateTime?> installedAt() async {
    try {
      final time = await _channel.invokeMethod<int>('installedAt');
      return time == null ? null : DateTime.fromMillisecondsSinceEpoch(time);
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  /// Opens Android's own installer for a downloaded version of this app.
  static Future<bool> installApp(String path) async =>
      await _channel.invokeMethod<bool>('installApp', {'path': path}) ?? false;

  /// Tells Android which mailboxes to look into while the app is closed. Null
  /// stops it.
  static Future<void> saveFriendMail(String? mail) =>
      _channel.invokeMethod<void>('saveFriendMail', {'mail': mail});

  /// Looks into them now.
  static Future<void> checkFriendMail() =>
      _channel.invokeMethod<void>('checkFriendMail');

  /// Asks for the permission to show notifications, if that is needed.
  static Future<bool> askForNotifications() async =>
      await _channel.invokeMethod<bool>('askForNotifications') ?? false;

  /// The alarm as Android keeps it.
  static Future<Map<String, dynamic>> readAlarm() async =>
      Map<String, dynamic>.from(
        await _channel.invokeMethod<Map>('readAlarm') ?? const {},
      );

  /// Changes what is in [values]. Returns when it rings next.
  static Future<int?> saveAlarm(Map<String, dynamic> values) =>
      _channel.invokeMethod<int>('saveAlarm', values);

  static Future<void> testAlarm() => _channel.invokeMethod<void>('testAlarm');
  static Future<void> stopAlarm() => _channel.invokeMethod<void>('stopAlarm');

  /// Android's estimate of the download speed, or null without a network.
  static Future<int?> downlinkKbps() async {
    try {
      return await _channel.invokeMethod<int>('downlinkKbps');
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  /// Starts recording a voice message, after asking for the microphone the
  /// first time. Returns false when the user does not allow it.
  static Future<bool> startRecording() async => isWeb
      ? await startWebRecording()
      : await _channel.invokeMethod<bool>('startRecording') ?? false;

  /// Ends the recording. Null when it was too short to be anything.
  static Future<({Uint8List bytes, Duration length})?> stopRecording() async {
    if (isWeb) return stopWebRecording();
    final result = await _channel.invokeMapMethod<String, Object>(
      'stopRecording',
    );
    if (result == null) return null;
    final file = File(result['path']! as String);
    final bytes = await file.readAsBytes();
    await file.delete();
    return (
      bytes: bytes,
      length: Duration(milliseconds: result['milliseconds']! as int),
    );
  }

  static Future<void> cancelRecording() async => isWeb
      ? cancelWebRecording()
      : await _channel.invokeMethod<void>('cancelRecording');

  /// A smaller JPEG of a photo, without details such as where it was taken.
  static Future<({Uint8List bytes, int width, int height})?> shrinkPhoto(
    Uint8List bytes, {
    int maxSide = 1600,
  }) async {
    if (isWeb) return shrinkInBrowser(bytes, maxSide);
    final result = await _channel.invokeMapMethod<String, Object>(
      'shrinkPhoto',
      {'bytes': bytes, 'maxSide': maxSide},
    );
    if (result == null) return null;
    return (
      bytes: result['bytes']! as Uint8List,
      width: result['width']! as int,
      height: result['height']! as int,
    );
  }

  static Future<void> updateWidget({
    required String title,
    required String artist,
    required bool isPlaying,
    String? coverPath,
  }) => _channel.invokeMethod<void>('updateWidget', {
    'title': title,
    'artist': artist,
    'isPlaying': isPlaying,
    'coverPath': coverPath,
  });

  /// Receives the names of widget buttons: `toggle`, `next` and `previous`.
  static void onWidgetAction(void Function(String action) handler) {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'widgetAction') handler(call.arguments as String);
    });
  }
}
