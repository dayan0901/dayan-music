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

import 'dart:math';

import 'package:audio_service/audio_service.dart';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/main.dart';
import 'package:musify/services/web/web_bridge.dart';
import 'package:musify/services/web/web_player.dart';

/// YouTube asks for its player to be at least this large.
const smallestVideo = 200.0;

/// Leaves room for the video of the song. The video itself lies on top of the
/// app, as moving it inside of the page would start it anew.
class VideoSlot extends StatefulWidget {
  const VideoSlot({super.key, this.radius = 16});

  final double radius;

  @override
  State<VideoSlot> createState() => _VideoSlotState();
}

class _VideoSlotState extends State<VideoSlot> {
  @override
  void initState() {
    super.initState();
    _stage.slots.add(this);
  }

  @override
  void dispose() {
    _stage.slots.remove(this);
    super.dispose();
  }

  bool get isInFront => ModalRoute.of(context)?.isCurrent ?? true;

  Rect? get place {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize || !box.attached) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  @override
  Widget build(BuildContext context) {
    // Rebuilds when another page covers this one, so that the video moves.
    ModalRoute.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.black,
        borderRadius: BorderRadius.circular(widget.radius),
      ),
      child: const SizedBox.expand(),
    );
  }
}

final _stage = _Stage();

/// Moves the video to the page that is in front.
class _Stage {
  final slots = <_VideoSlotState>[];
  (double, double, double, double, double)? _last;
  bool _isStarted = false;

  void start() {
    if (_isStarted) return;
    _isStarted = true;
    SchedulerBinding.instance.addPersistentFrameCallback((_) => _update());
    audioHandler.mediaItem.listen(
      (_) => SchedulerBinding.instance.scheduleFrame(),
    );
  }

  void _update() {
    final next = _place();
    if (next == _last) return;
    _last = next;
    final (x, y, width, height, radius) = next;
    placeWebVideo(x, y, width, height, radius);
  }

  (double, double, double, double, double) _place() {
    if (!isWebVideo(audioHandler.mediaItem.value)) return (0, 0, 0, 0, 0);
    for (final slot in slots.reversed) {
      if (!slot.mounted || !slot.isInFront) continue;
      if (slot.place case final place? when place.width >= 1) {
        return (
          place.left,
          place.top,
          place.width,
          place.height,
          slot.widget.radius,
        );
      }
    }
    // Something else is in front: the video waits at the top, where sheets
    // and dialogs leave it free. See [VideoRoom].
    final view = WidgetsBinding.instance.platformDispatcher.views.first;
    final width = view.physicalSize.width / view.devicePixelRatio;
    final top = view.padding.top / view.devicePixelRatio + 6;
    final size = min(smallestVideo * 16 / 9, width - 24);
    return ((width - size) / 2, top, size, smallestVideo, 14);
  }
}

/// Keeps sheets and dialogs below the video while one plays.
class VideoRoom extends StatefulWidget {
  const VideoRoom({super.key, required this.child});

  final Widget child;

  @override
  State<VideoRoom> createState() => _VideoRoomState();
}

class _VideoRoomState extends State<VideoRoom> {
  @override
  void initState() {
    super.initState();
    _stage.start();
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<MediaItem?>(
    stream: audioHandler.mediaItem,
    initialData: audioHandler.mediaItem.value,
    builder: (context, snapshot) {
      final theme = Theme.of(context);
      final media = MediaQuery.of(context);
      final hasVideo = isWebVideo(snapshot.data);
      final used = media.padding.top + smallestVideo + 14;
      return Theme(
        data: !hasVideo
            ? theme
            : theme.copyWith(
                bottomSheetTheme: theme.bottomSheetTheme.copyWith(
                  constraints: BoxConstraints(
                    maxWidth: 640,
                    maxHeight: max(240, media.size.height - used),
                  ),
                ),
                dialogTheme: theme.dialogTheme.copyWith(
                  insetPadding: EdgeInsets.fromLTRB(28, used, 28, 16),
                ),
              ),
        child: widget.child,
      );
    },
  );
}

/// Asks for a touch on the video when the browser needs one.
class VideoHint extends StatelessWidget {
  const VideoHint({super.key, this.color});

  final Color? color;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: webVideoBlocked,
    builder: (context, isBlocked, _) => AnimatedSize(
      duration: const Duration(milliseconds: 250),
      child: !isBlocked
          ? const SizedBox(width: double.infinity)
          : Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(FluentIcons.tap_single_24_filled, color: color),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      context.l10n!.tapVideoOnce,
                      style: TextStyle(
                        color: color,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
    ),
  );
}
