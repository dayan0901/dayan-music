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

import 'package:flutter/foundation.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:musify/services/data_manager.dart';

const _storageKey = 'recentSearchSongs';
const maxRecentSearchSongs = 20;

/// Songs the user opened from a search, newest first.
final recentSearchSongs = ValueNotifier<List<Map>>(_read());

List<Map> _read() {
  final stored = Hive.box('user').get(_storageKey);
  return stored is List ? stored.whereType<Map>().toList() : const [];
}

void reloadRecentSearchSongs() => recentSearchSongs.value = _read();

/// Puts [song] at the front of [songs] without repeating it.
List<Map> withRecentSong(List<Map> songs, Map song) => [
  Map<String, dynamic>.from(song),
  ...songs.where((other) => other['ytid'] != song['ytid']),
].take(maxRecentSearchSongs).toList();

void addRecentSearchSong(Map song) {
  if ((song['ytid']?.toString() ?? '').isEmpty) return;
  _write(withRecentSong(recentSearchSongs.value, song));
}

void removeRecentSearchSong(Map song) => _write(
  recentSearchSongs.value
      .where((other) => other['ytid'] != song['ytid'])
      .toList(),
);

void clearRecentSearchSongs() => _write(const []);

void _write(List<Map> songs) {
  recentSearchSongs.value = songs;
  unawaited(addOrUpdateData<List>('user', _storageKey, songs));
}
