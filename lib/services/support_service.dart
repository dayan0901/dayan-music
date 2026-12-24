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
import 'package:hive_ce/hive_ce.dart';
import 'package:musify/services/native_bridge.dart';
import 'package:musify/utilities/platform_utils.dart';
import 'package:musify/utilities/tv.dart';

/// One thing to copy, such as an account number.
typedef PaymentDetail = ({String label, String value});

/// Where a coffee for Dayan can be sent. The owner gave these details to be
/// shown to every listener.
///
/// Money goes wherever these point to. After changing one, read the QR codes in
/// `assets/support/` again: they hold the same numbers.
abstract final class SupportAccounts {
  static const name = 'DIYAN ANEEQ';
  static const easypaisa = '03416485939';
  static const meezanAccount = '00300115131711';
  static const meezanIban = 'PK23MEZN0000300115131711';
  static const meezanBranch = 'MEEZAN DIGITAL CENTRE';
  static const binanceAddress = '0xafeb4c07191db1e0ad8233db8b20ad6d121f93e4';
}

/// Decides when to ask for a coffee: once, a week after the app was installed,
/// and again a week later only if the listener left that box ticked.
class SupportReminder {
  SupportReminder({
    required this.read,
    required this.write,
    required this.installedAt,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final int? Function() read;
  final Future<void> Function(int value) write;
  final Future<DateTime?> Function() installedAt;
  final DateTime Function() _now;

  static const pause = Duration(days: 7);

  /// Stored instead of a time when the listener does not want to be asked.
  static const _never = 0;

  /// Whether to ask now. The first call only starts the week.
  ///
  /// [isNew] is someone who has just opened the app for the first time, maybe
  /// long after installing it.
  Future<bool> isDue({bool isNew = false}) async {
    final now = _now();
    var next = read();
    if (next == _never) return false;
    if (next == null) {
      final start = isNew ? now : await installedAt() ?? now;
      next = start.add(pause).millisecondsSinceEpoch;
      await write(next);
    }
    // The clock of the phone was ahead when this was stored.
    if (next > now.add(pause).millisecondsSinceEpoch) {
      await askLater();
      return false;
    }
    return now.millisecondsSinceEpoch >= next;
  }

  Future<void> askLater() => write(_now().add(pause).millisecondsSinceEpoch);

  Future<void> neverAskAgain() => write(_never);
}

const _nextKey = 'supportNextAt';

final supportReminder = SupportReminder(
  read: () => Hive.box('settings').get(_nextKey) as int?,
  write: (value) => Hive.box('settings').put(_nextKey, value),
  installedAt: NativeBridge.installedAt,
);

/// Only the Android app asks: not the browser version, and not televisions,
/// where nothing can be copied.
Future<bool> shouldAskForCoffee({bool isNew = false}) async =>
    isAndroidPlatform && !isTv && await supportReminder.isDue(isNew: isNew);
