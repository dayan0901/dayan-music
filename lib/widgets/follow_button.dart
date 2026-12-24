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

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/services/playlists_manager.dart';
import 'package:musify/utilities/flutter_toast.dart';

/// Follows an artist, which is the same as keeping them in the library.
class FollowButton extends StatelessWidget {
  const FollowButton({
    super.key,
    required this.artistId,
    required this.artistData,
  });

  final String artistId;
  final Map Function() artistData;

  void _toggle(BuildContext context, {required bool isFollowed}) {
    unawaited(
      updatePlaylistLikeStatus(
        artistId,
        !isFollowed,
        playlistData: artistData(),
      ),
    );
    if (!isFollowed) showToast(context, context.l10n!.followHint);
  }

  @override
  Widget build(BuildContext context) {
    if (artistId.isEmpty) return const SizedBox.shrink();
    final l10n = context.l10n!;
    return ValueListenableBuilder(
      valueListenable: userLikedPlaylists,
      builder: (context, _, _) {
        final isFollowed = isPlaylistAlreadyLiked(artistId);
        final icon = Icon(
          isFollowed
              ? FluentIcons.checkmark_24_filled
              : FluentIcons.person_add_24_filled,
          size: 20,
        );
        final label = Text(isFollowed ? l10n.following : l10n.follow);
        void onPressed() => _toggle(context, isFollowed: isFollowed);
        return isFollowed
            ? FilledButton.tonalIcon(
                onPressed: onPressed,
                icon: icon,
                label: label,
              )
            : FilledButton.icon(onPressed: onPressed, icon: icon, label: label);
      },
    );
  }
}
