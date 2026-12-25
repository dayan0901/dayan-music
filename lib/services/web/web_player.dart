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

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/main.dart';
import 'package:musify/services/router_service.dart';
import 'package:musify/services/spoken/archive_books.dart';
import 'package:musify/services/web/web_bridge.dart';
import 'package:musify/services/web/web_music.dart';
import 'package:musify/utilities/flutter_toast.dart';
import 'package:musify/utilities/platform_utils.dart';

/// Whether [item] plays as a video of YouTube, which then has to be seen.
bool isWebVideo(MediaItem? item) =>
    isWeb &&
    item != null &&
    item.extras?['isLive'] != true &&
    !isAudiusSong(item.extras?['ytid']) &&
    !isBookChapter(item.extras?['ytid']);

/// The browser waits for a touch on the video before it makes a sound.
final webVideoBlocked = ValueNotifier<bool>(false);

final _refused = <String>{};

/// Called once, after the player was created.
void startWebPlayer() {
  onWebPlayerBlocked = ({required isBlocked}) =>
      webVideoBlocked.value = isBlocked;
  onWebPlayerError = (id, code) => unawaited(_onError(id, code));
}

/// Some uploads may only be watched on YouTube itself. Another upload of the
/// same song often plays; otherwise the next song does.
Future<void> _onError(String id, int code) async {
  final item = audioHandler.mediaItem.value;
  logger.log('Player error $code for $id');
  if (item == null) return;
  if (isWebVideo(item)) {
    _refused
      ..add(id)
      ..add('${item.extras?['ytid']}');
    final other = (await webCatalog).otherVersion(
      item.title,
      item.artist ?? '',
      _refused,
    );
    if (audioHandler.mediaItem.value?.id != item.id) return;
    if (other != null) {
      replaceWebVideo(other);
      return;
    }
  }
  final context = NavigationManager().context;
  if (!context.mounted) return;
  final l10n = context.l10n!;
  showToast(
    context,
    isWebVideo(item)
        ? l10n.songNotPlayable(item.title)
        : l10n.notPlayableNow(item.title),
  );
  if (audioHandler.canSkipToNext) await audioHandler.skipToNext();
}
