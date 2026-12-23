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

import 'package:audio_service/audio_service.dart';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/main.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/utilities/mediaitem.dart';

/// The heart next to the song title in the player.
class SongLikeButton extends StatelessWidget {
  const SongLikeButton({super.key, required this.metadata});

  final MediaItem metadata;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final id = metadata.extras?['ytid']?.toString();
    if (id == null || offlineMode.value) return const SizedBox.shrink();

    return ValueListenableBuilder<List>(
      valueListenable: userLikedSongsList,
      builder: (context, _, _) {
        final isLiked = isSongAlreadyLiked(id);
        return IconButton(
          tooltip: isLiked
              ? context.l10n!.removeFromLikedSongs
              : context.l10n!.addToLikedSongs,
          iconSize: 28,
          icon: AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            transitionBuilder: (child, animation) =>
                ScaleTransition(scale: animation, child: child),
            child: Icon(
              isLiked
                  ? FluentIcons.heart_24_filled
                  : FluentIcons.heart_24_regular,
              key: ValueKey(isLiked),
              color: isLiked
                  ? colorScheme.primary
                  : colorScheme.onSurfaceVariant,
            ),
          ),
          onPressed: () async {
            await HapticFeedback.lightImpact();
            try {
              await updateSongLikeStatus(
                id,
                !isLiked,
                songData: mediaItemToMap(metadata),
              );
            } catch (e, stackTrace) {
              logger.log(
                'Error toggling like status',
                error: e,
                stackTrace: stackTrace,
              );
            }
          },
        );
      },
    );
  }
}
