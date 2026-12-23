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

import 'package:musify/services/native_bridge.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/utilities/platform_utils.dart';

final networkQuality = NetworkQuality();

/// The quality to load songs in: `low`, `medium` or `high`.
String effectiveAudioQuality() {
  final setting = audioQualitySetting.value;
  return setting == 'auto' ? networkQuality.current : setting;
}

/// Picks a sound quality the connection can keep up with.
class NetworkQuality {
  NetworkQuality({DateTime Function()? now}) : _now = now ?? DateTime.now;

  static const _levels = ['low', 'medium', 'high'];

  /// How long a slow moment is remembered before trying more again.
  static const _memory = Duration(minutes: 10);

  final DateTime Function() _now;
  int _speedLevel = 2;
  int _reportedLevel = 2;
  DateTime _reportedAt = DateTime.fromMillisecondsSinceEpoch(0);

  String get current => _levels[_level];

  int get _level {
    final isRecent = _now().difference(_reportedAt) < _memory;
    return isRecent && _reportedLevel < _speedLevel
        ? _reportedLevel
        : _speedLevel;
  }

  /// Playback had to wait for the network. The next song is loaded smaller.
  void reportSlow() {
    final level = _level;
    _reportedLevel = level > 0 ? level - 1 : 0;
    _reportedAt = _now();
  }

  /// Uses the speed Android estimates for the connection.
  void applyDownlink(int? kilobitsPerSecond) {
    if (kilobitsPerSecond == null || kilobitsPerSecond <= 0) return;
    _speedLevel = switch (kilobitsPerSecond) {
      // The best sound needs only about 150 kbit/s, so there is headroom.
      < 200 => 0,
      < 400 => 1,
      _ => 2,
    };
  }

  Future<void> refresh() async {
    if (!isAndroidPlatform || audioQualitySetting.value != 'auto') return;
    applyDownlink(await NativeBridge.downlinkKbps());
  }
}
