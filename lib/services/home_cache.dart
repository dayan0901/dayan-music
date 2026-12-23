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
import 'package:musify/services/data_manager.dart';

/// How long a stored row is still worth showing.
const _maxAge = Duration(days: 3);

/// Leaves the network to what the user does right after opening the app.
const _refreshDelay = Duration(seconds: 8);

/// Shows the row stored under [key] at once and prepares a new one in the
/// background for the next visit. Swapping rows while the user is looking
/// would make the page jump. Without a stored row, or with [refresh], it waits
/// for a new one.
Future<T?> loadWithHomeCache<T>(
  String key, {
  required Future<T?> Function() load,
  required dynamic Function(T value) encode,
  required T? Function(dynamic stored) decode,
  bool refresh = false,
}) async {
  final cacheKey = 'home_v1_$key';

  Future<T?> loadAndStore() async {
    try {
      final value = await load();
      if (value != null) {
        unawaited(addOrUpdateData('cache', cacheKey, encode(value)));
      }
      return value;
    } catch (e, stackTrace) {
      // A row that fails is left out rather than breaking the page.
      logger.log('Home row failed: $key', error: e, stackTrace: stackTrace);
      return null;
    }
  }

  if (!refresh) {
    final stored = await getData('cache', cacheKey, cachingDuration: _maxAge);
    final value = stored == null ? null : decode(stored);
    if (value != null) {
      Timer(_refreshDelay, () => unawaited(loadAndStore()));
      return value;
    }
  }
  return loadAndStore();
}
