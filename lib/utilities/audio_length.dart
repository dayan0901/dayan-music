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

import 'dart:io';
import 'dart:typed_data';

/// The length YouTube writes into the address of a song.
Duration? streamLength(Uri uri) {
  final seconds = double.tryParse(uri.queryParameters['dur'] ?? '');
  return seconds == null || seconds <= 0
      ? null
      : Duration(milliseconds: (seconds * 1000).round());
}

/// The exact length of a downloaded song, added up from the index at the start
/// of the file. Null for files without one, which players measure correctly.
Future<Duration?> readAudioLength(File file) async {
  RandomAccessFile? input;
  try {
    input = await file.open();
    final size = await input.length();
    var offset = 0;
    // The index stands behind a few small boxes, before the sound.
    for (var box = 0; box < 8 && offset + 8 <= size; box++) {
      await input.setPosition(offset);
      final head = ByteData.sublistView(await input.read(8));
      final length = head.getUint32(0);
      final type = head.getUint32(4);
      if (length < 8) return null;
      if (type == _sidx) {
        return _addUp(ByteData.sublistView(await input.read(length - 8)));
      }
      offset += length;
    }
  } on FileSystemException {
    // The player reports the problem.
  } on RangeError {
    // Not the file it seemed to be.
  } finally {
    await input?.close();
  }
  return null;
}

const _sidx = 0x73696478;

Duration? _addUp(ByteData index) {
  final hasLongTimes = index.getUint8(0) != 0;
  final scale = index.getUint32(8);
  if (scale == 0) return null;
  var offset = 12 + (hasLongTimes ? 16 : 8) + 2;
  final count = index.getUint16(offset);
  offset += 2;
  var total = 0;
  for (var i = 0; i < count; i++) {
    total += index.getUint32(offset + i * 12 + 4);
  }
  return total == 0 ? null : Duration(milliseconds: total * 1000 ~/ scale);
}
