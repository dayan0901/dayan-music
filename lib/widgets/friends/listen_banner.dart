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
import 'package:musify/services/friends/friends_app.dart';
import 'package:musify/services/friends/friends_service.dart';
import 'package:musify/services/friends/listen_together.dart';
import 'package:musify/utilities/flutter_toast.dart';
import 'package:musify/widgets/skins/playing_builder.dart';

/// Ends listening together on this phone. The music goes on for both.
void leaveListening(BuildContext context) {
  final session = listenTogether.session;
  if (session == null) return;
  final wasActive = listenTogether.isActive;
  unawaited(listenTogether.leave());
  if (!wasActive) return;
  final name = friendsService.friend(session.friendId)?.name ?? '';
  showToast(context, context.l10n!.youLeft(name));
}

/// Shows an invitation to listen together, or with whom the user listens.
class ListenBanner extends StatelessWidget {
  const ListenBanner({super.key});

  static const height = 56.0;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: listenTogether,
      builder: (context, _) {
        final session = listenTogether.session;
        final friend = session == null
            ? null
            : friendsService.friend(session.friendId);
        if (session == null || friend == null) return const SizedBox.shrink();

        final l10n = context.l10n!;
        final colors = Theme.of(context).colorScheme;
        final text = switch (session.phase) {
          ListenPhase.inviting => l10n.waitingForFriend(friend.name),
          ListenPhase.invited => l10n.friendInvites(friend.name),
          ListenPhase.active => l10n.listeningWith(friend.name),
        };

        return Container(
          height: height - 8,
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsetsDirectional.only(start: 16, end: 8),
          decoration: BoxDecoration(
            color: colors.tertiaryContainer,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            children: [
              if (session.phase == ListenPhase.active)
                PlayingBuilder(
                  builder: (_, isPlaying) => MusicBars(
                    color: colors.onTertiaryContainer,
                    isActive: isPlaying,
                  ),
                )
              else
                Icon(
                  FluentIcons.people_24_filled,
                  size: 20,
                  color: colors.onTertiaryContainer,
                ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.onTertiaryContainer,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              if (session.phase == ListenPhase.invited) ...[
                FilledButton(
                  style: FilledButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: listenTogether.accept,
                  child: Text(l10n.joinFriend),
                ),
                IconButton(
                  tooltip: l10n.cancel,
                  icon: const Icon(FluentIcons.dismiss_24_regular, size: 20),
                  color: colors.onTertiaryContainer,
                  onPressed: () => leaveListening(context),
                ),
              ] else
                FilledButton(
                  style: FilledButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    backgroundColor: colors.onTertiaryContainer,
                    foregroundColor: colors.tertiaryContainer,
                  ),
                  onPressed: () => leaveListening(context),
                  child: Text(
                    session.phase == ListenPhase.active
                        ? l10n.leave
                        : l10n.cancel,
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
