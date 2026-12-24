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
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/main.dart';
import 'package:musify/services/friends/friend_models.dart';
import 'package:musify/services/friends/friends_service.dart';
import 'package:musify/utilities/flutter_toast.dart';
import 'package:musify/widgets/tv/remote_tap.dart';

String _sizeLabel(int bytes) => bytes < 1024 * 1024
    ? '${(bytes / 1024).ceil()} KB'
    : '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';

String _timeLabel(Duration time) =>
    '${time.inMinutes}:${(time.inSeconds % 60).toString().padLeft(2, '0')}';

/// Loads what a friend sent only when the user asks for it, which saves data
/// and never shows a picture unasked.
mixin _Downloads<T extends StatefulWidget> on State<T> {
  bool isLoading = false;

  /// The friend's phone was asked to send the file again.
  bool isAsked = false;

  Future<bool> load(String friendId, ChatMessage message) async {
    if (isLoading) return false;
    setState(() => isLoading = true);
    final result = await friendsService.download(friendId, message.id);
    if (!mounted) return false;
    setState(() {
      isLoading = false;
      isAsked = result == FileResult.asked;
    });
    if (result == FileResult.failed) {
      showToast(context, context.l10n!.noConnection);
    }
    return result == FileResult.done;
  }
}

class PhotoCard extends StatefulWidget {
  const PhotoCard({
    super.key,
    required this.friendId,
    required this.message,
    required this.foreground,
  });

  final String friendId;
  final ChatMessage message;
  final Color foreground;

  @override
  State<PhotoCard> createState() => _PhotoCardState();
}

class _PhotoCardState extends State<PhotoCard> with _Downloads {
  void _open(ImageProvider photo) =>
      Navigator.of(context, rootNavigator: true).push(
        PageRouteBuilder<void>(
          opaque: false,
          barrierColor: Colors.black,
          transitionsBuilder: (_, animation, _, child) =>
              FadeTransition(opacity: animation, child: child),
          pageBuilder: (context, _, _) => _PhotoPage(widget.message.id, photo),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n!;
    final sent = widget.message.file!;
    final files = friendsService.files;
    final photo = files.photo(widget.message.id);
    final ratio = sent.width > 0 && sent.height > 0
        ? (sent.width / sent.height).clamp(0.6, 1.8)
        : 1.0;

    return SizedBox(
      width: 230,
      child: AspectRatio(
        aspectRatio: ratio,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 350),
            child: files.has(widget.message.id, isPhoto: true)
                ? RemoteTap(
                    key: const ValueKey('photo'),
                    onTap: () => _open(photo),
                    child: Hero(
                      tag: 'photo-${widget.message.id}',
                      child: Image(
                        image: ResizeImage(
                          photo,
                          width: 700,
                          policy: ResizeImagePolicy.fit,
                        ),
                        width: double.infinity,
                        height: double.infinity,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => Icon(
                          FluentIcons.image_off_24_regular,
                          color: widget.foreground,
                        ),
                      ),
                    ),
                  )
                : InkWell(
                    key: const ValueKey('ask'),
                    onTap: () => load(widget.friendId, widget.message),
                    child: ColoredBox(
                      color: widget.foreground.withValues(alpha: 0.12),
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (isLoading)
                              SizedBox.square(
                                dimension: 30,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.5,
                                  color: widget.foreground,
                                ),
                              )
                            else
                              Icon(
                                FluentIcons.arrow_download_24_filled,
                                size: 34,
                                color: widget.foreground,
                              ),
                            const SizedBox(height: 8),
                            Text(
                              isAsked
                                  ? l10n.askedFriendAgain
                                  : '${l10n.photo}, ${_sizeLabel(sent.size)}',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: widget.foreground),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

class _PhotoPage extends StatelessWidget {
  const _PhotoPage(this.id, this.photo);

  final String id;
  final ImageProvider photo;

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: () => Navigator.pop(context),
    child: InteractiveViewer(
      maxScale: 5,
      child: Center(
        child: Hero(
          tag: 'photo-$id',
          child: Image(image: photo),
        ),
      ),
    ),
  );
}

/// One voice message plays at a time, and music waits meanwhile.
class _VoicePlayer extends ChangeNotifier {
  final _player = AudioPlayer(handleInterruptions: false);
  String? _id;
  bool _resumeMusic = false;

  bool isPlaying(String id) => _id == id;
  Stream<Duration> get position => _player.positionStream;

  Future<void> toggle(String id) async {
    if (_id == id) return _finish();
    if (_id == null) {
      _resumeMusic = audioHandler.audioPlayer.playing;
      if (_resumeMusic) await audioHandler.pause();
    } else {
      await _player.stop();
    }
    _id = id;
    notifyListeners();
    try {
      await _player.setUrl(await friendsService.files.voiceAddress(id));
      await _player.play();
      await _player.playerStateStream.firstWhere(
        (state) =>
            _id != id || state.processingState == ProcessingState.completed,
      );
    } catch (e, stackTrace) {
      logger.log('Voice message failed', error: e, stackTrace: stackTrace);
    }
    if (_id == id) await _finish();
  }

  Future<void> _finish() async {
    _id = null;
    notifyListeners();
    await _player.stop();
    if (_resumeMusic) unawaited(audioHandler.play());
    _resumeMusic = false;
  }
}

final _voicePlayer = _VoicePlayer();

class VoiceCard extends StatefulWidget {
  const VoiceCard({
    super.key,
    required this.friendId,
    required this.message,
    required this.foreground,
  });

  final String friendId;
  final ChatMessage message;
  final Color foreground;

  @override
  State<VoiceCard> createState() => _VoiceCardState();
}

class _VoiceCardState extends State<VoiceCard> with _Downloads {
  bool get _isHere =>
      friendsService.files.has(widget.message.id, isPhoto: false);

  Future<void> _tap() async {
    if (!_isHere && !await load(widget.friendId, widget.message)) {
      return;
    }
    await _voicePlayer.toggle(widget.message.id);
  }

  @override
  Widget build(BuildContext context) {
    final sent = widget.message.file!;
    final length = Duration(seconds: sent.seconds.clamp(1, 600));

    return ListenableBuilder(
      listenable: _voicePlayer,
      builder: (context, _) {
        final isPlaying = _voicePlayer.isPlaying(widget.message.id);
        final icon = isPlaying
            ? FluentIcons.pause_circle_24_filled
            : _isHere
            ? FluentIcons.play_circle_24_filled
            : FluentIcons.arrow_circle_down_24_filled;

        return SizedBox(
          width: 210,
          child: Row(
            children: [
              IconButton(
                tooltip: isPlaying ? context.l10n!.pause : context.l10n!.play,
                padding: EdgeInsets.zero,
                iconSize: 38,
                color: widget.foreground,
                onPressed: _tap,
                icon: isLoading
                    ? SizedBox.square(
                        dimension: 30,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.5,
                          color: widget.foreground,
                        ),
                      )
                    : Icon(icon),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: StreamBuilder<Duration>(
                  stream: isPlaying ? _voicePlayer.position : null,
                  builder: (context, snapshot) {
                    final position = isPlaying
                        ? snapshot.data ?? Duration.zero
                        : Duration.zero;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CustomPaint(
                          size: const Size(double.infinity, 26),
                          painter: _VoicePainter(
                            widget.message.id,
                            (position.inMilliseconds / length.inMilliseconds)
                                .clamp(0, 1),
                            widget.foreground,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          isAsked
                              ? context.l10n!.askedFriendAgain
                              : _timeLabel(isPlaying ? position : length),
                          style: TextStyle(
                            color: widget.foreground,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Bars that fill while a message plays. Their shape is only decoration.
class _VoicePainter extends CustomPainter {
  const _VoicePainter(this.id, this.progress, this.color);

  final String id;
  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const bars = 26;
    final step = size.width / bars;
    for (var i = 0; i < bars; i++) {
      final seed = id.codeUnitAt(i % id.length) * (i + 3) % 17 / 17;
      final height = size.height * (0.2 + 0.8 * seed);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset(step * (i + 0.5), size.height / 2),
            width: step * 0.5,
            height: height,
          ),
          const Radius.circular(3),
        ),
        Paint()
          ..color = i / bars < progress ? color : color.withValues(alpha: 0.4),
      );
    }
  }

  @override
  bool shouldRepaint(_VoicePainter old) =>
      old.progress != progress || old.color != color || old.id != id;
}
