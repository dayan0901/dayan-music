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
import 'package:http/http.dart' as http;
import 'package:musify/main.dart';
import 'package:musify/services/native_bridge.dart';
import 'package:path_provider/path_provider.dart';
import 'package:rxdart/rxdart.dart';

StreamSubscription<void>? _subscription;
String? _coverSongId;
String? _coverPath;

/// Keeps the Android home screen widget showing the current song.
void startHomeWidgetUpdates() {
  NativeBridge.onWidgetAction((action) {
    switch (action) {
      case 'toggle':
        unawaited(
          audioHandler.audioPlayer.playing
              ? audioHandler.pause()
              : audioHandler.play(),
        );
      case 'next':
        unawaited(audioHandler.skipToNext());
      case 'previous':
        unawaited(audioHandler.skipToPrevious());
    }
  });

  _subscription ??=
      Rx.combineLatest2(
            audioHandler.mediaItem,
            audioHandler.playbackState.map((state) => state.playing).distinct(),
            (MediaItem? item, bool isPlaying) => (item, isPlaying),
          )
          .debounceTime(const Duration(milliseconds: 250))
          .listen((state) => unawaited(_update(state.$1, state.$2)));
}

Future<void> _update(MediaItem? item, bool isPlaying) async {
  if (item == null) return;
  try {
    Future<void> send() => NativeBridge.updateWidget(
      title: item.title,
      artist: item.artist ?? '',
      isPlaying: isPlaying,
      coverPath: _coverSongId == item.id ? _coverPath : null,
    );

    await send();
    if (_coverSongId == item.id) return;

    final path = await _saveCover(item);
    if (audioHandler.mediaItem.value?.id != item.id) return;
    _coverSongId = item.id;
    _coverPath = path;
    if (path != null) await send();
  } catch (e, stackTrace) {
    logger.log('Widget update failed', error: e, stackTrace: stackTrace);
  }
}

/// The widget runs outside the app and can only read a file.
Future<String?> _saveCover(MediaItem item) async {
  final uri = item.artUri;
  if (uri == null) return null;
  if (uri.scheme == 'file') {
    return item.extras?['artWorkPath']?.toString() ?? uri.toFilePath();
  }
  if (!uri.hasAuthority) return null;
  final response = await http.get(uri).timeout(const Duration(seconds: 10));
  if (response.statusCode != 200) return null;
  final directory = await getTemporaryDirectory();
  final file = File('${directory.path}/widget_cover.jpg');
  await file.writeAsBytes(response.bodyBytes, flush: true);
  return file.path;
}
