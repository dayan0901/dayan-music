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
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/main.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/services/spoken/spoken_word.dart';
import 'package:musify/services/taste_feedback.dart';
import 'package:musify/utilities/flutter_toast.dart';
import 'package:musify/utilities/mediaitem.dart';

/// Like and dislike next to the title in the player. Both say what they do,
/// as they shape what the app suggests.
class SongOpinionButtons extends StatelessWidget {
  const SongOpinionButtons({super.key, required this.metadata});

  final MediaItem metadata;

  Map get _song => mediaItemToMap(metadata);

  Future<void> _like(BuildContext context, {required bool isLiked}) async {
    final l10n = context.l10n!;
    unawaited(HapticFeedback.lightImpact());
    final song = _song;
    try {
      if (isSpoken(song)) {
        await spokenLibrary.setSaved(song, isSaved: !isLiked);
      } else {
        if (!isLiked) setNotForMe(song, isHidden: false);
        await updateSongLikeStatus(song['ytid'], !isLiked, songData: song);
      }
    } catch (e, stackTrace) {
      logger.log('Opinion not kept', error: e, stackTrace: stackTrace);
      return;
    }
    if (!context.mounted) return;
    showToast(
      context,
      isLiked
          ? l10n.likeRemoved
          : isSpoken(song)
          ? l10n.spokenLiked
          : l10n.songLikedNote,
      icon: isLiked
          ? FluentIcons.thumb_like_24_regular
          : FluentIcons.thumb_like_24_filled,
    );
  }

  Future<void> _dislike(BuildContext context, {required bool isOn}) async {
    final l10n = context.l10n!;
    unawaited(HapticFeedback.lightImpact());
    final song = _song;
    if (isSpoken(song)) {
      await spokenLibrary.setHidden(song, isHidden: !isOn);
    } else {
      setNotForMe(song, isHidden: !isOn);
      if (!isOn && isSongAlreadyLiked(song['ytid'])) {
        await updateSongLikeStatus(song['ytid'], false, songData: song);
      }
    }
    if (!context.mounted) return;
    if (isOn) {
      showToast(context, l10n.dislikeRemoved);
      return;
    }
    showToastWithButton(
      context,
      isSpoken(song) ? l10n.spokenDisliked : l10n.songDislikedNote,
      l10n.skipToNext,
      () => unawaited(audioHandler.skipToNext()),
      icon: FluentIcons.thumb_dislike_24_filled,
      duration: const Duration(seconds: 4),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n!;
    final id = metadata.extras?['ytid']?.toString();
    if (id == null || offlineMode.value) return const SizedBox.shrink();

    return ListenableBuilder(
      listenable: Listenable.merge([
        userLikedSongsList,
        tasteFeedback,
        spokenLibrary,
      ]),
      builder: (context, _) {
        final song = _song;
        final (isLiked, isDisliked) = isSpoken(song)
            ? (spokenLibrary.isSaved(song), spokenLibrary.isHidden(song))
            : (
                isSongAlreadyLiked(id),
                tasteFeedback.value.songIds.contains(id),
              );
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _OpinionButton(
              tooltip: l10n.like,
              isOn: isLiked,
              icon: FluentIcons.thumb_like_24_regular,
              activeIcon: FluentIcons.thumb_like_24_filled,
              onPressed: () => _like(context, isLiked: isLiked),
            ),
            _OpinionButton(
              tooltip: l10n.dislike,
              isOn: isDisliked,
              icon: FluentIcons.thumb_dislike_24_regular,
              activeIcon: FluentIcons.thumb_dislike_24_filled,
              onPressed: () => _dislike(context, isOn: isDisliked),
            ),
          ],
        );
      },
    );
  }
}

class _OpinionButton extends StatelessWidget {
  const _OpinionButton({
    required this.tooltip,
    required this.isOn,
    required this.icon,
    required this.activeIcon,
    required this.onPressed,
  });

  final String tooltip;
  final bool isOn;
  final IconData icon;
  final IconData activeIcon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return IconButton(
      tooltip: tooltip,
      isSelected: isOn,
      iconSize: 26,
      constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
      padding: const EdgeInsets.all(8),
      icon: AnimatedSwitcher(
        duration: const Duration(milliseconds: 260),
        switchInCurve: Curves.easeOutBack,
        transitionBuilder: (child, animation) => ScaleTransition(
          scale: animation,
          child: RotationTransition(
            turns: animation.drive(Tween(begin: -0.06, end: 0)),
            child: child,
          ),
        ),
        child: Icon(
          isOn ? activeIcon : icon,
          key: ValueKey(isOn),
          color: isOn ? colors.primary : colors.onSurfaceVariant,
        ),
      ),
      onPressed: onPressed,
    );
  }
}
