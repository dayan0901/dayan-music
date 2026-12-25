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

const _turn = 2 * math.pi;

// ------------------------------------------------------------------ shapes

/// A cherry petal that grows upwards from the origin, with the small notch at
/// its tip.
Path petalPath(double length, double width) => Path()
  ..moveTo(0, 0)
  ..cubicTo(
    -width * 0.62,
    -length * 0.3,
    -width * 0.6,
    -length * 0.86,
    -width * 0.16,
    -length,
  )
  ..lineTo(0, -length * 0.88)
  ..lineTo(width * 0.16, -length)
  ..cubicTo(width * 0.6, -length * 0.86, width * 0.62, -length * 0.3, 0, 0)
  ..close();

/// A whole blossom around [center].
void paintBlossom(
  Canvas canvas,
  Offset center,
  double radius,
  Color petals,
  Color heart, {
  double turn = 0,
}) {
  final petal = petalPath(radius, radius * 0.98);
  final paint = Paint()..color = petals;
  canvas
    ..save()
    ..translate(center.dx, center.dy)
    ..rotate(turn);
  for (var i = 0; i < 5; i++) {
    canvas
      ..drawPath(petal, paint)
      ..rotate(_turn / 5);
  }
  canvas.drawCircle(Offset.zero, radius * 0.17, Paint()..color = heart);
  final dust = Paint()..color = heart.withValues(alpha: 0.8);
  for (var i = 0; i < 5; i++) {
    canvas
      ..drawCircle(Offset(0, -radius * 0.38), radius * 0.05, dust)
      ..rotate(_turn / 5);
  }
  canvas.restore();
}

/// Button shape of the Sakura look: a blossom.
class BlossomBorder extends ShapeBorder {
  const BlossomBorder();

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.zero;

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) {
    final center = rect.center;
    final radius = rect.shortestSide / 2;
    final path = Path();
    // Deep enough to be a flower, wide enough for the icon in the middle.
    const steps = 100;
    for (var i = 0; i < steps; i++) {
      final angle = i / steps * _turn - math.pi / 2;
      final wave = math.cos(5 * (angle + math.pi / 2)).abs();
      final reach = radius * (0.83 + 0.17 * math.pow(wave, 0.7));
      final point = center + Offset(math.cos(angle), math.sin(angle)) * reach;
      i == 0
          ? path.moveTo(point.dx, point.dy)
          : path.lineTo(point.dx, point.dy);
    }
    return path..close();
  }

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      getOuterPath(rect);

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {}

  @override
  ShapeBorder scale(double t) => this;
}

/// Paints [still] once and only [moving] with every frame.
class _World extends StatelessWidget {
  const _World({
    required this.period,
    required this.still,
    required this.moving,
  });

  final Duration period;
  final CustomPainter still;
  final CustomPainter Function(double value) moving;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Stack(
      fit: StackFit.expand,
      children: [
        RepaintBoundary(child: CustomPaint(painter: still)),
        LoopingAnimation(
          isActive: true,
          period: period,
          builder: (context, value, _) =>
              CustomPaint(size: Size.infinite, painter: moving(value)),
        ),
      ],
    ),
  );
}

void _paintSky(Canvas canvas, Size size, List<Color> colors) => canvas.drawRect(
  Offset.zero & size,
  Paint()
    ..shader = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: colors,
    ).createShader(Offset.zero & size),
);

void _paintLight(Canvas canvas, Offset center, double radius, Color color) =>
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..shader = RadialGradient(colors: [color, color.withValues(alpha: 0)])
            .createShader(Rect.fromCircle(center: center, radius: radius)),
    );

// ------------------------------------------------------------------ Sakura

/// A cherry branch at night that sways in the wind and loses its petals.
class SakuraNight extends StatelessWidget {
  const SakuraNight({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return _World(
      period: const Duration(seconds: 28),
      still: _SakuraSkyPainter(colors.surface, colors.primary, colors.tertiary),
      moving: (value) => _SakuraPainter(value, colors.primary, colors.tertiary),
    );
  }
}

class _SakuraSkyPainter extends CustomPainter {
  const _SakuraSkyPainter(this.night, this.color, this.shine);

  final Color night;
  final Color color;
  final Color shine;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    _paintSky(canvas, size, [
      Color.lerp(night, shine, 0.22)!,
      Color.lerp(night, color, 0.14)!,
      night,
    ]);
    final moon = Offset(w * 0.2, h * 0.24);
    final radius = math.min(w, h) * 0.15;
    _paintLight(canvas, moon, radius * 3.4, color.withValues(alpha: 0.2));
    canvas.drawCircle(
      moon,
      radius,
      Paint()
        ..color = Color.lerp(color, Colors.white, 0.5)!.withValues(alpha: 0.2),
    );

    // Quiet mountains far away.
    for (final (level, height, amount, shift) in [
      (0.86, 0.09, 0.15, 0.1),
      (0.92, 0.06, 0.08, 0.6),
    ]) {
      final hills = Path()..moveTo(0, h);
      for (var i = 0; i <= 30; i++) {
        final x = i / 30;
        final y = math.sin((x * 2.2 + shift) * math.pi).abs() * height;
        hills.lineTo(x * w, (level - y + height / 2) * h);
      }
      canvas.drawPath(
        hills
          ..lineTo(w, h)
          ..close(),
        Paint()..color = Color.lerp(night, shine, amount)!,
      );
    }
  }

  @override
  bool shouldRepaint(_SakuraSkyPainter old) =>
      old.night != night || old.color != color || old.shine != shine;
}

class _SakuraPainter extends CustomPainter {
  const _SakuraPainter(this.value, this.color, this.shine);

  final double value;
  final Color color;
  final Color shine;

  @override
  void paint(Canvas canvas, Size size) {
    _paintBranch(canvas, size);
    _paintPetals(canvas, size);
  }

  void _paintBranch(Canvas canvas, Size size) {
    final w = size.width;
    final unit = math.min(w, size.height * 0.62);
    final wind =
        math.sin(value * _turn * 3) * 0.6 + math.sin(value * _turn * 7) * 0.4;
    canvas
      ..save()
      ..translate(w + unit * 0.03, unit * 0.1)
      ..rotate(wind * 0.016);

    final wood = Paint()
      ..color = const Color(0xFF3B2530)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    // Each twig: where it starts, how it bends, where it ends, how thick.
    const twigs = [
      (Offset.zero, Offset(-0.3, 0.02), Offset(-0.62, 0.17), 0.019),
      (Offset(-0.22, 0.03), Offset(-0.34, 0.16), Offset(-0.38, 0.33), 0.011),
      (Offset(-0.4, 0.08), Offset(-0.52, 0.06), Offset(-0.66, 0.02), 0.008),
      (Offset(-0.08, 0.01), Offset(-0.12, 0.16), Offset(-0.1, 0.42), 0.01),
    ];
    for (final (from, bend, to, width) in twigs) {
      canvas.drawPath(
        Path()
          ..moveTo(from.dx * unit, from.dy * unit)
          ..quadraticBezierTo(
            bend.dx * unit,
            bend.dy * unit,
            to.dx * unit,
            to.dy * unit,
          ),
        wood..strokeWidth = width * unit,
      );
    }

    final random = math.Random(8);
    final heart = Color.lerp(shine, const Color(0xFFFFE28A), 0.6)!;
    for (final (index, (from, bend, to, _)) in twigs.indexed) {
      final count = index == 0 ? 9 : 5;
      for (var i = 0; i < count; i++) {
        final t = (i + 0.7) / count;
        final point =
            from * ((1 - t) * (1 - t)) + bend * (2 * t * (1 - t)) + to * t * t;
        final jitter =
            Offset(random.nextDouble() - 0.5, random.nextDouble() - 0.5) * 0.07;
        final radius = 0.026 + random.nextDouble() * 0.02;
        paintBlossom(
          canvas,
          (point + jitter) * unit,
          radius * unit,
          Color.lerp(
            color,
            Colors.white,
            random.nextDouble() * 0.5,
          )!.withValues(alpha: 0.62),
          heart.withValues(alpha: 0.75),
          turn: random.nextDouble() * _turn + wind * 0.08 * (i.isEven ? 1 : -1),
        );
      }
    }
    canvas.restore();
  }

  void _paintPetals(Canvas canvas, Size size) {
    final random = math.Random(21);
    final petal = petalPath(1, 0.86);
    for (var i = 0; i < 24; i++) {
      final offset = random.nextDouble();
      final lane = random.nextDouble();
      final length = 8 + random.nextDouble() * 8;
      // Whole-number speeds make the loop seamless.
      final progress = (value * (1 + i % 3) + offset) % 1;
      final gust = math.sin(_turn * (value * 2 + lane));
      // They come from the branch and are carried to the left.
      final x =
          size.width * (1.15 - 0.95 * progress - lane * 0.75 + 0.45 * offset) +
          gust * 22;
      final y = progress * (size.height + 50) - 25;
      final fade = math.sin(progress * math.pi);
      canvas
        ..save()
        ..translate(x, y)
        ..rotate(_turn * (progress * (1 + i % 2) + offset))
        // Turning edge-on and back is what makes a petal flutter.
        ..scale(length * math.cos(_turn * (progress * 3 + lane)), length)
        ..drawPath(
          petal,
          Paint()
            ..color = Color.lerp(
              color,
              i % 4 == 0 ? shine : Colors.white,
              0.35,
            )!.withValues(alpha: 0.55 * fade),
        )
        ..restore();
    }
  }

  @override
  bool shouldRepaint(_SakuraPainter old) =>
      old.value != value || old.color != color || old.shine != shine;
}

/// The cover as the heart of a blossom that opens when music plays and turns
/// slowly.
class BlossomCover extends StatelessWidget {
  const BlossomCover({super.key, required this.size, required this.cover});

  final double size;

  /// Must be `size * 0.66` wide and high.
  final Widget cover;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return PlayingBuilder(
      builder: (context, isPlaying) => SizedBox.square(
        dimension: size,
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: isPlaying ? 1 : 0),
          duration: const Duration(milliseconds: 1400),
          curve: Curves.easeInOutCubic,
          builder: (context, open, child) => LoopingAnimation(
            isActive: isPlaying,
            period: const Duration(seconds: 40),
            child: child,
            builder: (context, value, child) => CustomPaint(
              painter: _BlossomPainter(
                value,
                open,
                colors.primary,
                colors.tertiary,
              ),
              child: child,
            ),
          ),
          child: Center(child: ClipOval(child: cover)),
        ),
      ),
    );
  }
}

class _BlossomPainter extends CustomPainter {
  const _BlossomPainter(this.value, this.open, this.color, this.shine);

  final double value;

  /// 0 for closed, 1 for wide open.
  final double open;
  final Color color;
  final Color shine;

  @override
  void paint(Canvas canvas, Size size) {
    final radius = size.width / 2;
    final center = size.center(Offset.zero);
    final breath = math.sin(value * _turn * 10) * 0.012 * open;
    _paintLight(
      canvas,
      center,
      radius * 1.25,
      color.withValues(alpha: 0.12 + 0.16 * open),
    );
    canvas
      ..save()
      ..translate(center.dx, center.dy)
      ..rotate(value * _turn);

    for (final (layer, tone) in [
      (0, Color.lerp(color, shine, 0.7)!),
      (1, Color.lerp(color, Colors.white, 0.2)!),
    ]) {
      final reach = radius * (0.8 + 0.19 * open + breath - layer * 0.05);
      final petal = petalPath(reach, radius * (0.62 + 0.18 * open));
      final paint = Paint()
        ..shader = RadialGradient(
          colors: [
            Color.lerp(tone, const Color(0xFF8E2F5B), 0.62)!,
            tone,
            Color.lerp(tone, Colors.white, 0.4)!,
          ],
          stops: const [0.64, 0.86, 1],
        ).createShader(Rect.fromCircle(center: Offset.zero, radius: reach));
      final edge = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = radius * 0.01
        ..color = const Color(0xFF8E2F5B).withValues(alpha: 0.32);
      canvas
        ..save()
        ..rotate(layer * _turn / 10);
      for (var i = 0; i < 5; i++) {
        canvas
          ..drawPath(petal, paint)
          ..drawPath(petal, edge)
          ..rotate(_turn / 5);
      }
      canvas.restore();
    }

    // Golden dust around the cover.
    final dust = Paint()..color = const Color(0xFFFFE7A3);
    const grains = 40;
    for (var i = 0; i < grains; i++) {
      canvas
        ..drawCircle(
          Offset(0, -radius * (0.69 + (i % 3) * 0.024 * (0.4 + open))),
          radius * (i % 3 == 2 ? 0.013 : 0.009),
          dust,
        )
        ..rotate(_turn / grains);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_BlossomPainter old) =>
      old.value != value ||
      old.open != open ||
      old.color != color ||
      old.shine != shine;
}

// ------------------------------------------------------------------- Ocean

/// Below the sea: light from above, jellyfish, fish, seaweed and bubbles.
class DeepSea extends StatelessWidget {
  const DeepSea({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return _World(
      period: const Duration(seconds: 32),
      still: _WaterPainter(colors.surface, colors.primary, colors.tertiary),
      moving: (value) =>
          _SeaPainter(value, colors.surface, colors.primary, colors.tertiary),
    );
  }
}

class _WaterPainter extends CustomPainter {
  const _WaterPainter(this.deep, this.color, this.shine);

  final Color deep;
  final Color color;
  final Color shine;

  @override
  void paint(Canvas canvas, Size size) => _paintSky(canvas, size, [
    Color.lerp(deep, Color.lerp(color, shine, 0.5), 0.34)!,
    Color.lerp(deep, shine, 0.12)!,
    deep,
  ]);

  @override
  bool shouldRepaint(_WaterPainter old) =>
      old.deep != deep || old.color != color || old.shine != shine;
}

class _SeaPainter extends CustomPainter {
  const _SeaPainter(this.value, this.deep, this.color, this.shine);

  final double value;
  final Color deep;
  final Color color;
  final Color shine;

  @override
  void paint(Canvas canvas, Size size) {
    _paintRays(canvas, size);
    _paintFish(canvas, size);
    _paintJellyfish(canvas, size, 0.86, 0.62, 0.062, 0);
    _paintJellyfish(canvas, size, 0.14, 0.34, 0.042, 0.45);
    _paintSeaweed(canvas, size);
    _paintBubbles(canvas, size);
  }

  void _paintRays(Canvas canvas, Size size) {
    final light = Color.lerp(shine, Colors.white, 0.4)!;
    for (var i = 0; i < 5; i++) {
      final sway = math.sin(_turn * (value * (1 + i % 2) + i * 0.21));
      final top = size.width * (0.04 + i * 0.23 + sway * 0.02);
      final bottom = top + size.width * (0.16 + sway * 0.09);
      final width = size.width * (0.05 + (i % 3) * 0.03);
      final reach = size.height * 0.72;
      canvas.drawPath(
        Path()
          ..moveTo(top, 0)
          ..lineTo(top + width, 0)
          ..lineTo(bottom + width * 3, reach)
          ..lineTo(bottom, reach)
          ..close(),
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              light.withValues(alpha: 0.09 + 0.035 * sway),
              light.withValues(alpha: 0),
            ],
          ).createShader(Rect.fromLTWH(0, 0, size.width, reach)),
      );
    }
  }

  /// A small school that crosses the water once in every round.
  void _paintFish(Canvas canvas, Size size) {
    if (value > 0.6) return;
    final progress = value / 0.6;
    final paint = Paint()..color = shine.withValues(alpha: 0.32);
    for (var i = 0; i < 9; i++) {
      final row = (i % 3) - 1;
      final x =
          -60 + (size.width + 220) * progress - (i ~/ 3) * 24 - (i % 2) * 11;
      final y =
          size.height * 0.5 +
          row * 17 +
          (i ~/ 3) * 5 +
          math.sin(_turn * (progress * 2 + i * 0.03)) * 16;
      final tail = math.sin(_turn * (value * 60 + i * 0.2)) * 2.4;
      canvas.drawPath(
        Path()
          ..moveTo(x + 9, y)
          ..quadraticBezierTo(x + 2, y - 5, x - 6, y)
          ..lineTo(x - 11, y - 4 + tail)
          ..lineTo(x - 11, y + 4 + tail)
          ..lineTo(x - 6, y)
          ..quadraticBezierTo(x + 2, y + 5, x + 9, y)
          ..close(),
        paint,
      );
    }
  }

  void _paintJellyfish(
    Canvas canvas,
    Size size,
    double left,
    double top,
    double scale,
    double phase,
  ) {
    final time = (value + phase) % 1;
    // It swims a little with every beat of its bell.
    final beat = math.sin(_turn * time * 9);
    final r = math.max(size.shortestSide * scale, 14) * (1 + beat * 0.06);
    final squeeze = 1 - beat * 0.1;
    canvas
      ..save()
      ..translate(
        size.width * (left + 0.04 * math.sin(_turn * time)),
        size.height * (top + 0.07 * math.cos(_turn * time)) - beat * 3,
      )
      ..rotate(0.18 * math.sin(_turn * time));
    _paintLight(canvas, Offset.zero, r * 2.6, color.withValues(alpha: 0.2));

    final arms = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 6; i++) {
      final x = (i - 2.5) * r * 0.3 * squeeze;
      final arm = Path()..moveTo(x, 0);
      for (var j = 1; j <= 8; j++) {
        arm.lineTo(
          x + math.sin(_turn * (time * 9 - j * 0.11) + i) * r * 0.035 * j,
          j * r * (i.isEven ? 0.27 : 0.19),
        );
      }
      canvas.drawPath(
        arm,
        arms
          ..strokeWidth = i.isEven ? 1.3 : 2.2
          ..color = (i.isEven ? color : shine).withValues(alpha: 0.36),
      );
    }

    final bell = Path()
      ..moveTo(-r * squeeze, 0)
      ..cubicTo(
        -r * squeeze,
        -r * 1.35,
        r * squeeze,
        -r * 1.35,
        r * squeeze,
        0,
      );
    for (var i = 4; i > 0; i--) {
      final to = -r * squeeze + 2 * r * squeeze * (i - 1) / 4;
      bell.quadraticBezierTo(to + r * squeeze / 4, r * 0.2, to, 0);
    }
    canvas
      ..drawPath(
        bell..close(),
        Paint()
          ..shader =
              RadialGradient(
                center: const Alignment(-0.2, -0.5),
                colors: [
                  Colors.white.withValues(alpha: 0.5),
                  color.withValues(alpha: 0.34),
                  shine.withValues(alpha: 0.14),
                ],
              ).createShader(
                Rect.fromCenter(
                  center: Offset(0, -r * 0.5),
                  width: r * 2.2,
                  height: r * 1.6,
                ),
              ),
      )
      ..restore();
  }

  void _paintSeaweed(Canvas canvas, Size size) {
    final h = size.height;
    for (var i = 0; i < 11; i++) {
      final isLeft = i < 6;
      final x = isLeft
          ? size.width * (0.01 + i * 0.038)
          : size.width * (0.99 - (i - 6) * 0.045);
      final height = h * (0.1 + ((i * 7) % 5) * 0.028);
      final blade = Path()..moveTo(x, h);
      const joints = 7;
      for (var j = 1; j <= joints; j++) {
        final t = j / joints;
        blade.lineTo(
          x + math.sin(_turn * (value * 4 + i * 0.13) - t * 2.6) * 15 * t * t,
          h - height * t,
        );
      }
      canvas.drawPath(
        blade,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = 5 - (i % 3) * 1.1
          ..color = Color.lerp(
            deep,
            color,
            0.2 + (i % 3) * 0.08,
          )!.withValues(alpha: 0.85),
      );
    }
  }

  void _paintBubbles(Canvas canvas, Size size) {
    final random = math.Random(4);
    for (var i = 0; i < 20; i++) {
      final offset = random.nextDouble();
      final lane = random.nextDouble();
      final radius = 2 + random.nextDouble() * 5.5;
      final progress = (value * (1 + i % 3) + offset) % 1;
      final center = Offset(
        size.width * lane +
            math.sin(_turn * (value * (3 + i % 4) + offset)) * 9,
        size.height * (1.04 - 1.1 * progress),
      );
      paintBubble(
        canvas,
        center,
        radius * (0.7 + 0.5 * progress),
        shine,
        0.55 * math.sin(progress * math.pi),
      );
    }
  }

  @override
  bool shouldRepaint(_SeaPainter old) =>
      old.value != value || old.color != color || old.shine != shine;
}

void paintBubble(
  Canvas canvas,
  Offset center,
  double radius,
  Color color,
  double strength,
) => canvas
  ..drawCircle(
    center,
    radius,
    Paint()..color = color.withValues(alpha: strength * 0.2),
  )
  ..drawCircle(
    center,
    radius,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(0.8, radius * 0.12)
      ..color = Color.lerp(
        color,
        Colors.white,
        0.4,
      )!.withValues(alpha: strength * 0.8),
  )
  ..drawCircle(
    center - Offset(radius * 0.35, radius * 0.38),
    radius * 0.2,
    Paint()..color = Colors.white.withValues(alpha: strength),
  );

/// The cover inside a big soap-like bubble that wobbles with the music.
class BubbleCover extends StatelessWidget {
  const BubbleCover({super.key, required this.size, required this.cover});

  final double size;

  /// Must be `size * 0.84` wide and high.
  final Widget cover;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return PlayingBuilder(
      builder: (context, isPlaying) => SizedBox.square(
        dimension: size,
        child: LoopingAnimation(
          isActive: isPlaying,
          period: const Duration(seconds: 12),
          builder: (context, value, child) => CustomPaint(
            painter: _BubblePainter(
              value,
              colors.primary,
              colors.tertiary,
              isPlaying: isPlaying,
              isFront: false,
            ),
            foregroundPainter: _BubblePainter(
              value,
              colors.primary,
              colors.tertiary,
              isPlaying: isPlaying,
              isFront: true,
            ),
            child: Transform.translate(
              offset: Offset(0, math.sin(value * _turn * 2) * size * 0.008),
              child: child,
            ),
          ),
          child: Center(child: ClipOval(child: cover)),
        ),
      ),
    );
  }
}

class _BubblePainter extends CustomPainter {
  const _BubblePainter(
    this.value,
    this.color,
    this.shine, {
    required this.isPlaying,
    required this.isFront,
  });

  final double value;
  final Color color;
  final Color shine;
  final bool isPlaying;
  final bool isFront;

  /// A circle whose edge is never quite still.
  Path _skin(Offset center, double radius) {
    final path = Path();
    const steps = 72;
    final wobble = isPlaying ? 0.011 : 0.004;
    for (var i = 0; i < steps; i++) {
      final angle = i / steps * _turn;
      final reach =
          radius *
          (1 +
              wobble * math.sin(angle * 3 + value * _turn * 4) +
              wobble * math.sin(angle * 5 - value * _turn * 3));
      final point = center + Offset(math.cos(angle), math.sin(angle)) * reach;
      i == 0
          ? path.moveTo(point.dx, point.dy)
          : path.lineTo(point.dx, point.dy);
    }
    return path..close();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.width * 0.462;
    if (!isFront) {
      _paintLight(
        canvas,
        center,
        size.width * 0.66,
        color.withValues(alpha: isPlaying ? 0.26 : 0.14),
      );
      canvas.drawPath(
        _skin(center, radius),
        Paint()
          ..shader = RadialGradient(
            colors: [
              color.withValues(alpha: 0.05),
              shine.withValues(alpha: 0.32),
            ],
            stops: const [0.82, 1],
          ).createShader(Rect.fromCircle(center: center, radius: radius)),
      );
      return;
    }

    canvas.drawPath(
      _skin(center, radius),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = size.width * 0.012
        ..shader = SweepGradient(
          transform: GradientRotation(value * _turn),
          colors: [
            Colors.white.withValues(alpha: 0.85),
            color,
            shine,
            color.withValues(alpha: 0.4),
            Colors.white.withValues(alpha: 0.85),
          ],
        ).createShader(Rect.fromCircle(center: center, radius: radius)),
    );
    // The light of the surface on the wet skin.
    canvas..drawArc(
      Rect.fromCircle(center: center, radius: radius * 0.86),
      math.pi * 1.12,
      math.pi * 0.27,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = size.width * 0.032
        ..color = Colors.white.withValues(alpha: 0.42),
    );
    if (!isPlaying) return;
    for (var i = 0; i < 9; i++) {
      final progress = (value * (1 + i % 3) + i * 0.29) % 1;
      final angle = math.pi * (0.1 + 0.8 * ((i * 0.37) % 1));
      final start = center + Offset(math.cos(angle), math.sin(angle)) * radius;
      paintBubble(
        canvas,
        start +
            Offset(
              math.sin(_turn * progress * 2 + i) * 8,
              -size.height * 0.75 * progress,
            ),
        size.width * (0.012 + (i % 3) * 0.007),
        shine,
        math.sin(progress * math.pi) * 0.8,
      );
    }
  }

  @override
  bool shouldRepaint(_BubblePainter old) =>
      old.value != value ||
      old.isPlaying != isPlaying ||
      old.color != color ||
      old.shine != shine;
}

// -------------------------------------------------------------------- Rain

/// A city at night behind a window with rain on it.
class RainyCity extends StatelessWidget {
  const RainyCity({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return _World(
      period: const Duration(seconds: 24),
      still: _CityPainter(colors.surface, colors.primary, colors.tertiary),
      moving: (value) => _RainPainter(value, colors.primary, colors.tertiary),
    );
  }
}

/// Houses from left to right: width, height and how near they are.
Iterable<(Rect, bool)> _houses(Size size) sync* {
  for (final isNear in [false, true]) {
    final random = math.Random(isNear ? 5 : 2);
    var x = -10.0;
    while (x < size.width) {
      final width = (isNear ? 34.0 : 26.0) + random.nextDouble() * 38;
      final height =
          size.height * ((isNear ? 0.06 : 0.13) + random.nextDouble() * 0.13);
      yield (
        Rect.fromLTRB(x, size.height - height, x + width, size.height),
        isNear,
      );
      x += width + (isNear ? 3 : -2);
    }
  }
}

Iterable<Rect> _windows(Rect house) sync* {
  for (var y = house.top + 9; y < house.bottom - 6; y += 13) {
    for (var x = house.left + 7; x < house.right - 8; x += 10) {
      yield Rect.fromLTWH(x, y, 4.5, 6.5);
    }
  }
}

class _CityPainter extends CustomPainter {
  const _CityPainter(this.night, this.lamp, this.sky);

  final Color night;
  final Color lamp;
  final Color sky;

  @override
  void paint(Canvas canvas, Size size) {
    _paintSky(canvas, size, [
      Color.lerp(night, sky, 0.2)!,
      Color.lerp(night, sky, 0.1)!,
      Color.lerp(night, lamp, 0.16)!,
    ]);
    // Street lights that the wet glass turns into soft spots.
    final random = math.Random(9);
    for (var i = 0; i < 12; i++) {
      _paintLight(
        canvas,
        Offset(
          random.nextDouble() * size.width,
          size.height * (0.55 + random.nextDouble() * 0.35),
        ),
        size.shortestSide * (0.05 + random.nextDouble() * 0.09),
        (i % 3 == 0 ? sky : lamp).withValues(alpha: 0.13),
      );
    }
    final lights = math.Random(3);
    for (final (house, isNear) in _houses(size)) {
      canvas.drawRect(
        house,
        Paint()..color = Color.lerp(night, sky, isNear ? 0.05 : 0.13)!,
      );
      for (final window in _windows(house)) {
        if (lights.nextDouble() > 0.36) continue;
        canvas.drawRect(
          window,
          Paint()
            ..color = (lights.nextInt(5) == 0 ? sky : lamp).withValues(
              alpha: isNear ? 0.42 : 0.24,
            ),
        );
      }
    }
  }

  @override
  bool shouldRepaint(_CityPainter old) =>
      old.night != night || old.lamp != lamp || old.sky != sky;
}

class _RainPainter extends CustomPainter {
  const _RainPainter(this.value, this.lamp, this.sky);

  final double value;
  final Color lamp;
  final Color sky;

  @override
  void paint(Canvas canvas, Size size) {
    _paintLitWindows(canvas, size);
    _paintRain(canvas, size);
    _paintDrops(canvas, size);
  }

  /// Here and there somebody goes to bed, and somebody else gets up.
  void _paintLitWindows(Canvas canvas, Size size) {
    var i = 0;
    final random = math.Random(6);
    for (final (house, isNear) in _houses(size)) {
      if (!isNear) continue;
      final windows = _windows(house).toList();
      if (windows.isEmpty) continue;
      final window = windows[random.nextInt(windows.length)];
      final time = (value + i * 0.17) % 1;
      if (time < 0.5) {
        final glow = math.min(1, math.sin(time * _turn) * 4);
        canvas.drawRect(
          window,
          Paint()..color = lamp.withValues(alpha: 0.85 * glow),
        );
      }
      i++;
    }
  }

  void _paintRain(Canvas canvas, Size size) {
    final random = math.Random(13);
    final light = Color.lerp(sky, Colors.white, 0.5)!;
    for (var i = 0; i < 70; i++) {
      final lane = random.nextDouble();
      final offset = random.nextDouble();
      final isNear = i % 3 == 0;
      // Whole-number speeds make the loop seamless.
      final progress = (value * (isNear ? 22 : 15) + offset) % 1;
      final length = isNear ? 26.0 : 15.0;
      final y = progress * (size.height + 80) - 40;
      final x = lane * (size.width + 60) - 30 - progress * 26;
      canvas.drawLine(
        Offset(x, y),
        Offset(x - length * 0.05, y + length),
        Paint()
          ..strokeCap = StrokeCap.round
          ..strokeWidth = isNear ? 1.4 : 0.9
          ..color = light.withValues(alpha: isNear ? 0.2 : 0.12),
      );
    }
  }

  /// Drops on the glass. They wait, run down a little and wait again.
  void _paintDrops(Canvas canvas, Size size) {
    final random = math.Random(17);
    for (var i = 0; i < 16; i++) {
      final lane = random.nextDouble();
      final offset = random.nextDouble();
      final radius = 2.2 + random.nextDouble() * 2.6;
      final time = (value * (1 + i % 2) + offset) % 1;
      const stops = 5;
      final step = time * stops;
      final way =
          (step.floor() + Curves.easeInCubic.transform(step - step.floor())) /
          stops;
      final x = size.width * lane + math.sin(way * 9 + i) * 3;
      final y = size.height * (way * 1.1 - 0.05);
      final trail = 14 + 46 * (step - step.floor());
      canvas
        ..drawLine(
          Offset(x, y - trail),
          Offset(x, y),
          Paint()
            ..strokeWidth = radius * 1.1
            ..strokeCap = StrokeCap.round
            ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [sky.withValues(alpha: 0), sky.withValues(alpha: 0.2)],
            ).createShader(Rect.fromLTRB(x - 4, y - trail, x + 4, y)),
        )
        ..drawOval(
          Rect.fromCenter(
            center: Offset(x, y),
            width: radius * 1.8,
            height: radius * 2.4,
          ),
          Paint()..color = sky.withValues(alpha: 0.42),
        )
        ..drawCircle(
          Offset(x - radius * 0.3, y - radius * 0.4),
          radius * 0.35,
          Paint()..color = Colors.white.withValues(alpha: 0.75),
        );
    }
  }

  @override
  bool shouldRepaint(_RainPainter old) =>
      old.value != value || old.lamp != lamp || old.sky != sky;
}

/// The cover as a window with light in it. A cat sits in front, and a cup of
/// tea steams on the sill.
class WindowCover extends StatelessWidget {
  const WindowCover({super.key, required this.size, required this.cover});

  final double size;

  /// Must be `size * 0.86` wide and high.
  final Widget cover;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return PlayingBuilder(
      builder: (context, isPlaying) => SizedBox.square(
        dimension: size,
        child: LoopingAnimation(
          isActive: isPlaying,
          period: const Duration(seconds: 8),
          builder: (context, value, child) => CustomPaint(
            painter: _WindowLightPainter(
              colors.primary,
              isPlaying ? 0.34 + 0.05 * math.sin(value * _turn) : 0.16,
            ),
            foregroundPainter: _SillPainter(
              value,
              colors.primary,
              colors.surface,
              isPlaying: isPlaying,
            ),
            child: child,
          ),
          child: Align(
            alignment: const Alignment(0, -0.6),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(size * 0.035),
              child: cover,
            ),
          ),
        ),
      ),
    );
  }
}

class _WindowLightPainter extends CustomPainter {
  const _WindowLightPainter(this.lamp, this.strength);

  final Color lamp;
  final double strength;

  @override
  void paint(Canvas canvas, Size size) => _paintLight(
    canvas,
    size.center(Offset.zero),
    size.width * 0.78,
    lamp.withValues(alpha: strength),
  );

  @override
  bool shouldRepaint(_WindowLightPainter old) =>
      old.strength != strength || old.lamp != lamp;
}

class _SillPainter extends CustomPainter {
  const _SillPainter(
    this.value,
    this.lamp,
    this.night, {
    required this.isPlaying,
  });

  final double value;
  final Color lamp;
  final Color night;
  final bool isPlaying;

  static const _wood = Color(0xFF6B4A35);
  static const _woodLight = Color(0xFF91674A);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final pane = Rect.fromLTWH(w * 0.07, w * 0.056, w * 0.86, w * 0.86);
    canvas
      ..drawRRect(
        RRect.fromRectAndRadius(
          pane.inflate(w * 0.012),
          Radius.circular(w * 0.045),
        ),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = w * 0.032
          ..shader = const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [_woodLight, _wood],
          ).createShader(pane),
      )
      ..drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(w * 0.005, w * 0.915, w * 0.995, w * 0.975),
          Radius.circular(w * 0.015),
        ),
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [_woodLight, _wood],
          ).createShader(Rect.fromLTWH(0, w * 0.915, w, w * 0.06)),
      );
    _paintCup(canvas, w);
    paintCat(
      canvas,
      Offset(w * 0.8, w * 0.918),
      w * 0.21,
      Color.lerp(night, Colors.black, 0.45)!,
      lamp,
      tail: isPlaying ? math.sin(value * _turn * 4) : 0,
      // It blinks now and then.
      isAsleep: !isPlaying || (value * 2) % 1 < 0.035,
    );
  }

  void _paintCup(Canvas canvas, double w) {
    final cup = Rect.fromLTWH(w * 0.12, w * 0.842, w * 0.09, w * 0.074);
    canvas
      ..drawArc(
        Rect.fromCenter(
          center: cup.centerRight,
          width: w * 0.05,
          height: w * 0.042,
        ),
        -math.pi / 2,
        math.pi,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = w * 0.011
          ..color = lamp,
      )
      ..drawRRect(
        RRect.fromRectAndCorners(
          cup,
          bottomLeft: Radius.circular(w * 0.028),
          bottomRight: Radius.circular(w * 0.028),
        ),
        Paint()..color = Color.lerp(lamp, Colors.white, 0.25)!,
      );
    if (!isPlaying) return;
    for (var i = 0; i < 3; i++) {
      final progress = (value * 2 + i / 3) % 1;
      final steam = Path();
      for (var j = 0; j <= 8; j++) {
        final t = j / 8;
        final x =
            cup.left +
            cup.width * (0.25 + i * 0.25) +
            math.sin(_turn * (t * 0.9 + progress) + i) * w * 0.009 * (1 + t);
        final y = cup.top - w * (0.012 + 0.1 * t * (0.5 + progress * 0.5));
        j == 0 ? steam.moveTo(x, y) : steam.lineTo(x, y);
      }
      canvas.drawPath(
        steam,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = w * 0.009
          ..color = Colors.white.withValues(
            alpha: 0.5 * math.sin(progress * math.pi),
          ),
      );
    }
  }

  @override
  bool shouldRepaint(_SillPainter old) =>
      old.value != value ||
      old.isPlaying != isPlaying ||
      old.lamp != lamp ||
      old.night != night;
}

/// A sitting cat, [height] tall, whose paws are at [foot].
void paintCat(
  Canvas canvas,
  Offset foot,
  double height,
  Color fur,
  Color eyes, {
  double tail = 0,
  bool isAsleep = false,
}) {
  final h = height;
  final paint = Paint()..color = fur;
  canvas
    ..save()
    ..translate(foot.dx, foot.dy)
    // The tail hangs over the sill.
    ..drawPath(
      Path()
        ..moveTo(h * 0.2, -h * 0.06)
        ..cubicTo(
          h * 0.5,
          -h * 0.02,
          h * (0.46 + 0.05 * tail),
          h * 0.25,
          h * (0.4 + 0.18 * tail),
          h * 0.42,
        ),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = h * 0.1
        ..color = fur,
    );

  final shape = Path()
    ..moveTo(-h * 0.24, 0)
    ..cubicTo(-h * 0.3, -h * 0.34, -h * 0.2, -h * 0.56, 0, -h * 0.58)
    ..cubicTo(h * 0.22, -h * 0.56, h * 0.36, -h * 0.26, h * 0.28, 0)
    ..close()
    ..addOval(
      Rect.fromCenter(
        center: Offset(-h * 0.02, -h * 0.68),
        width: h * 0.46,
        height: h * 0.38,
      ),
    );
  for (final side in [-1, 1]) {
    shape
      ..moveTo(-h * 0.02 + side * h * 0.05, -h * 0.82)
      ..lineTo(-h * 0.02 + side * h * 0.19, -h * 1.0)
      ..lineTo(-h * 0.02 + side * h * 0.225, -h * 0.7)
      ..close();
  }
  canvas
    // The light of the room on its fur, as many covers are dark.
    ..drawPath(
      shape,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = h * 0.045
        ..color = eyes.withValues(alpha: 0.6),
    )
    ..drawPath(shape, paint);
  for (final side in [-1, 1]) {
    final eye = Offset(-h * 0.02 + side * h * 0.09, -h * 0.69);
    if (isAsleep) {
      canvas.drawArc(
        Rect.fromCenter(center: eye, width: h * 0.09, height: h * 0.06),
        0,
        math.pi,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = h * 0.018
          ..color = eyes,
      );
    } else {
      canvas
        ..drawOval(
          Rect.fromCenter(center: eye, width: h * 0.085, height: h * 0.1),
          Paint()..color = eyes,
        )
        ..drawOval(
          Rect.fromCenter(center: eye, width: h * 0.028, height: h * 0.085),
          Paint()..color = fur,
        );
    }
  }
  canvas
    ..drawCircle(
      Offset(-h * 0.02, -h * 0.625),
      h * 0.017,
      Paint()..color = const Color(0xFFE79AA5),
    )
    ..restore();
}

// ------------------------------------------------------------------ touches

/// Petals that fly away from where the screen was touched.
void paintPetalBurst(
  Canvas canvas,
  double value,
  Offset origin,
  Color color,
  Color shine,
) {
  final reach = Curves.easeOutCubic.transform(value);
  final petal = petalPath(1, 0.86);
  for (var i = 0; i < 10; i++) {
    final angle = i / 10 * _turn + 0.3;
    final center =
        origin +
        Offset(math.cos(angle), math.sin(angle)) * (44 + 24 * (i % 3)) * reach +
        Offset(0, 46 * value * value);
    final length = 9.0 + (i % 3) * 3;
    canvas
      ..save()
      ..translate(center.dx, center.dy)
      ..rotate(angle + value * 5 * (i.isEven ? 1 : -1))
      ..scale(length * math.cos(value * 7 + i), length)
      ..drawPath(
        petal,
        Paint()
          ..color = Color.lerp(
            i % 3 == 0 ? shine : color,
            Colors.white,
            0.25,
          )!.withValues(alpha: 1 - value),
      )
      ..restore();
  }
}

/// Bubbles that rise from where the screen was touched.
void paintBubbleBurst(
  Canvas canvas,
  double value,
  Offset origin,
  Color color,
  Color shine,
) {
  for (var i = 0; i < 9; i++) {
    final spread = (i - 4) * 9.0;
    paintBubble(
      canvas,
      origin +
          Offset(
            spread * Curves.easeOut.transform(value) +
                math.sin(value * 9 + i) * 5,
            -(60 + 26 * (i % 4)) * Curves.easeOutQuad.transform(value),
          ),
      3.0 + (i % 3) * 2.6,
      i.isEven ? shine : color,
      (1 - value) * 1.0,
    );
  }
}

/// Rings, as when a drop falls into a puddle.
void paintRipples(
  Canvas canvas,
  double value,
  Offset origin,
  Color color,
  Color shine,
) {
  for (var i = 0; i < 3; i++) {
    final time = ((value - i * 0.16) / 0.68).clamp(0.0, 1.0);
    if (time == 0 || time == 1) continue;
    final reach = 74 * Curves.easeOut.transform(time);
    canvas.drawOval(
      Rect.fromCenter(center: origin, width: reach * 2, height: reach * 1.1),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4 * (1 - time) + 0.6
        ..color = (i == 1 ? color : shine).withValues(alpha: (1 - time) * 0.85),
    );
  }
  for (var i = 0; i < 5; i++) {
    final angle = -math.pi / 2 + (i - 2) * 0.42;
    final jump = math.sin(math.min(1, value * 1.7) * math.pi);
    if (jump <= 0) break;
    canvas.drawCircle(
      origin +
          Offset(math.cos(angle) * 40 * value * 1.4, -26 * jump - (i % 2) * 8),
      2.2,
      Paint()..color = shine.withValues(alpha: jump * 0.9),
    );
  }
}
