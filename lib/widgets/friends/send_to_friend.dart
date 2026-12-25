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
import 'package:musify/screens/friends/friends_page.dart';
import 'package:musify/services/friends/friend_models.dart';
import 'package:musify/services/friends/friends_service.dart';
import 'package:musify/utilities/flutter_toast.dart';

/// Lets the user pick a friend and sends them a song.
Future<void> sendSongToFriend(BuildContext context, Map song) =>
    _pickFriend(context, (friend) => friendsService.sendSong(friend.id, song));

/// Lets the user pick a friend and sends them a playlist.
Future<void> sendPlaylistToFriend(
  BuildContext context,
  String title,
  List<Map> songs,
) => _pickFriend(
  context,
  (friend) => friendsService.sendPlaylist(friend.id, title, songs),
);

Future<void> _pickFriend(
  BuildContext context,
  Future<void> Function(Friend friend) send,
) async {
  if (friendsService.friends.isEmpty) {
    await openFriends(context);
    return;
  }

  final friend = await showModalBottomSheet<Friend>(
    context: context,
    showDragHandle: true,
    useRootNavigator: true,
    builder: (context) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            context.l10n!.sendToFriend,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          for (final friend in friendsService.friends)
            ListTile(
              leading: FriendAvatar(name: friend.name, picture: friend.picture),
              title: Text(friend.name),
              trailing: const Icon(FluentIcons.send_24_regular),
              onTap: () => Navigator.pop(context, friend),
            ),
          const SizedBox(height: 12),
        ],
      ),
    ),
  );
  if (friend == null || !context.mounted) return;
  unawaited(send(friend));
  showToast(context, context.l10n!.sentTo(friend.name));
}
