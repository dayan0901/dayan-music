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
import 'package:musify/widgets/skins/playing_builder.dart';

/// A heart that fills [bounds].
Path heartPath(Rect bounds) {
  final w = bounds.width;
  final h = bounds.height;
  return (Path()
        ..moveTo(w * 0.5, h * 0.96)
        ..cubicTo(w * 0.1, h * 0.68, 0, h * 0.48, 0, h * 0.3)
        ..cubicTo(0, h * 0.02, w * 0.38, -h * 0.02, w * 0.5, h * 0.22)
        ..cubicTo(w * 0.62, -h * 0.02, w, h * 0.02, w, h * 0.3)
        ..cubicTo(w, h * 0.48, w * 0.9, h * 0.68, w * 0.5, h * 0.96)
        ..close())
      .shift(bounds.topLeft);
}

/// Button shape of the Nimi look.
class HeartBorder extends ShapeBorder {
  const HeartBorder();

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.zero;

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) =>
      heartPath(rect);

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      heartPath(rect);

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {}

  @override
  ShapeBorder scale(double t) => this;
}

/// A satin ribbon bow.
class RibbonBow extends StatelessWidget {
  const RibbonBow({super.key, required this.width});

  final double width;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return CustomPaint(
      size: Size(width, width * 0.72),
      painter: _BowPainter(colors.primary, colors.tertiary),
    );
  }
}

class _BowPainter extends CustomPainter {
  const _BowPainter(this.color, this.shine);

  final Color color;
  final Color shine;

  @override
  void paint(Canvas canvas, Size size) => paintBow(canvas, size, color, shine);

  @override
  bool shouldRepaint(_BowPainter old) =>
      old.color != color || old.shine != shine;
}

void paintBow(Canvas canvas, Size size, Color color, Color shine) {
  final w = size.width;
  final h = size.height;
  final dark = Color.lerp(color, const Color(0xFF5A1236), 0.42)!;
  final light = Color.lerp(shine, Colors.white, 0.35)!;
  final fold = Paint()
    ..color = dark.withValues(alpha: 0.7)
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeWidth = w * 0.013;

  // The right half is the mirrored left half.
  for (final isMirrored in [false, true]) {
    canvas.save();
    if (isMirrored) {
      canvas
        ..translate(w, 0)
        ..scale(-1, 1);
    }
    final shader = LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [light, color, dark],
      stops: const [0, 0.5, 1],
    ).createShader(Rect.fromLTWH(0, 0, w * 0.5, h));
    final satin = Paint()..shader = shader;

    canvas
      ..drawPath(
        Path()
          ..moveTo(w * 0.47, h * 0.42)
          ..quadraticBezierTo(w * 0.36, h * 0.7, w * 0.2, h * 0.98)
          ..lineTo(w * 0.27, h * 0.87)
          ..lineTo(w * 0.36, h)
          ..quadraticBezierTo(w * 0.47, h * 0.75, w * 0.52, h * 0.45)
          ..close(),
        satin,
      )
      ..drawPath(
        Path()
          ..moveTo(w * 0.48, h * 0.36)
          ..cubicTo(w * 0.36, -h * 0.02, w * 0.06, -h * 0.06, w * 0.03, h * 0.2)
          ..cubicTo(w * 0.01, h * 0.34, w * 0.02, h * 0.5, w * 0.05, h * 0.6)
          ..cubicTo(w * 0.12, h * 0.74, w * 0.36, h * 0.62, w * 0.48, h * 0.42)
          ..close(),
        satin,
      )
      ..drawPath(
        Path()
          ..moveTo(w * 0.44, h * 0.38)
          ..quadraticBezierTo(w * 0.3, h * 0.24, w * 0.17, h * 0.26)
          ..moveTo(w * 0.44, h * 0.41)
          ..quadraticBezierTo(w * 0.32, h * 0.46, w * 0.21, h * 0.46),
        fold,
      )
      ..restore();
  }

  final knot = RRect.fromRectAndRadius(
    Rect.fromCenter(
      center: Offset(w * 0.5, h * 0.39),
      width: w * 0.13,
      height: h * 0.25,
    ),
    Radius.circular(w * 0.045),
  );
  canvas
    ..drawRRect(
      knot,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [light, color],
        ).createShader(knot.outerRect),
    )
    ..drawRRect(knot, fold);
}

/// A cover in a scalloped frame with pearls and a bow on top. The bow sways a
/// little while music plays.
class NimiFrame extends StatelessWidget {
  const NimiFrame({super.key, required this.size, required this.cover});

  final double size;

  /// Must be `size * 0.8` wide and high.
  final Widget cover;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return SizedBox.square(
      dimension: size,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          CustomPaint(
            size: Size.square(size),
            painter: _FramePainter(colors.primary, colors.tertiary),
          ),
          ClipRRect(
            borderRadius: BorderRadius.circular(size * 0.09),
            child: cover,
          ),
          Positioned(
            top: -size * 0.075,
            child: PlayingBuilder(
              builder: (context, isPlaying) => LoopingAnimation(
                isActive: isPlaying,
                period: const Duration(seconds: 4),
                child: RibbonBow(width: size * 0.38),
                builder: (context, value, child) => Transform.rotate(
                  angle: math.sin(value * 2 * math.pi) * 0.045,
                  child: child,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FramePainter extends CustomPainter {
  const _FramePainter(this.color, this.shine);

  final Color color;
  final Color shine;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final inner = Rect.fromCircle(
      center: size.center(Offset.zero),
      radius: w * 0.445,
    );
    final edge = Path()
      ..addRRect(RRect.fromRectAndRadius(inner, Radius.circular(w * 0.12)));
    final metric = edge.computeMetrics().first;
    final paint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color.lerp(color, Colors.white, 0.35)!, color, shine],
      ).createShader(Offset.zero & size);

    const scallops = 36;
    for (var i = 0; i < scallops; i++) {
      final point = metric
          .getTangentForOffset(metric.length * i / scallops)!
          .position;
      canvas.drawCircle(point, w * 0.047, paint);
    }
    canvas.drawPath(edge, paint);

    // Pearls sit between the frame and the cover.
    final pearls = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          inner.deflate(w * 0.012),
          Radius.circular(w * 0.11),
        ),
      );
    final string = pearls.computeMetrics().first;
    const count = 60;
    for (var i = 0; i < count; i++) {
      final point = string
          .getTangentForOffset(string.length * i / count)!
          .position;
      canvas
        ..drawCircle(
          point,
          w * 0.0105,
          Paint()..color = const Color(0xFFFFF4EC),
        )
        ..drawCircle(
          point - Offset(w * 0.003, w * 0.003),
          w * 0.004,
          Paint()..color = Colors.white,
        );
    }
  }

  @override
  bool shouldRepaint(_FramePainter old) =>
      old.color != color || old.shine != shine;
}

/// Hearts, petals and sparkles drifting down behind the content, mostly along
/// the sides so that text stays easy to read.
class DriftingHearts extends StatelessWidget {
  const DriftingHearts({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return IgnorePointer(
      child: LoopingAnimation(
        isActive: true,
        period: const Duration(seconds: 26),
        builder: (context, value, _) => CustomPaint(
          size: Size.infinite,
          painter: _DriftPainter(value, colors.primary, colors.tertiary),
        ),
      ),
    );
  }
}

/// Draws something short, from 0 to 1, where the screen was touched.
typedef TouchPaint = void Function(
  Canvas canvas,
  double value,
  Offset origin,
  Color color,
  Color shine,
);

/// Lets something fly up from wherever the user taps.
class TouchEffect extends StatefulWidget {
  const TouchEffect({super.key, required this.paint, required this.child});

  final TouchPaint paint;

  final Widget child;

  @override
  State<TouchEffect> createState() => _TouchEffectState();
}

class _TouchEffectState extends State<TouchEffect>
    with SingleTickerProviderStateMixin {
  static const _lifetime = Duration(milliseconds: 1300);

  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: _lifetime,
  );
  Offset _origin = Offset.zero;
  Offset? _touchedAt;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (event) => _touchedAt = event.localPosition,
      onPointerUp: (event) {
        final start = _touchedAt;
        // Only for taps: an effect at every scroll would be too much.
        if (start == null ||
            (event.localPosition - start).distance > 12 ||
            MediaQuery.disableAnimationsOf(context)) {
          return;
        }
        _origin = event.localPosition;
        _controller.forward(from: 0);
      },
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          widget.child,
          Positioned.fill(
            child: IgnorePointer(
              child: RepaintBoundary(
                child: AnimatedBuilder(
                  animation: _controller,
                  builder: (_, _) => CustomPaint(
                    painter: _controller.isAnimating
                        ? _TouchPainter(
                            widget.paint,
                            _controller.value,
                            _origin,
                            colors.primary,
                            colors.tertiary,
                          )
                        : null,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Hearts that fly up, for Nimi.
void paintHeartBurst(
  Canvas canvas,
  double value,
  Offset origin,
  Color color,
  Color shine,
) {
  for (var i = 0; i < 7; i++) {
    final angle = -math.pi / 2 + (i - 3) * 0.34;
    final reach = (54 + 22 * (i % 3)) * Curves.easeOut.transform(value);
    final center =
        origin +
        Offset(math.cos(angle), math.sin(angle)) * reach +
        Offset(math.sin(value * 6 + i) * 5, -30 * value * value);
    canvas.drawPath(
      heartPath(Rect.fromCircle(center: center, radius: 5 + (i % 3) * 2.5)),
      Paint()
        ..color = (i.isEven ? color : shine).withValues(
          alpha: (1 - value) * 0.9,
        ),
    );
  }
}

class _TouchPainter extends CustomPainter {
  const _TouchPainter(
    this.effect,
    this.value,
    this.origin,
    this.color,
    this.shine,
  );

  final TouchPaint effect;
  final double value;
  final Offset origin;
  final Color color;
  final Color shine;

  @override
  void paint(Canvas canvas, Size size) =>
      effect(canvas, value, origin, color, shine);

  @override
  bool shouldRepaint(_TouchPainter old) => old.value != value;
}

/// Lets a button beat like a heart while music plays.
class Heartbeat extends StatelessWidget {
  const Heartbeat({super.key, required this.isActive, required this.child});

  final bool isActive;
  final Widget child;

  @override
  Widget build(BuildContext context) => LoopingAnimation(
    isActive: isActive,
    period: const Duration(milliseconds: 1500),
    child: child,
    builder: (context, value, child) {
      // Two quick beats, then a rest.
      double beat(double at) {
        final distance = (value - at).abs();
        return distance < 0.09 ? math.cos(distance / 0.09 * math.pi / 2) : 0;
      }

      return Transform.scale(
        scale: isActive ? 1 + 0.07 * beat(0.12) + 0.05 * beat(0.32) : 1,
        child: child,
      );
    },
  );
}

class _DriftPainter extends CustomPainter {
  const _DriftPainter(this.value, this.color, this.shine);

  final double value;
  final Color color;
  final Color shine;

  @override
  void paint(Canvas canvas, Size size) {
    final random = math.Random(5);
    for (var i = 0; i < 18; i++) {
      final offset = random.nextDouble();
      final side = random.nextDouble();
      final scale = 0.6 + random.nextDouble() * 0.8;
      // Whole-number speeds make the loop seamless.
      final speed = 1 + i % 2;
      final progress = (value * speed + offset) % 1;
      final sway = math.sin(2 * math.pi * (value * (2 + i % 3) + offset));

      // Squaring moves most of them towards the edges.
      final inset = side * side * 0.42;
      final x = (i.isEven ? inset : 1 - inset) * size.width + sway * 12;
      final y = progress * (size.height + 60) - 30;
      final fade = math.sin(progress * math.pi);
      final paint = Paint()
        ..color = (i % 3 == 0 ? shine : color).withValues(alpha: 0.42 * fade);

      canvas
        ..save()
        ..translate(x, y)
        ..rotate(sway * 0.5 + offset * 2);
      final r = 8 * scale;
      switch (i % 3) {
        case 0:
          canvas.drawPath(_sparkle(r), paint);
        case 1:
          canvas.drawPath(
            heartPath(Rect.fromCircle(center: Offset.zero, radius: r)),
            paint,
          );
        default:
          canvas.drawOval(
            Rect.fromCenter(
              center: Offset.zero,
              width: r * 1.9,
              height: r * 1.05,
            ),
            paint,
          );
      }
      canvas.restore();
    }

    _paintButterflies(canvas, size);
  }

  /// Two butterflies that wander across the page.
  void _paintButterflies(Canvas canvas, Size size) {
    for (var i = 0; i < 2; i++) {
      final time = (value + i * 0.5) % 1;
      final turn = time * 2 * math.pi;
      final x = (i.isEven ? time : 1 - time) * (size.width + 80) - 40;
      final y =
          size.height * (0.22 + i * 0.4) +
          math.sin(turn * 3) * 34 +
          math.sin(turn * 7) * 9;
      // Wings close and open several times a second.
      final wing = 0.35 + 0.65 * math.sin(value * 2 * math.pi * 60 + i).abs();
      final tone = i.isEven ? shine : color;

      canvas
        ..save()
        ..translate(x, y)
        ..rotate((i.isEven ? 0.5 : -0.5) + math.sin(turn * 3) * 0.2);
      for (final side in [-1.0, 1.0]) {
        canvas
          ..save()
          ..scale(side * wing, 1)
          ..drawPath(
            Path()
              ..moveTo(0, 0)
              ..cubicTo(6, -15, 21, -14, 17, -3)
              ..cubicTo(15, 3, 6, 3, 0, 1)
              ..cubicTo(8, 4, 14, 9, 9, 13)
              ..cubicTo(5, 15, 1, 8, 0, 3)
              ..close(),
            Paint()..color = tone.withValues(alpha: 0.6),
          )
          ..restore();
      }
      canvas
        ..drawLine(
          const Offset(0, -5),
          const Offset(0, 8),
          Paint()
            ..color = Colors.white.withValues(alpha: 0.7)
            ..strokeWidth = 1.6
            ..strokeCap = StrokeCap.round,
        )
        ..restore();
    }
  }

  Path _sparkle(double r) {
    final path = Path()..moveTo(0, -r);
    for (var i = 1; i <= 4; i++) {
      final angle = -math.pi / 2 + i * math.pi / 2;
      path.quadraticBezierTo(0, 0, math.cos(angle) * r, math.sin(angle) * r);
    }
    return path..close();
  }

  @override
  bool shouldRepaint(_DriftPainter old) =>
      old.value != value || old.color != color || old.shine != shine;
}
