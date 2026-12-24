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

// ------------------------------------------------------------------ Aurora

/// A cover with a ring of light that travels around it while music plays.
class AuroraFrame extends StatelessWidget {
  const AuroraFrame({super.key, required this.size, required this.cover});

  final double size;

  /// Must be `size - 20` wide and high.
  final Widget cover;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return PlayingBuilder(
      builder: (context, isPlaying) => SizedBox.square(
        dimension: size,
        child: LoopingAnimation(
          isActive: isPlaying,
          period: const Duration(seconds: 7),
          builder: (context, value, child) => CustomPaint(
            painter: _HaloPainter(
              value,
              colors.primary,
              colors.tertiary,
              isPlaying ? 1 : 0.45,
            ),
            child: child,
          ),
          child: Center(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(38),
              child: cover,
            ),
          ),
        ),
      ),
    );
  }
}

class _HaloPainter extends CustomPainter {
  const _HaloPainter(this.value, this.color, this.shine, this.strength);

  final double value;
  final Color color;
  final Color shine;
  final double strength;

  @override
  void paint(Canvas canvas, Size size) {
    final frame = RRect.fromRectAndRadius(
      (Offset.zero & size).deflate(7),
      const Radius.circular(42),
    );
    final light = SweepGradient(
      transform: GradientRotation(value * 2 * math.pi),
      colors: [
        color,
        shine,
        color.withValues(alpha: 0.15),
        shine.withValues(alpha: 0.6),
        color,
      ],
    ).createShader(Offset.zero & size);

    // Wide and faint below, thin and bright above, instead of a real blur.
    for (final (width, alpha) in [(26.0, 0.1), (16.0, 0.16), (6.0, 0.9)]) {
      canvas.drawRRect(
        frame,
        Paint()
          ..shader = light
          ..colorFilter = ColorFilter.mode(
            Colors.white.withValues(alpha: alpha * strength),
            BlendMode.modulate,
          )
          ..style = PaintingStyle.stroke
          ..strokeWidth = width,
      );
    }
  }

  @override
  bool shouldRepaint(_HaloPainter old) =>
      old.value != value || old.strength != strength || old.color != color;
}

// -------------------------------------------------------------------- Dusk

/// An evening sky over dark hills. The sun floats slowly up and down.
class DuskSky extends StatelessWidget {
  const DuskSky({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return IgnorePointer(
      child: LoopingAnimation(
        isActive: true,
        period: const Duration(seconds: 30),
        builder: (context, value, _) => CustomPaint(
          size: Size.infinite,
          painter: _DuskPainter(
            value,
            colors.surface,
            colors.primary,
            colors.tertiary,
          ),
        ),
      ),
    );
  }
}

class _DuskPainter extends CustomPainter {
  const _DuskPainter(this.value, this.night, this.sun, this.sky);

  final double value;
  final Color night;
  final Color sun;
  final Color sky;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final wave = math.sin(value * 2 * math.pi);
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color.lerp(night, sky, 0.34)!,
            Color.lerp(night, sun, 0.3)!,
            night,
          ],
          stops: const [0, 0.42, 0.8],
        ).createShader(Offset.zero & size),
    );

    final center = Offset(w * 0.8, h * (0.17 + 0.012 * wave));
    canvas.drawCircle(
      center,
      w * 0.42,
      Paint()
        ..shader = RadialGradient(
          colors: [sun.withValues(alpha: 0.34), sun.withValues(alpha: 0)],
        ).createShader(Rect.fromCircle(center: center, radius: w * 0.42)),
    );

    // Far hills move less than near ones, like from a moving train.
    for (final (level, height, shift, amount) in [
      (0.74, 0.035, 0.03, 0.2),
      (0.82, 0.045, -0.06, 0.1),
      (0.91, 0.05, 0.1, 0.0),
    ]) {
      final hills = Path()..moveTo(0, h);
      for (var i = 0; i <= 24; i++) {
        final x = i / 24;
        final y =
            math.sin((x * 1.6 + level * 9 + shift * wave) * math.pi) * height +
            math.sin((x * 3.4 + level * 5) * math.pi) * height * 0.35;
        hills.lineTo(x * w, (level + y) * h);
      }
      canvas.drawPath(
        hills
          ..lineTo(w, h)
          ..close(),
        Paint()..color = Color.lerp(night, sun, amount)!,
      );
    }
  }

  @override
  bool shouldRepaint(_DuskPainter old) =>
      old.value != value || old.sun != sun || old.night != night;
}

/// The cover as a setting sun, cut into stripes towards the horizon.
class SunCover extends StatelessWidget {
  const SunCover({super.key, required this.size, required this.cover});

  final double size;

  /// Must be `size` wide and high.
  final Widget cover;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return PlayingBuilder(
      builder: (context, isPlaying) => LoopingAnimation(
        isActive: isPlaying,
        period: const Duration(seconds: 5),
        builder: (context, value, child) => Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            boxShadow: [
              BoxShadow(
                color: colors.primary.withValues(
                  alpha: 0.3 + 0.12 * math.sin(value * 2 * math.pi),
                ),
                blurRadius: 60,
                spreadRadius: 4,
              ),
            ],
          ),
          child: child,
        ),
        child: ClipPath(clipper: const _SunClipper(), child: cover),
      ),
    );
  }
}

class _SunClipper extends CustomClipper<Path> {
  const _SunClipper();

  @override
  Path getClip(Size size) {
    final gaps = Path();
    for (var i = 0; i < 5; i++) {
      gaps.addRect(
        Rect.fromLTWH(
          0,
          size.height * (0.66 + i * 0.07),
          size.width,
          size.height * (0.006 + i * 0.006),
        ),
      );
    }
    return Path.combine(
      PathOperation.difference,
      Path()..addOval(Offset.zero & size),
      gaps,
    );
  }

  @override
  bool shouldReclip(_SunClipper old) => false;
}

// ------------------------------------------------------------------ Galaxy

/// Twinkling stars, and a shooting star now and then.
class StarrySky extends StatelessWidget {
  const StarrySky({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return IgnorePointer(
      child: LoopingAnimation(
        isActive: true,
        period: const Duration(seconds: 20),
        builder: (context, value, _) => CustomPaint(
          size: Size.infinite,
          painter: _StarPainter(value, colors.primary, colors.tertiary),
        ),
      ),
    );
  }
}

class _StarPainter extends CustomPainter {
  const _StarPainter(this.value, this.color, this.shine);

  final double value;
  final Color color;
  final Color shine;

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    final mist = Offset(size.width * 0.15, size.height * 0.3);
    canvas.drawRect(
      bounds,
      Paint()
        ..shader =
            RadialGradient(
              colors: [
                color.withValues(alpha: 0.24),
                shine.withValues(alpha: 0.08),
                color.withValues(alpha: 0),
              ],
            ).createShader(
              Rect.fromCircle(center: mist, radius: size.longestSide * 0.62),
            ),
    );

    final random = math.Random(11);
    final paint = Paint();
    for (var i = 0; i < 90; i++) {
      final position = Offset(
        random.nextDouble() * size.width,
        random.nextDouble() * size.height,
      );
      final phase = random.nextDouble();
      final twinkle =
          0.5 + 0.5 * math.sin(2 * math.pi * (value * (3 + i % 5) + phase));
      final radius = 0.5 + random.nextDouble() * 1.3;
      paint.color = (i % 7 == 0 ? shine : Colors.white).withValues(
        alpha: 0.16 + 0.5 * twinkle * (i % 3 == 0 ? 1 : 0.5),
      );
      canvas.drawCircle(position, radius, paint);
    }

    // One in the first, one in the second half of the loop.
    final half = (value * 2) % 1;
    if (half < 0.08) {
      final progress = half / 0.08;
      final isFirst = value < 0.5;
      final start = Offset(
        size.width * (isFirst ? 0.95 : 0.6),
        size.height * (isFirst ? 0.08 : 0.2),
      );
      final head =
          start + Offset(-size.width * 0.75, size.height * 0.22) * progress;
      final tail = head + Offset(size.width * 0.16, -size.height * 0.047);
      canvas.drawLine(
        head,
        tail,
        Paint()
          ..strokeWidth = 2
          ..strokeCap = StrokeCap.round
          ..shader = LinearGradient(
            colors: [
              Colors.white.withValues(alpha: math.sin(progress * math.pi)),
              Colors.white.withValues(alpha: 0),
            ],
          ).createShader(Rect.fromPoints(head, tail)),
      );
    }
  }

  @override
  bool shouldRepaint(_StarPainter old) =>
      old.value != value || old.color != color || old.shine != shine;
}

/// The cover as a planet with rings and a moon that circles it.
class PlanetCover extends StatelessWidget {
  const PlanetCover({super.key, required this.size, required this.cover});

  final double size;

  /// Must be `size * 0.72` wide and high.
  final Widget cover;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return PlayingBuilder(
      builder: (context, isPlaying) => SizedBox.square(
        dimension: size,
        child: LoopingAnimation(
          isActive: isPlaying,
          period: const Duration(seconds: 9),
          builder: (context, value, child) => CustomPaint(
            painter: _OrbitPainter(
              value,
              colors.primary,
              colors.tertiary,
              isFront: false,
            ),
            foregroundPainter: _OrbitPainter(
              value,
              colors.primary,
              colors.tertiary,
              isFront: true,
            ),
            child: child,
          ),
          child: Center(child: ClipOval(child: cover)),
        ),
      ),
    );
  }
}

class _OrbitPainter extends CustomPainter {
  const _OrbitPainter(
    this.value,
    this.color,
    this.shine, {
    required this.isFront,
  });

  final double value;
  final Color color;
  final Color shine;

  /// The near half of the ring passes in front of the planet.
  final bool isFront;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..save()
      ..translate(size.width / 2, size.height / 2)
      ..rotate(-0.36);
    final start = isFront ? 0.0 : math.pi;
    for (final (scale, width, tone) in [
      (1.0, 5.0, color),
      (0.9, 2.0, shine),
      (1.09, 1.5, shine),
    ]) {
      canvas.drawArc(
        Rect.fromCenter(
          center: Offset.zero,
          width: size.width * 0.98 * scale,
          height: size.height * 0.27 * scale,
        ),
        start,
        math.pi,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = width
          ..color = tone.withValues(alpha: isFront ? 0.85 : 0.4),
      );
    }

    final angle = value * 2 * math.pi;
    if ((math.sin(angle) >= 0) == isFront) {
      final moon = Offset(
        math.cos(angle) * size.width * 0.49,
        math.sin(angle) * size.height * 0.135,
      );
      canvas
        ..drawCircle(moon, 15, Paint()..color = shine.withValues(alpha: 0.25))
        ..drawCircle(
          moon,
          7 + 2 * math.sin(angle),
          Paint()..color = Color.lerp(shine, Colors.white, 0.5)!,
        );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_OrbitPainter old) =>
      old.value != value || old.color != color || old.shine != shine;
}

// --------------------------------------------------------------------- Pop

/// Printed dots that grow towards a corner, as in old comics.
class ComicDots extends StatelessWidget {
  const ComicDots({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size.infinite,
          painter: _DotPainter(colors.primary, colors.tertiary),
        ),
      ),
    );
  }
}

class _DotPainter extends CustomPainter {
  const _DotPainter(this.color, this.shine);

  final Color color;
  final Color shine;

  @override
  void paint(Canvas canvas, Size size) {
    const gap = 18.0;
    final reach = size.width * 1.05;
    for (final (corner, tone) in [
      (Offset(size.width, 0), color),
      (Offset(0, size.height), shine),
    ]) {
      final paint = Paint()..color = tone.withValues(alpha: 0.3);
      for (var row = 0; row * gap < size.height + gap; row++) {
        for (var column = 0; column * gap < size.width + gap; column++) {
          final dot = Offset(
            column * gap + (row.isOdd ? gap / 2 : 0),
            row * gap,
          );
          final distance = (dot - corner).distance;
          if (distance < reach) {
            canvas.drawCircle(dot, 6.2 * (1 - distance / reach), paint);
          }
        }
      }
    }
  }

  @override
  bool shouldRepaint(_DotPainter old) =>
      old.color != color || old.shine != shine;
}

/// The cover as a tilted sticker on a burst that turns while music plays.
class StickerCover extends StatelessWidget {
  const StickerCover({super.key, required this.size, required this.cover});

  final double size;

  /// Must be `size * 0.74` wide and high.
  final Widget cover;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return PlayingBuilder(
      builder: (context, isPlaying) => SizedBox.square(
        dimension: size,
        child: Stack(
          alignment: Alignment.center,
          children: [
            LoopingAnimation(
              isActive: isPlaying,
              period: const Duration(seconds: 24),
              builder: (context, value, _) => Transform.rotate(
                angle: value * 2 * math.pi,
                child: CustomPaint(
                  size: Size.square(size),
                  painter: _BurstPainter(colors.tertiary),
                ),
              ),
            ),
            LoopingAnimation(
              isActive: isPlaying,
              period: const Duration(milliseconds: 2400),
              builder: (context, value, child) => Transform.rotate(
                angle: -0.06 + math.sin(value * 2 * math.pi) * 0.025,
                child: child,
              ),
              child: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  boxShadow: [
                    BoxShadow(
                      color: colors.primary,
                      offset: const Offset(9, 9),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: cover,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BurstPainter extends CustomPainter {
  const _BurstPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    const points = 18;
    final path = Path();
    for (var i = 0; i < points * 2; i++) {
      final radius = size.width / 2 * (i.isEven ? 1 : 0.84);
      final angle = i * math.pi / points;
      final point = center + Offset(math.cos(angle), math.sin(angle)) * radius;
      if (i == 0) {
        path.moveTo(point.dx, point.dy);
      } else {
        path.lineTo(point.dx, point.dy);
      }
    }
    canvas.drawPath(path..close(), Paint()..color = color);
  }

  @override
  bool shouldRepaint(_BurstPainter old) => old.color != color;
}
