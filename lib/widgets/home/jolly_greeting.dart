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

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/services/friends/friends_service.dart';
import 'package:musify/utilities/greetings.dart';

/// The Dayan logo as a little character that dances and says something short.
/// A tap makes it jump and say something else.
class JollyGreeting extends StatefulWidget {
  const JollyGreeting({super.key});

  @override
  State<JollyGreeting> createState() => _JollyGreetingState();
}

class _JollyGreetingState extends State<JollyGreeting>
    with SingleTickerProviderStateMixin {
  static const _changeEvery = Duration(seconds: 14);

  late final AnimationController _dance = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 5),
  );
  Timer? _timer;
  int _index = math.Random().nextInt(100);

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(_changeEvery, (_) => _next());
    // After the startup animation, so that it is not missed.
    Timer(const Duration(milliseconds: 1900), _startDance);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _dance.dispose();
    super.dispose();
  }

  /// Dances once and rests until the next line, which saves battery.
  void _startDance() {
    if (!mounted || MediaQuery.disableAnimationsOf(context)) return;
    _dance.forward(from: 0);
  }

  void _next() {
    // Not while another tab is open.
    if (!mounted || !TickerMode.valuesOf(context).enabled) return;
    setState(() => _index++);
    _startDance();
  }

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;

    return ListenableBuilder(
      listenable: friendsService,
      builder: (context, _) {
        final lines = greetingsFor(
          DateTime.now(),
          name: friendsService.myName.split(' ').first,
        );
        final line = lines[_index % lines.length];

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            unawaited(HapticFeedback.lightImpact());
            _next();
          },
          child: Row(
            children: [
              RepaintBoundary(
                child: AnimatedBuilder(
                  animation: _dance,
                  builder: (_, _) => CustomPaint(
                    size: const Size(50, 46),
                    painter: _BuddyPainter(_dance.value, color),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 450),
                  switchInCurve: Curves.easeOutBack,
                  switchOutCurve: Curves.easeIn,
                  layoutBuilder: (current, previous) => Stack(
                    alignment: AlignmentDirectional.centerStart,
                    children: [...previous, ?current],
                  ),
                  transitionBuilder: (child, animation) => FadeTransition(
                    opacity: animation.drive(
                      Tween<double>(
                        begin: 0,
                        end: 1,
                      ).chain(CurveTween(curve: const Interval(0, 1))),
                    ),
                    child: SlideTransition(
                      position: Tween<Offset>(
                        begin: const Offset(0, 0.5),
                        end: Offset.zero,
                      ).animate(animation),
                      child: child,
                    ),
                  ),
                  child: Text(
                    line,
                    key: ValueKey(line),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// The logo with a face. [value] runs once from 0 to 1; at both ends it is the
/// plain logo.
class _BuddyPainter extends CustomPainter {
  const _BuddyPainter(this.value, this.color);

  final double value;
  final Color color;

  /// 0 outside of [start]..[end], 1 inside, with soft edges.
  double _window(double start, double end, [double edge = 0.05]) =>
      ((value - start) / edge).clamp(0.0, 1.0) *
      ((end - value) / edge).clamp(0.0, 1.0);

  @override
  void paint(Canvas canvas, Size size) {
    final isDancing = _window(0.02, 0.96, 0.06);
    final beat = math.sin(value * math.pi * 14);
    final hop = beat.abs() * isDancing;
    final face = Curves.easeInOut.transform(_window(0.1, 0.92, 0.07));

    const markSize = 32.0;
    final ground = Offset(size.width / 2, size.height - 6);
    _drawNotes(canvas, size, isDancing);

    canvas
      ..save()
      ..translate(ground.dx, ground.dy - hop * 6)
      ..rotate(beat * 0.13 * isDancing)
      // Stretches in the air and squashes on the ground.
      ..scale(
        1 + (1 - hop) * 0.07 * isDancing,
        1 - (1 - hop) * 0.09 * isDancing,
      )
      ..translate(-markSize / 2, -markSize)
      ..scale(markSize / 600);

    final fill = Paint()..color = color;
    final ink = Paint()..color = Colors.black;
    canvas
      ..drawPath(
        Path()
          ..moveTo(90, 0)
          ..lineTo(310, 0)
          ..arcToPoint(
            const Offset(310, 600),
            radius: const Radius.circular(300),
          )
          ..lineTo(90, 600)
          ..arcToPoint(const Offset(0, 510), radius: const Radius.circular(90))
          ..lineTo(0, 90)
          ..arcToPoint(const Offset(90, 0), radius: const Radius.circular(90))
          ..close(),
        fill,
      )
      ..drawCircle(const Offset(310, 300), 208, ink)
      ..drawCircle(const Offset(310, 300), 156 + 34 * face, fill);

    if (face < 1) {
      canvas
        ..save()
        ..translate(310, 300)
        ..scale(1 - face)
        ..translate(-310, -300)
        ..drawPath(
          Path()
            ..moveTo(266, 220)
            ..lineTo(398, 300)
            ..lineTo(266, 380)
            ..close(),
          ink
            ..style = PaintingStyle.fill
            ..strokeJoin = StrokeJoin.round,
        )
        ..restore();
    }
    if (face > 0) {
      canvas
        ..save()
        ..translate(310, 300)
        ..scale(face)
        ..translate(-310, -300);
      final blink = _window(0.36, 0.4, 0.015);
      final wink = _window(0.62, 0.74, 0.02);
      for (final (x, closed) in [
        (242.0, blink),
        (378.0, math.max(blink, wink)),
      ]) {
        canvas.drawOval(
          Rect.fromCenter(
            center: Offset(x, 262),
            width: 52,
            height: 74 * (1 - closed * 0.86),
          ),
          Paint()..color = Colors.black,
        );
      }
      canvas
        ..drawArc(
          Rect.fromCenter(
            center: const Offset(310, 338),
            width: 150,
            height: 100 + 24 * hop,
          ),
          0.25,
          math.pi - 0.5,
          false,
          Paint()
            ..color = Colors.black
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeWidth = 30,
        )
        ..restore();
    }
    canvas.restore();
  }

  void _drawNotes(Canvas canvas, Size size, double strength) {
    if (strength == 0) return;
    for (final (i, side) in [-1.0, 1.0, 1.0].indexed) {
      final progress = (value * 3 + i * 0.37) % 1;
      final alpha = math.sin(progress * math.pi) * strength;
      final center = Offset(
        size.width / 2 + side * (17 + progress * 7),
        size.height * 0.5 - progress * 18,
      );
      final paint = Paint()
        ..color = color.withValues(alpha: alpha * 0.9)
        ..strokeWidth = 1.3
        ..strokeCap = StrokeCap.round;
      canvas
        ..drawOval(
          Rect.fromCenter(center: center, width: 4.6, height: 3.4),
          paint,
        )
        ..drawLine(
          center + const Offset(2, 0),
          center + const Offset(2, -7),
          paint,
        )
        ..drawLine(
          center + const Offset(2, -7),
          center + const Offset(4.6, -5.2),
          paint,
        );
    }
  }

  @override
  bool shouldRepaint(_BuddyPainter old) =>
      old.value != value || old.color != color;
}
