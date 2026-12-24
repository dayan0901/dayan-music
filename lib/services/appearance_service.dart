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

import 'package:audio_service/audio_service.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/main.dart';
import 'package:musify/theme/palettes.dart';
import 'package:musify/theme/skins.dart';

final appSkin = ValueNotifier<AppSkin>(_readSkin());

/// The chosen palette id; may be [albumPaletteId] or [customPaletteId].
final paletteId = ValueNotifier<String>(_readPaletteId());

/// The colours in use right now.
final activePalette = ValueNotifier<AppPalette>(_resolvePalette());

StreamSubscription<MediaItem?>? _albumSubscription;
String? _albumPaletteSongId;

AppSkin _readSkin() {
  final name = Hive.box('settings').get('skin');
  return AppSkin.values.firstWhere(
    (skin) => skin.name == name,
    orElse: () => AppSkin.dayan,
  );
}

String _readPaletteId() =>
    Hive.box('settings').get('palette', defaultValue: 'emerald').toString();

/// The colour behind the "make your own" palette.
Color readCustomColor() {
  final value = Hive.box('settings').get('customPaletteColor');
  return value is int ? Color(value) : const Color(0xFF7C5CFF);
}

AppPalette _resolvePalette() {
  final id = paletteId.value;
  if (id == customPaletteId) {
    return AppPalette.fromColor(
      readCustomColor(),
      id: customPaletteId,
      name: 'Custom',
    );
  }
  // Album colours start from the default until a cover has been read.
  return findPalette(id) ?? appPalettes.first;
}

/// The colours [skin] was designed with, for showing it before it is chosen.
AppPalette paletteOfSkin(AppSkin skin) =>
    findPalette(skin.paletteId) ?? appPalettes.first;

/// Applies a look together with the palette designed for it.
void selectSkin(AppSkin skin) {
  appSkin.value = skin;
  unawaited(Hive.box('settings').put('skin', skin.name));
  selectPalette(skin.paletteId);
}

void selectPalette(String id) {
  paletteId.value = id;
  unawaited(Hive.box('settings').put('palette', id));
  _applyPalette();
}

void selectCustomColor(Color color) {
  unawaited(Hive.box('settings').put('customPaletteColor', color.toARGB32()));
  selectPalette(customPaletteId);
}

/// Re-reads everything after a backup was restored.
void reloadAppearanceFromStorage() {
  appSkin.value = _readSkin();
  paletteId.value = _readPaletteId();
  _applyPalette();
}

void _applyPalette() {
  if (paletteId.value == albumPaletteId) {
    _albumPaletteSongId = null;
    final item = audioHandler.mediaItem.value;
    if (item == null) {
      activePalette.value = appPalettes.first;
    } else {
      unawaited(_updateFromCover(item));
    }
    return;
  }
  activePalette.value = _resolvePalette();
}

/// Starts following song covers. Called once the audio handler exists.
void startAlbumColors() {
  _albumSubscription ??= audioHandler.mediaItem.listen((item) {
    if (item != null && paletteId.value == albumPaletteId) {
      unawaited(_updateFromCover(item));
    }
  });
}

Future<void> _updateFromCover(MediaItem item) async {
  if (_albumPaletteSongId == item.id) return;
  _albumPaletteSongId = item.id;

  final cover = coverImageOf(item);
  if (cover == null) return;
  try {
    final scheme = await ColorScheme.fromImageProvider(
      provider: ResizeImage(cover, width: 96, policy: ResizeImagePolicy.fit),
      brightness: Brightness.dark,
    ).timeout(const Duration(seconds: 10));
    // The song or the palette may have changed while the cover loaded.
    if (_albumPaletteSongId != item.id || paletteId.value != albumPaletteId) {
      return;
    }
    activePalette.value = AppPalette.fromColor(
      scheme.primary,
      id: albumPaletteId,
      name: 'Album',
    );
  } catch (e, stackTrace) {
    if (_albumPaletteSongId == item.id) _albumPaletteSongId = null;
    logger.log('Album colours failed', error: e, stackTrace: stackTrace);
  }
}

/// The cover of [item], or null when it has none.
ImageProvider? coverImageOf(MediaItem item) {
  final uri = item.artUri;
  if (uri == null) return null;
  if (uri.scheme == 'file') {
    final path = item.extras?['artWorkPath']?.toString() ?? uri.toFilePath();
    return FileImage(File(path));
  }
  return uri.hasAuthority ? CachedNetworkImageProvider(uri.toString()) : null;
}
