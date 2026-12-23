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

import 'package:musify/main.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/services/native_bridge.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/utilities/platform_utils.dart';

/// Keeps a mistaken setting from filling the phone in one go.
const _maxPerSession = 100;
const _startDelay = Duration(seconds: 20);

final _failedIds = <String>{};
int _downloaded = 0;
bool _isRunning = false;
bool _hasStarted = false;

/// Downloads liked songs one after another while the phone is on Wi-Fi.
void startAutoDownloads() {
  if (!isAndroidPlatform || _hasStarted) return;
  _hasStarted = true;
  userLikedSongsList.addListener(_run);
  autoDownloadLiked.addListener(_run);
  // Leaves the network to the home screen right after the start.
  Timer(_startDelay, _run);
}

Map? _nextSong() {
  for (final song in userLikedSongsList.value.whereType<Map>()) {
    final id = song['ytid']?.toString() ?? '';
    if (id.isNotEmpty &&
        !isSongAlreadyOffline(id) &&
        !_failedIds.contains(id)) {
      return song;
    }
  }
  return null;
}

Future<void> _run() async {
  if (_isRunning) return;
  _isRunning = true;
  try {
    while (autoDownloadLiked.value &&
        !offlineMode.value &&
        _downloaded < _maxPerSession) {
      final song = _nextSong();
      // Checked before every song, as the user may leave the Wi-Fi.
      if (song == null || !await NativeBridge.isUnmeteredNetwork()) return;
      if (await makeSongOffline(song)) {
        _downloaded++;
      } else {
        _failedIds.add(song['ytid'].toString());
      }
    }
  } catch (e, stackTrace) {
    logger.log('Auto download failed', error: e, stackTrace: stackTrace);
  } finally {
    _isRunning = false;
  }
}
