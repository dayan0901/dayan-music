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
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:musify/services/friends/listen_together.dart';
import 'package:musify/services/router_service.dart';

final _random = math.Random();
int _flying = 0;

/// Lets an emoji of either friend rise over whatever is on the screen.
void flyReaction(Reaction reaction) {
  final overlay = NavigationManager
      .router
      .routerDelegate
      .navigatorKey
      .currentState
      ?.overlay;
  if (overlay == null) return;
  for (var i = 0; i < math.min(reaction.count * 2, 10); i++) {
    // Someone taps very fast; more than this only costs smoothness.
    if (_flying >= 36) return;
    _flying++;
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => FlyingReaction(
        emoji: reaction.emoji,
        // The own ones start at the button, the friend's come from the left.
        start: reaction.isMine
            ? 0.62 + _random.nextDouble() * 0.3
            : 0.08 + _random.nextDouble() * 0.3,
        delay: Duration(milliseconds: i * 90 + _random.nextInt(60)),
        onDone: () {
          _flying--;
          entry.remove();
        },
      ),
    );
    overlay.insert(entry);
  }
}

class FlyingReaction extends StatefulWidget {
  const FlyingReaction({
    super.key,
    required this.emoji,
    required this.start,
    required this.onDone,
    this.delay = Duration.zero,
  });

  final String emoji;

  /// Where it starts, as a part of the width.
  final double start;
  final Duration delay;
  final VoidCallback onDone;

  @override
  State<FlyingReaction> createState() => _FlyingReactionState();
}

class _FlyingReactionState extends State<FlyingReaction>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: 2300 + _random.nextInt(900)),
  );
  late final Timer _starter;
  final _size = 26 + _random.nextDouble() * 20;
  final _sway = (_random.nextDouble() - 0.5) * 2;
  final _height = 0.5 + _random.nextDouble() * 0.28;
  bool _isDone = false;

  @override
  void initState() {
    super.initState();
    _controller.addStatusListener((status) {
      if (status.isCompleted) _finish();
    });
    _starter = Timer(widget.delay, _controller.forward);
  }

  void _finish() {
    if (_isDone) return;
    _isDone = true;
    widget.onDone();
  }

  @override
  void dispose() {
    _starter.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final isCalm = MediaQuery.disableAnimationsOf(context);
    // Drawn once and then only moved.
    final emoji = RepaintBoundary(
      child: Text(
        widget.emoji,
        textScaler: TextScaler.noScaling,
        style: TextStyle(
          fontSize: _size,
          color: Colors.white,
          decoration: TextDecoration.none,
        ),
      ),
    );
    return Positioned(
      left: size.width * widget.start - _size / 2,
      bottom: size.height * 0.12,
      child: IgnorePointer(
        child: ExcludeSemantics(
          child: AnimatedBuilder(
            animation: _controller,
            child: emoji,
            builder: (_, child) {
              final time = _controller.value;
              final rise = isCalm ? 0.0 : Curves.easeOutCubic.transform(time);
              final wave = isCalm
                  ? 0.0
                  : math.sin(time * math.pi * 2.4 + _sway) * 26 * _sway;
              final grow = Curves.elasticOut.transform(
                (time * 3.2).clamp(0.0, 1.0),
              );
              return Transform.translate(
                offset: Offset(wave, -size.height * _height * rise),
                child: Transform.rotate(
                  angle: wave / 90,
                  child: Transform.scale(
                    scale: isCalm ? 1 : 0.3 + 0.7 * grow,
                    child: Opacity(
                      opacity: time == 0
                          ? 0
                          : (1 - Curves.easeIn.transform(time)).clamp(0.0, 1.0),
                      child: child,
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
