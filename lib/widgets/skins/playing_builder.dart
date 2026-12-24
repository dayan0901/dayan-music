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

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:musify/main.dart';
import 'package:musify/utilities/tv.dart';

final Stream<bool> _playingStream = audioHandler.playbackState
    .map((state) => state.playing)
    .distinct()
    .asBroadcastStream();

/// Rebuilds when playback starts or stops.
class PlayingBuilder extends StatelessWidget {
  const PlayingBuilder({super.key, required this.builder});

  final Widget Function(BuildContext context, bool isPlaying) builder;

  @override
  Widget build(BuildContext context) => StreamBuilder<bool>(
    stream: _playingStream,
    initialData: audioHandler.playbackState.value.playing,
    builder: (context, snapshot) => builder(context, snapshot.data ?? false),
  );
}

/// Runs an endless animation only while [isActive], so nothing is drawn for
/// a paused song. The value goes from 0 to 1 once per [period].
class LoopingAnimation extends StatefulWidget {
  const LoopingAnimation({
    super.key,
    required this.isActive,
    required this.period,
    required this.builder,
    this.child,
  });

  final bool isActive;
  final Duration period;
  final Widget Function(BuildContext context, double value, Widget? child)
  builder;
  final Widget? child;

  @override
  State<LoopingAnimation> createState() => _LoopingAnimationState();
}

class _LoopingAnimationState extends State<LoopingAnimation>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.period,
  );

  /// What is drawn. Televisions often have weak chips, so there it changes
  /// 24 times a second, as in films, and leaves time for everything else.
  late final _drawn = ValueNotifier<double>(0);

  @override
  void initState() {
    super.initState();
    _controller.addListener(() {
      final value = _controller.value;
      final step = 1000 / 24 / widget.period.inMilliseconds;
      _drawn.value = isTv ? (value / step).floorToDouble() * step : value;
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(LoopingAnimation oldWidget) {
    super.didUpdateWidget(oldWidget);
    _controller.duration = widget.period;
    _sync();
  }

  void _sync() {
    final shouldRun =
        widget.isActive && !MediaQuery.disableAnimationsOf(context);
    if (shouldRun && !_controller.isAnimating) {
      _controller.repeat();
    } else if (!shouldRun) {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _drawn.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: AnimatedBuilder(
      animation: _drawn,
      builder: (context, child) => widget.builder(context, _drawn.value, child),
      child: widget.child,
    ),
  );
}

/// Small moving bars that show a song is playing. They are decorative and do
/// not analyse the sound, which would need the microphone permission.
class MusicBars extends StatelessWidget {
  const MusicBars({
    super.key,
    required this.color,
    this.size = const Size(18, 16),
    this.bars = 4,
    this.isActive = true,
  });

  final Color color;
  final Size size;
  final int bars;
  final bool isActive;

  @override
  Widget build(BuildContext context) => LoopingAnimation(
    isActive: isActive,
    period: const Duration(milliseconds: 1800),
    builder: (context, value, _) => CustomPaint(
      size: size,
      painter: _BarsPainter(value, color, bars, isActive),
    ),
  );
}

class _BarsPainter extends CustomPainter {
  const _BarsPainter(this.value, this.color, this.bars, this.isActive);

  final double value;
  final Color color;
  final int bars;
  final bool isActive;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    final step = size.width / bars;
    final width = step * 0.62;
    for (var i = 0; i < bars; i++) {
      // Whole-number speeds make the loop seamless.
      final wave =
          math.sin(2 * math.pi * (value * (1 + i % 3) + i * 0.37)) * 0.6 +
          math.sin(2 * math.pi * (value * (2 + i % 2) + i * 0.71)) * 0.4;
      final level = isActive ? 0.2 + 0.8 * (wave + 1) / 2 : 0.16;
      final height = size.height * level;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(step * i, size.height - height, width, height),
          Radius.circular(width / 2),
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_BarsPainter old) =>
      old.value != value || old.color != color || old.isActive != isActive;
}
