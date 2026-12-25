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
import 'dart:math';

import 'package:hive_ce/hive_ce.dart';
import 'package:http/http.dart' as http;
import 'package:musify/constants/version.dart';
import 'package:musify/utilities/platform_utils.dart';

/// The public counter of Dayan. It shows numbers only.
const usageCounterPage = 'https://dayan-music.goatcounter.com';

/// Tells the counter that somebody uses the app: once for a new installation,
/// once a day and once an hour while it is open. Nothing about the user, the
/// phone or the music is sent, and two visits cannot be connected, as every
/// one carries another random number.
class UsageCounter {
  UsageCounter({
    required this._read,
    required this._write,
    http.Client? client,
    DateTime Function()? now,
    Random? random,
  }) : _client = client ?? http.Client(),
       _now = now ?? DateTime.now,
       _random = random ?? Random.secure();

  final dynamic Function(String key) _read;
  final Future<void> Function(String key, dynamic value) _write;
  final http.Client _client;
  final DateTime Function() _now;
  final Random _random;
  Timer? _timer;

  static const _offKey = 'usageCounterOff';
  static const _newKey = 'usageCountedNew';
  static const _dayKey = 'usageCountedDay';
  static const _hourKey = 'usageCountedHour';

  bool get isOn => _read(_offKey) != true;

  Future<void> setOn({required bool isOn}) async {
    await _write(_offKey, !isOn);
    if (isOn) {
      start();
    } else {
      stop();
    }
  }

  /// Counts now and then every hour, until [stop].
  void start() {
    if (!isOn || _timer != null) return;
    unawaited(count());
    _timer = Timer.periodic(
      const Duration(minutes: 20),
      (_) => unawaited(count()),
    );
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
  }

  bool _isBusy = false;

  /// Counts what is due. What fails is tried again the next time.
  Future<void> count() async {
    if (!isOn || _isBusy) return;
    _isBusy = true;
    try {
      final now = _now().toUtc();
      final day = '${now.year}-${now.month}-${now.day}';
      for (final (key, value, path) in [
        (_newKey, 'yes', 'new'),
        (_dayKey, day, 'today'),
        (_hourKey, '$day-${now.hour}', 'now'),
      ]) {
        if (_read(key) == value) continue;
        if (!await _send(path)) return;
        await _write(key, value);
      }
    } finally {
      _isBusy = false;
    }
  }

  Future<bool> _send(String what) async {
    final place = isWeb
        ? 'browser'
        : isAndroidPlatform
        ? 'android'
        : 'computer';
    final number = _random.nextInt(0x7fffffff).toRadixString(36);
    try {
      final response = await _client
          .get(
            Uri.parse('$usageCounterPage/count').replace(
              queryParameters: {
                'p': '/app/$what',
                't': 'Dayan $what',
                'q': 'utm_source=$place-$dayanVersion',
                'rnd': number,
              },
            ),
            headers: isWeb
                ? null
                // The random number keeps people who share one connection
                // apart; it is a new one each time.
                : {'User-Agent': 'Mozilla/5.0 (Dayan $dayanVersion; $number)'},
          )
          .timeout(const Duration(seconds: 12));
      return response.statusCode < 300;
    } catch (_) {
      // Without a connection, or while the counter is away. Not important.
      return false;
    }
  }
}

final usageCounter = UsageCounter(
  read: (key) => Hive.box('userNoBackup').get(key),
  write: (key, value) => Hive.box('userNoBackup').put(key, value),
);
