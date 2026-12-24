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

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

/// Largest photo or recording that is sent or accepted. Relays take 2 MB.
const maxFriendFileBytes = 1900 * 1024;

/// A photo or voice message in a chat.
@immutable
class FriendFile {
  const FriendFile({
    required this.key,
    required this.size,
    this.address,
    this.uploadedAt,
    this.seconds = 0,
    this.width = 0,
    this.height = 0,
  });

  /// Reads what a friend sent. Null for anything that makes no sense.
  static FriendFile? fromMap(dynamic map) {
    if (map is! Map || map['key'] is! String || map['size'] is! int) {
      return null;
    }
    int number(String name, int most) =>
        map[name] is int ? (map[name] as int).clamp(0, most) : 0;
    final size = map['size'] as int;
    if (size <= 0 || size > maxFriendFileBytes) return null;
    return FriendFile(
      key: map['key'] as String,
      size: size,
      address: map['address'] is String
          ? Uri.tryParse(map['address'] as String)
          : null,
      uploadedAt: map['uploadedAt'] is int
          ? DateTime.fromMillisecondsSinceEpoch(map['uploadedAt'] as int)
          : null,
      seconds: number('seconds', 600),
      width: number('width', 10000),
      height: number('height', 10000),
    );
  }

  /// Opens this one file and nothing else.
  final String key;
  final int size;

  /// Where a relay keeps it for now.
  final Uri? address;
  final DateTime? uploadedAt;

  /// Length of a recording.
  final int seconds;

  /// Shape of a photo, so that the chat does not jump when it is loaded.
  final int width;
  final int height;

  /// Relays delete files after three hours.
  bool get isUploaded =>
      address != null &&
      uploadedAt != null &&
      DateTime.now().difference(uploadedAt!) < const Duration(minutes: 150);

  FriendFile uploadedTo(Uri address) => FriendFile(
    key: key,
    size: size,
    address: address,
    uploadedAt: DateTime.now(),
    seconds: seconds,
    width: width,
    height: height,
  );

  /// The same file, still to be uploaded.
  FriendFile withoutAddress() => FriendFile(
    key: key,
    size: size,
    seconds: seconds,
    width: width,
    height: height,
  );

  Map<String, dynamic> toMap() => {
    'key': key,
    'size': size,
    'address': address?.toString(),
    'uploadedAt': uploadedAt?.millisecondsSinceEpoch,
    'seconds': seconds,
    'width': width,
    'height': height,
  };
}

/// Keeps photos and recordings on this phone, in a folder of the app that
/// other apps cannot read.
class FriendFileStore {
  const FriendFileStore(this.folder);

  final String Function() folder;

  static final _safeId = RegExp(r'^[\w-]{6,40}$');

  /// Whether [id] can be used as a file name. It may come from outside.
  static bool isSafe(String id) => _safeId.hasMatch(id);

  File fileOf(String id, {required bool isPhoto}) {
    if (!isSafe(id)) throw ArgumentError.value(id, 'id');
    return File('${folder()}/$id.${isPhoto ? 'jpg' : 'm4a'}');
  }

  bool has(String id, {required bool isPhoto}) =>
      fileOf(id, isPhoto: isPhoto).existsSync();

  Future<Uint8List> read(String id, {required bool isPhoto}) =>
      fileOf(id, isPhoto: isPhoto).readAsBytes();

  ImageProvider photo(String id) => FileImage(fileOf(id, isPhoto: true));

  /// What a player can open.
  Future<String> voiceAddress(String id) async =>
      fileOf(id, isPhoto: false).uri.toString();

  Future<void> save(String id, Uint8List bytes, {required bool isPhoto}) async {
    final file = fileOf(id, isPhoto: isPhoto);
    await file.parent.create(recursive: true);
    await file.writeAsBytes(bytes, flush: true);
  }

  Future<void> delete(String id, {required bool isPhoto}) async {
    try {
      await fileOf(id, isPhoto: isPhoto).delete();
    } on FileSystemException {
      // It was never downloaded.
    }
  }
}

final _cipher = AesGcm.with256bits();

/// A new key for one file.
String createFileKey() {
  final random = Random.secure();
  return base64UrlEncode(List.generate(32, (_) => random.nextInt(256)));
}

// In the background, as it takes long enough to make the chat stutter.
Future<Uint8List> sealFile(Uint8List bytes, String key) =>
    compute(_seal, (bytes, key));

Future<Uint8List> openFile(Uint8List sealed, String key) =>
    compute(_open, (sealed, key));

Future<Uint8List> _seal((Uint8List, String) input) async {
  final box = await _cipher.encrypt(
    input.$1,
    secretKey: SecretKey(base64Url.decode(input.$2)),
  );
  return box.concatenation();
}

Future<Uint8List> _open((Uint8List, String) input) async => Uint8List.fromList(
  await _cipher.decrypt(
    SecretBox.fromConcatenation(
      input.$1,
      nonceLength: _cipher.nonceLength,
      macLength: _cipher.macAlgorithm.macLength,
    ),
    secretKey: SecretKey(base64Url.decode(input.$2)),
  ),
);
