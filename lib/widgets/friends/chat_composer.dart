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

import 'package:file_picker/file_picker.dart';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/main.dart';
import 'package:musify/services/friends/friend_models.dart';
import 'package:musify/services/friends/friends_service.dart';
import 'package:musify/services/native_bridge.dart';
import 'package:musify/utilities/flutter_toast.dart';
import 'package:musify/utilities/platform_utils.dart';

/// Where messages are written, photos are chosen and voices are recorded.
class ChatComposer extends StatefulWidget {
  const ChatComposer({
    super.key,
    required this.friendId,
    required this.onSendSong,
  });

  final String friendId;
  final VoidCallback onSendSong;

  @override
  State<ChatComposer> createState() => _ChatComposerState();
}

class _ChatComposerState extends State<ChatComposer> {
  static const _longestVoice = Duration(minutes: 2);

  final _controller = TextEditingController();
  Timer? _clock;
  Duration _recorded = Duration.zero;
  bool _isBusy = false;
  bool _resumeMusic = false;

  bool get _isRecording => _clock != null;

  @override
  void dispose() {
    if (_isRecording) unawaited(_endRecording(isSent: false));
    _clock?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _sendText() {
    final text = _controller.text;
    if (text.trim().isEmpty) return;
    _controller.clear();
    unawaited(friendsService.sendText(widget.friendId, text));
  }

  Future<void> _sendPhoto() async {
    if (_isBusy) return;
    final l10n = context.l10n!;
    try {
      final picked = await FilePicker.pickFile(type: FileType.image);
      if (picked == null || !mounted) return;
      setState(() => _isBusy = true);
      final original = await picked.readAsBytes();
      final photo = isAndroidPlatform
          ? await NativeBridge.shrinkPhoto(original)
          : (bytes: original, width: 0, height: 0);
      final isSent =
          photo != null &&
          await friendsService.sendFile(
            widget.friendId,
            MessageKind.photo,
            photo.bytes,
            width: photo.width,
            height: photo.height,
          );
      if (!isSent && mounted) showToast(context, l10n.photoNotSent);
    } catch (e, stackTrace) {
      logger.log('Photo not sent', error: e, stackTrace: stackTrace);
      if (mounted) showToast(context, l10n.photoNotSent);
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _startRecording() async {
    if (_isRecording || _isBusy) return;
    final l10n = context.l10n!;
    _isBusy = true;
    try {
      // Otherwise the message would be full of music.
      _resumeMusic = audioHandler.audioPlayer.playing;
      if (_resumeMusic) await audioHandler.pause();
      final isAllowed = await NativeBridge.startRecording();
      if (!mounted) return;
      if (!isAllowed) {
        showToast(context, l10n.microphoneNeeded);
        _continueMusic();
        return;
      }
      unawaited(HapticFeedback.mediumImpact());
      setState(() {
        _recorded = Duration.zero;
        _clock = Timer.periodic(const Duration(seconds: 1), (_) {
          setState(() => _recorded += const Duration(seconds: 1));
          if (_recorded >= _longestVoice) {
            unawaited(_endRecording(isSent: true));
          }
        });
      });
    } on PlatformException catch (e, stackTrace) {
      logger.log('Recording failed', error: e, stackTrace: stackTrace);
      if (mounted) showToast(context, l10n.voiceUnavailable);
      _continueMusic();
    } on MissingPluginException {
      if (mounted) showToast(context, l10n.voiceUnavailable);
      _continueMusic();
    } finally {
      _isBusy = false;
    }
  }

  void _continueMusic() {
    if (_resumeMusic) unawaited(audioHandler.play());
    _resumeMusic = false;
  }

  Future<void> _endRecording({required bool isSent}) async {
    _clock?.cancel();
    _clock = null;
    if (mounted) setState(() {});
    if (!isSent) {
      await NativeBridge.cancelRecording();
      _continueMusic();
      return;
    }
    final voice = await NativeBridge.stopRecording();
    _continueMusic();
    if (voice == null || voice.length < const Duration(milliseconds: 700)) {
      return;
    }
    final file = File(voice.path);
    await friendsService.sendFile(
      widget.friendId,
      MessageKind.voice,
      await file.readAsBytes(),
      seconds: (voice.length.inMilliseconds / 1000).round(),
    );
    await file.delete();
  }

  void _showMore() {
    final l10n = context.l10n!;
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (icon, label, action) in [
              (FluentIcons.image_24_regular, l10n.photo, _sendPhoto),
              (
                FluentIcons.music_note_2_24_regular,
                l10n.sendCurrentSong,
                () async => widget.onSendSong(),
              ),
            ])
              ListTile(
                leading: Icon(icon),
                title: Text(label),
                onTap: () {
                  Navigator.pop(context);
                  unawaited(action());
                },
              ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // The keyboard covers the mini player, so only one of them needs room.
    final hasKeyboard = MediaQuery.viewInsetsOf(context).bottom > 0;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        8,
        4,
        8,
        8 + (hasKeyboard ? 0 : MediaQuery.paddingOf(context).bottom),
      ),
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 220),
        child: _isRecording ? _buildRecorder() : _buildWriter(),
      ),
    );
  }

  Widget _buildRecorder() {
    final l10n = context.l10n!;
    final colors = Theme.of(context).colorScheme;
    final time =
        '${_recorded.inMinutes}:'
        '${(_recorded.inSeconds % 60).toString().padLeft(2, '0')}';

    return Row(
      key: const ValueKey('recorder'),
      children: [
        IconButton(
          tooltip: l10n.cancel,
          icon: const Icon(FluentIcons.delete_24_regular),
          onPressed: () => _endRecording(isSent: false),
        ),
        const SizedBox(width: 8),
        TweenAnimationBuilder<double>(
          key: ValueKey(_recorded),
          duration: const Duration(milliseconds: 900),
          tween: Tween(begin: 1, end: 0.25),
          builder: (_, value, child) => Opacity(opacity: value, child: child),
          child: const CircleAvatar(radius: 6, backgroundColor: Colors.red),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            '${l10n.recording}  $time',
            style: TextStyle(color: colors.onSurface, fontSize: 16),
          ),
        ),
        IconButton.filled(
          tooltip: l10n.send,
          icon: const Icon(FluentIcons.send_24_filled),
          onPressed: () => _endRecording(isSent: true),
        ),
      ],
    );
  }

  Widget _buildWriter() {
    final l10n = context.l10n!;
    final colors = Theme.of(context).colorScheme;

    return Row(
      key: const ValueKey('writer'),
      children: [
        IconButton(
          tooltip: l10n.sendSomething,
          icon: _isBusy
              ? const SizedBox.square(
                  dimension: 22,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Icon(FluentIcons.add_circle_24_filled, color: colors.primary),
          onPressed: _showMore,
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
            onSubmitted: (_) => _sendText(),
            textInputAction: TextInputAction.send,
          ),
        ),
        const SizedBox(width: 6),
        ValueListenableBuilder(
          valueListenable: _controller,
          builder: (context, value, _) {
            final isEmpty = value.text.trim().isEmpty;
            return IconButton.filled(
              tooltip: isEmpty ? l10n.voiceMessage : l10n.send,
              icon: AnimatedSwitcher(
                duration: const Duration(milliseconds: 180),
                transitionBuilder: (child, animation) =>
                    ScaleTransition(scale: animation, child: child),
                child: Icon(
                  key: ValueKey(isEmpty),
                  isEmpty
                      ? FluentIcons.mic_24_filled
                      : FluentIcons.send_24_filled,
                ),
              ),
              onPressed: isEmpty ? _startRecording : _sendText,
            );
          },
        ),
      ],
    );
  }
}
