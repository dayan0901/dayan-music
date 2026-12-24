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

import 'dart:typed_data';

import 'package:just_audio_platform_interface/just_audio_platform_interface.dart';

/// Called for problems of the player, with the song or address it had.
void Function(String id, int code)? onWebPlayerError;

/// Called when the browser waits for a touch on the video, or no longer does.
void Function({required bool isBlocked})? onWebPlayerBlocked;

JustAudioPlatform? createWebAudio() => null;

/// Plays another video in place of the current one.
void replaceWebVideo(String id) {}

/// Moves the video to where the page left room, or hides it.
void placeWebVideo(
  double x,
  double y,
  double width,
  double height,
  double radius,
) {}

void hideLoadingScreen() {}

bool get isInstalledWebApp => false;

bool get isAppleBrowser => false;

/// Room for the notch and the line at the bottom of the screen.
(double, double) get webSafeArea => (0, 0);

bool get canListenInBrowser => false;

Future<String?> listenInBrowser(String? language) async => null;

Future<bool> speakInBrowser(String text, String language) async => false;

Future<bool> startWebRecording() async => false;

Future<({Uint8List bytes, Duration length})?> stopWebRecording() async => null;

void cancelWebRecording() {}

Future<({Uint8List bytes, int width, int height})?> shrinkInBrowser(
  Uint8List bytes,
  int maxSide,
) async => null;

/// An address the player can open for [bytes].
String webFileAddress(Uint8List bytes, String type) => '';

/// What stood behind the # of the address the app was opened with.
String get webStartHash => '';
