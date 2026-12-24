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

import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:musify/services/friends/friend_files.dart';
import 'package:musify/services/web/web_bridge.dart';

/// Keeps photos and recordings in the storage of the browser, as there are no
/// files. Only this website can read them.
class WebFriendFiles extends FriendFileStore {
  const WebFriendFiles() : super(_noFolder);

  static String _noFolder() => '';

  static LazyBox<Uint8List>? _box;

  /// Has to be called before anything else here.
  static Future<void> open() async =>
      _box = await Hive.openLazyBox<Uint8List>('friendFiles');

  @override
  bool has(String id, {required bool isPhoto}) => _box!.containsKey(id);

  @override
  Future<Uint8List> read(String id, {required bool isPhoto}) async =>
      (await _box!.get(id)) ?? (throw StateError('No file $id'));

  @override
  Future<void> save(String id, Uint8List bytes, {required bool isPhoto}) {
    if (!FriendFileStore.isSafe(id)) throw ArgumentError.value(id, 'id');
    return _box!.put(id, bytes);
  }

  @override
  Future<void> delete(String id, {required bool isPhoto}) => _box!.delete(id);

  @override
  ImageProvider photo(String id) => _StoredPhoto(id);

  @override
  Future<String> voiceAddress(String id) async =>
      webFileAddress(await read(id, isPhoto: false), 'audio/mp4');
}

@immutable
class _StoredPhoto extends ImageProvider<_StoredPhoto> {
  const _StoredPhoto(this.id);

  final String id;

  @override
  Future<_StoredPhoto> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(
    _StoredPhoto key,
    ImageDecoderCallback decode,
  ) => MultiFrameImageStreamCompleter(codec: _load(decode), scale: 1);

  Future<ui.Codec> _load(ImageDecoderCallback decode) async {
    final bytes = await const WebFriendFiles().read(id, isPhoto: true);
    return decode(await ui.ImmutableBuffer.fromUint8List(bytes));
  }

  @override
  bool operator ==(Object other) => other is _StoredPhoto && other.id == id;

  @override
  int get hashCode => id.hashCode;
}
