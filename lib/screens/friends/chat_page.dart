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
import 'package:musify/main.dart';
import 'package:musify/screens/friends/friends_page.dart';
import 'package:musify/screens/playlist_page.dart';
import 'package:musify/services/friends/friend_models.dart';
import 'package:musify/services/friends/friends_app.dart';
import 'package:musify/services/friends/friends_service.dart';
import 'package:musify/services/playlists_manager.dart';
import 'package:musify/utilities/flutter_toast.dart';
import 'package:musify/utilities/mediaitem.dart';
import 'package:musify/widgets/confirmation_dialog.dart';
import 'package:musify/widgets/playlist_artwork.dart';

/// A chat with one friend.
class ChatPage extends StatefulWidget {
  const ChatPage({super.key, required this.friendId});

  final String friendId;

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  final _controller = TextEditingController();

  @override
  void initState() {
    super.initState();
    friendsService.openChatId = widget.friendId;
    // Later, as listeners may not be told while the tree is being built.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => friendsService.markRead(widget.friendId),
    );
  }

  @override
  void dispose() {
    if (friendsService.openChatId == widget.friendId) {
      friendsService.openChatId = null;
    }
    _controller.dispose();
    super.dispose();
  }

  void _send() {
    final text = _controller.text;
    if (text.trim().isEmpty) return;
    _controller.clear();
    unawaited(friendsService.sendText(widget.friendId, text));
  }

  void _sendCurrentSong() {
    final item = audioHandler.mediaItem.value;
    if (item == null || item.extras?['isLive'] == true) {
      showToast(context, context.l10n!.assistantNothingPlaying);
      return;
    }
    unawaited(friendsService.sendSong(widget.friendId, mediaItemToMap(item)));
  }

  void _listenTogether() {
    if (audioHandler.mediaItem.value == null) {
      showToast(context, context.l10n!.assistantNothingPlaying);
      return;
    }
    unawaited(listenTogether.invite(widget.friendId));
  }

  Future<void> _remove(Friend friend) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => ConfirmationDialog(
        confirmationMessage: context.l10n!.removeFriendQuestion(friend.name),
        submitMessage: context.l10n!.remove,
        onCancel: () => Navigator.pop(context, false),
        onSubmit: () => Navigator.pop(context, true),
      ),
    );
    if (!(confirmed ?? false) || !mounted) return;
    if (listenTogether.session?.friendId == friend.id) {
      await listenTogether.leave();
    }
    Navigator.pop(context);
    await friendsService.removeFriend(friend.id);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n!;
    final colors = Theme.of(context).colorScheme;

    return ListenableBuilder(
      listenable: Listenable.merge([friendsService, listenTogether]),
      builder: (context, _) {
        final friend = friendsService.friend(widget.friendId);
        if (friend == null) return const Scaffold();
        final messages = friend.messages;
        final isListening = listenTogether.session?.friendId == friend.id;

        return Scaffold(
          appBar: AppBar(
            centerTitle: false,
            titleSpacing: 0,
            title: Row(
              children: [
                FriendAvatar(name: friend.name, radius: 18),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        friend.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'Outfit',
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: colors.onSurface,
                        ),
                      ),
                      if (!friendsService.isConnected)
                        Text(
                          l10n.connecting,
                          style: TextStyle(
                            fontFamily: 'Outfit',
                            fontSize: 12,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            actions: [
              IconButton(
                tooltip: l10n.listenTogether,
                isSelected: isListening,
                icon: const Icon(FluentIcons.headphones_24_regular),
                selectedIcon: Icon(
                  FluentIcons.headphones_24_filled,
                  color: colors.primary,
                ),
                onPressed: isListening ? listenTogether.leave : _listenTogether,
              ),
              PopupMenuButton<void>(
                itemBuilder: (_) => [
                  PopupMenuItem(
                    onTap: () => _remove(friend),
                    child: Text(l10n.removeFriend),
                  ),
                ],
              ),
            ],
          ),
          body: Column(
            children: [
              Expanded(
                child: messages.isEmpty
                    ? Center(
                        child: Text(
                          l10n.sayHello,
                          style: TextStyle(color: colors.onSurfaceVariant),
                        ),
                      )
                    : ListView.builder(
                        reverse: true,
                        padding: const EdgeInsets.all(12),
                        itemCount: messages.length,
                        itemBuilder: (context, index) => _Bubble(
                          friendId: friend.id,
                          message: messages[messages.length - 1 - index],
                        ),
                      ),
              ),
              _buildComposer(colors),
            ],
          ),
        );
      },
    );
  }

  Widget _buildComposer(ColorScheme colors) {
    final l10n = context.l10n!;
    // The keyboard covers the mini player, so only one of them needs room.
    final hasKeyboard = MediaQuery.viewInsetsOf(context).bottom > 0;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        8,
        4,
        8,
        8 + (hasKeyboard ? 0 : MediaQuery.paddingOf(context).bottom),
      ),
      child: Row(
        children: [
          IconButton(
            tooltip: l10n.sendCurrentSong,
            icon: Icon(
              FluentIcons.music_note_2_24_filled,
              color: colors.primary,
            ),
            onPressed: _sendCurrentSong,
          ),
          Expanded(
            child: TextField(
              controller: _controller,
              minLines: 1,
              maxLines: 4,
              maxLength: FriendsService.maxTextLength,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                hintText: l10n.messageHint,
                counterText: '',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(24),
                  borderSide: BorderSide.none,
                ),
              ),
              onSubmitted: (_) => _send(),
              textInputAction: TextInputAction.send,
            ),
          ),
          const SizedBox(width: 6),
          IconButton.filled(
            tooltip: l10n.send,
            icon: const Icon(FluentIcons.send_24_filled),
            onPressed: _send,
          ),
        ],
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.friendId, required this.message});

  final String friendId;
  final ChatMessage message;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final isMine = message.isMine;
    final foreground = isMine ? colors.onPrimary : colors.onSurface;
    final time = TimeOfDay.fromDateTime(message.sentAt).format(context);
    final isUnsent = isMine && message.lastTry == null;

    final content = switch (message.kind) {
      MessageKind.text => Text(
        message.text,
        style: TextStyle(color: foreground, fontSize: 16),
      ),
      MessageKind.song => _SongCard(message.songs.firstOrNull, foreground),
      MessageKind.playlist => _PlaylistCard(message, foreground),
    };

    return Align(
      alignment: isMine ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.78,
        ),
        child: GestureDetector(
          onTap: isUnsent
              ? () => friendsService.retry(friendId, message.id)
              : null,
          child: Container(
            margin: const EdgeInsets.symmetric(vertical: 3),
            padding: const EdgeInsets.fromLTRB(14, 9, 12, 7),
            decoration: BoxDecoration(
              color: isMine ? colors.primary : colors.surfaceContainerHighest,
              borderRadius: BorderRadius.only(
                topLeft: const Radius.circular(18),
                topRight: const Radius.circular(18),
                bottomLeft: Radius.circular(isMine ? 18 : 5),
                bottomRight: Radius.circular(isMine ? 5 : 18),
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                content,
                const SizedBox(height: 2),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      isUnsent ? context.l10n!.notSentYet : time,
                      style: TextStyle(
                        color: foreground.withValues(alpha: 0.75),
                        fontSize: 11,
                      ),
                    ),
                    if (isMine) ...[
                      const SizedBox(width: 4),
                      Icon(
                        isUnsent
                            ? FluentIcons.arrow_clockwise_16_regular
                            : message.isDelivered
                            ? FluentIcons.checkmark_circle_16_filled
                            : FluentIcons.checkmark_16_regular,
                        size: 13,
                        color: foreground.withValues(alpha: 0.75),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SongCard extends StatelessWidget {
  const _SongCard(this.song, this.foreground);

  final Map? song;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    final song = this.song;
    if (song == null) return const SizedBox.shrink();

    return InkWell(
      onTap: () => audioHandler.playNow(song),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: PlaylistArtwork(
              playlistArtwork: song['image']?.toString(),
              cubeIcon: FluentIcons.music_note_1_24_regular,
              size: 50,
              iconSize: 22,
            ),
          ),
          const SizedBox(width: 12),
          Flexible(child: _Titles(song['title'], song['artist'], foreground)),
          const SizedBox(width: 8),
          Icon(FluentIcons.play_circle_24_filled, size: 32, color: foreground),
        ],
      ),
    );
  }
}

class _PlaylistCard extends StatelessWidget {
  const _PlaylistCard(this.message, this.foreground);

  final ChatMessage message;
  final Color foreground;

  void _open(BuildContext context) {
    unawaited(
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => PlaylistPage(
            playlistData: {
              'ytid': 'smart-friend-${message.id}',
              'title': message.text,
              'image': message.songs.firstOrNull?['image'],
              'source': 'smart',
              'list': message.songs,
            },
          ),
        ),
      ),
    );
  }

  void _save(BuildContext context) {
    final (_, id) = createCustomPlaylist(
      message.text,
      message.songs.firstOrNull?['image']?.toString(),
      context,
    );
    addSongsInCustomPlaylist(context, id, message.songs);
    showToast(context, context.l10n!.savedAsPlaylist);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n!;
    final style = TextButton.styleFrom(
      foregroundColor: foreground,
      visualDensity: VisualDensity.compact,
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: PlaylistArtwork(
                playlistArtwork: message.songs.firstOrNull?['image']
                    ?.toString(),
                size: 50,
                iconSize: 22,
              ),
            ),
            const SizedBox(width: 12),
            Flexible(
              child: _Titles(
                message.text,
                '${message.songs.length} ${l10n.songs}',
                foreground,
              ),
            ),
          ],
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextButton(
              style: style,
              onPressed: () => _open(context),
              child: Text(l10n.openPlaylist),
            ),
            if (!message.isMine)
              TextButton(
                style: style,
                onPressed: () => _save(context),
                child: Text(l10n.save),
              ),
          ],
        ),
      ],
    );
  }
}

class _Titles extends StatelessWidget {
  const _Titles(this.title, this.subtitle, this.color);

  final dynamic title;
  final dynamic subtitle;
  final Color color;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        title?.toString() ?? '',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: color, fontWeight: FontWeight.w700),
      ),
      Text(
        subtitle?.toString() ?? '',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: color.withValues(alpha: 0.8), fontSize: 13),
      ),
    ],
  );
}
