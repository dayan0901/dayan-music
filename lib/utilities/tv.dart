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
import 'dart:io';

import 'package:musify/services/native_bridge.dart';
import 'package:musify/utilities/platform_utils.dart';

bool _isTv = false;

/// Whether the app runs on a television, where a remote control replaces
/// fingers. Known before the first frame and never changes.
bool get isTv => _isTv;

Future<void> detectTv() async {
  _isTv = isAndroidPlatform
      ? await NativeBridge.isTelevision()
      // For trying the television look on a computer.
      : !isWeb && Platform.environment['DAYAN_TV'] == '1';
}

/// Only for tests.
void debugSetTv({required bool value}) => _isTv = value;

/// Collects quick presses, so that holding a button does not cause a request
/// for each of them.
class Settled<T> {
  Settled(this.onSettled, {this.delay = const Duration(milliseconds: 350)});

  final void Function(T value) onSettled;
  final Duration delay;
  Timer? _timer;
  T? _value;

  /// The value that is waiting, or null.
  T? get pending => _value;

  void add(T value) {
    _value = value;
    _timer?.cancel();
    _timer = Timer(delay, () {
      _value = null;
      onSettled(value);
    });
  }

  void dispose() => _timer?.cancel();
}
