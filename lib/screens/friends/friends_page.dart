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
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/screens/friends/chat_page.dart';
import 'package:musify/services/friends/friend_crypto.dart';
import 'package:musify/services/friends/friend_models.dart';
import 'package:musify/services/friends/friends_service.dart';
import 'package:musify/services/friends/invite_links.dart';
import 'package:musify/services/friends/message_alerts.dart';
import 'package:musify/services/friends/relay_client.dart';
import 'package:musify/services/router_service.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/utilities/flutter_toast.dart';
import 'package:musify/widgets/mini_player_bottom_space.dart';
import 'package:share_plus/share_plus.dart';

Future<void> openFriends(BuildContext context) =>
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const FriendsPage()));

class FriendAvatar extends StatelessWidget {
  const FriendAvatar({
    super.key,
    required this.name,
    this.picture,
    this.radius = 22,
  });

  final String name;
  final Uint8List? picture;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return CircleAvatar(
      radius: radius,
      backgroundColor: colors.primaryContainer,
      foregroundImage: picture == null ? null : MemoryImage(picture!),
      onForegroundImageError: picture == null ? null : (_, _) {},
      child: Text(
        name.isEmpty ? '?' : name.characters.first.toUpperCase(),
        style: TextStyle(
          color: colors.onPrimaryContainer,
          fontWeight: FontWeight.w700,
          fontSize: radius * 0.85,
        ),
      ),
    );
  }
}

/// Opens the phone's share sheet with a link that adds the user as a friend.
Future<void> shareInvite(BuildContext context) async {
  final code = friendsService.inviteCode;
  if (code == null) return;
  await SharePlus.instance.share(
    ShareParams(text: context.l10n!.inviteText(inviteLink(code))),
  );
}

/// Asks before a link that was opened adds a friend.
Future<void> answerInvite(BuildContext context, String code) async {
  final l10n = context.l10n!;
  if (code == friendsService.inviteCode) {
    showToast(context, l10n.ownInvite);
    return;
  }
  final isAccepted = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      icon: const Icon(FluentIcons.people_add_24_filled),
      title: Text(l10n.inviteQuestion),
      content: Text(l10n.inviteQuestionDescription),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: Text(l10n.addFriend),
        ),
      ],
    ),
  );
  if (!(isAccepted ?? false) || !context.mounted) return;
  if (friendsService.myName.isEmpty) {
    final name = await _askText(
      context,
      title: l10n.yourName,
      hint: l10n.yourNameHint,
      maxLength: 30,
    );
    if (name == null) return;
    await friendsService.setName(name);
  }
  await friendsService.join(code);
  if (!context.mounted) return;
  final home = await _showHome(context);
  if (home != null && home.mounted) await openFriends(home);
}

/// Goes to the home tab, where the small player and the invitation to listen
/// together can be seen.
Future<BuildContext?> _showHome(BuildContext context) async {
  Navigator.of(context, rootNavigator: true).popUntil((page) => page.isFirst);
  NavigationManager.router.go(NavigationManager.homePath);
  await WidgetsBinding.instance.endOfFrame;
  return NavigationManager.homeTabNavigatorKey.currentContext;
}

/// Opens the chat of a notification.
Future<void> openChat(BuildContext context, String friendId) async {
  if (friendsService.friend(friendId) == null ||
      friendsService.openChatId == friendId) {
    return;
  }
  final home = await _showHome(context);
  if (home == null || !home.mounted) return;
  await Navigator.of(
    home,
  ).push(MaterialPageRoute<void>(builder: (_) => ChatPage(friendId: friendId)));
}

/// The user's friends, and the way to add one.
class FriendsPage extends StatelessWidget {
  const FriendsPage({super.key});

  Future<bool> _ensureName(BuildContext context) async {
    if (friendsService.myName.isEmpty) await _editName(context);
    return friendsService.myName.isNotEmpty;
  }

  Future<void> _editName(BuildContext context) async {
    final name = await _askText(
      context,
      title: context.l10n!.yourName,
      hint: context.l10n!.yourNameHint,
      initial: friendsService.myName,
      maxLength: 30,
    );
    if (name != null) await friendsService.setName(name);
  }

  Future<void> _invite(BuildContext context) async {
    if (!await _ensureName(context)) return;
    await friendsService.createInvite();
    if (context.mounted) await shareInvite(context);
  }

  Future<void> _enterCode(BuildContext context) async {
    if (!await _ensureName(context) || !context.mounted) return;
    final l10n = context.l10n!;
    final input = await _askText(
      context,
      title: l10n.enterFriendCode,
      hint: 'DAYAN-…',
    );
    if (input == null || !context.mounted) return;
    final code = readInviteCode(input);
    if (code == null || code == friendsService.inviteCode) {
      showToast(context, l10n.codeInvalid);
      return;
    }
    await friendsService.join(code);
  }

  ValueChanged<bool> _setAlerts(BuildContext context) => (isOn) async {
    final isAllowed = await setMessageAlerts(isOn: isOn);
    if (!isAllowed && context.mounted) {
      showToast(context, context.l10n!.messageAlertsBlocked);
    }
  };

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n!;
    final colors = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.friends),
        actions: [
          IconButton(
            tooltip: l10n.yourName,
            icon: const Icon(FluentIcons.person_edit_24_regular),
            onPressed: () => _editName(context),
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: friendsService,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          children: [
            for (final friend in friendsService.friends) _FriendTile(friend),
            const SizedBox(height: 12),
            if (friendsService.inviteCode case final code?)
              _InviteCard(code)
            else if (friendsService.isJoining)
              _Card(
                child: Row(
                  children: [
                    const SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Text(
                        friendsService.problem is RelayBusyException
                            ? l10n.relaysBusy
                            : friendsService.problem != null
                            ? l10n.noConnection
                            : l10n.joiningFriend,
                      ),
                    ),
                    TextButton(
                      onPressed: friendsService.cancelInvite,
                      child: Text(l10n.cancel),
                    ),
                  ],
                ),
              )
            else
              _Card(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.addFriend,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      l10n.addFriendDescription,
                      style: TextStyle(color: colors.onSurfaceVariant),
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        icon: const Icon(FluentIcons.link_24_filled),
                        onPressed: () => _invite(context),
                        label: Text(l10n.inviteWithLink),
                      ),
                    ),
                    Center(
                      child: TextButton(
                        onPressed: () => _enterCode(context),
                        child: Text(l10n.haveACode),
                      ),
                    ),
                  ],
                ),
              ),
            if (canAlertMessages && friendsService.friends.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: _Card(
                  child: ValueListenableBuilder(
                    valueListenable: messageAlerts,
                    builder: (context, isOn, _) => MergeSemantics(
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  l10n.messageAlerts,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  l10n.messageAlertsDescription,
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          Switch(value: isOn, onChanged: _setAlerts(context)),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                l10n.friendsPrivacy,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
              ),
            ),
            const MiniPlayerBottomSpace(),
          ],
        ),
      ),
    );
  }
}

Future<String?> _askText(
  BuildContext context, {
  required String title,
  required String hint,
  String initial = '',
  int? maxLength,
}) async {
  final controller = TextEditingController(text: initial);
  final result = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: controller,
        autofocus: true,
        maxLength: maxLength,
        decoration: InputDecoration(hintText: hint),
        onSubmitted: (value) => Navigator.pop(context, value),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(context.l10n!.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, controller.text),
          child: Text(MaterialLocalizations.of(context).okButtonLabel),
        ),
      ],
    ),
  );
  final trimmed = result?.trim() ?? '';
  return trimmed.isEmpty ? null : trimmed;
}

class _Card extends StatelessWidget {
  const _Card({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainer,
      borderRadius: BorderRadius.circular(20),
    ),
    child: child,
  );
}

class _InviteCard extends StatelessWidget {
  const _InviteCard(this.code);

  final String code;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n!;
    final colors = Theme.of(context).colorScheme;

    return _Card(
      child: Column(
        children: [
          Text(l10n.yourCode, style: TextStyle(color: colors.onSurfaceVariant)),
          const SizedBox(height: 8),
          SelectableText(
            code,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: colors.primary,
              fontSize: 19,
              letterSpacing: 1,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            l10n.codeHint,
            textAlign: TextAlign.center,
            style: TextStyle(color: colors.onSurfaceVariant, fontSize: 13),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  icon: const Icon(FluentIcons.share_24_regular),
                  label: Text(l10n.sendLink),
                  onPressed: () => shareInvite(context),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filledTonal(
                tooltip: l10n.copyCode,
                icon: const Icon(FluentIcons.copy_24_regular),
                onPressed: () {
                  unawaited(Clipboard.setData(ClipboardData(text: code)));
                  showToast(context, l10n.codeCopied);
                },
              ),
              IconButton(
                tooltip: l10n.cancel,
                icon: const Icon(FluentIcons.dismiss_24_regular),
                onPressed: friendsService.cancelInvite,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _FriendTile extends StatelessWidget {
  const _FriendTile(this.friend);

  final Friend friend;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final last = friend.messages.lastOrNull;
    final preview = switch (last?.kind) {
      null => context.l10n!.sayHello,
      MessageKind.text => last!.text,
      MessageKind.song => '🎵 ${last!.songs.firstOrNull?['title'] ?? ''}',
      MessageKind.playlist => '🎶 ${last!.text}',
      MessageKind.photo => '📷 ${context.l10n!.photo}',
      MessageKind.voice => '🎤 ${context.l10n!.voiceMessage}',
    };

    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      leading: FriendAvatar(
        name: friend.name,
        picture: friend.picture,
        radius: 25,
      ),
      title: Text(
        friend.name,
        style: TextStyle(color: colors.onSurface, fontWeight: FontWeight.w700),
      ),
      subtitle: Text(
        preview,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: friend.unread > 0 ? colors.onSurface : colors.onSurfaceVariant,
        ),
      ),
      trailing: friend.unread > 0
          ? Badge(
              backgroundColor: colors.primary,
              textColor: colors.onPrimary,
              label: Text('${friend.unread}'),
            )
          : null,
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => ChatPage(friendId: friend.id)),
      ),
    );
  }
}
