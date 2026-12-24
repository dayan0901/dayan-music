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

import 'package:hive_ce/hive.dart';
import 'package:musify/services/io_service.dart';

const _folderKey = 'dataFolder';

/// An iPhone gives the app a new folder with every installation and brings the
/// files along. Downloads are remembered with their whole path, so those
/// have to follow, or they would seem lost.
///
/// Has to run before anything else reads the boxes.
Future<void> moveStoredPaths() async {
  final settings = Hive.box('settings');
  final before = settings.get(_folderKey);
  final now = applicationDirPath;
  if (before == now) return;
  if (before is String && before.isNotEmpty) {
    for (final name in const ['user', 'userNoBackup']) {
      final box = Hive.box(name);
      for (final key in box.keys.toList()) {
        final value = box.get(key);
        final moved = movePaths(value, before, now);
        if (!identical(moved, value)) await box.put(key, moved);
      }
    }
  }
  await settings.put(_folderKey, now);
}

/// Replaces the folder [from] with [to] in every path inside of [value].
/// Returns [value] itself when there was none.
Object? movePaths(Object? value, String from, String to) {
  if (value is String) {
    return value.startsWith('$from/')
        ? '$to${value.substring(from.length)}'
        : value;
  }
  if (value is List) {
    final moved = [for (final item in value) movePaths(item, from, to)];
    for (var i = 0; i < moved.length; i++) {
      if (!identical(moved[i], value[i])) return moved;
    }
  } else if (value is Map) {
    final moved = {
      for (final entry in value.entries)
        entry.key: movePaths(entry.value, from, to),
    };
    for (final key in moved.keys) {
      if (!identical(moved[key], value[key])) return moved;
    }
  }
  return value;
}
