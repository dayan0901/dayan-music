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

/// Two soft lights that wander slowly and flow into each other.
///
/// They are drawn as wide gradients instead of blurred, which looks the same
/// and is much lighter for the phone.
class MovingGlow extends StatelessWidget {
  const MovingGlow({super.key, this.strength = 1, this.colors});

  final double strength;

  /// Taken from the theme when not given.
  final List<Color>? colors;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final lights = colors ?? [scheme.primary, scheme.tertiary];

    return IgnorePointer(
      child: LoopingAnimation(
        isActive: true,
        period: const Duration(seconds: 24),
        builder: (context, value, _) => CustomPaint(
          size: Size.infinite,
          painter: _GlowPainter(value, lights, strength),
        ),
      ),
    );
  }
}

class _GlowPainter extends CustomPainter {
  const _GlowPainter(this.value, this.colors, this.strength);

  final double value;
  final List<Color> colors;
  final double strength;

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    final turn = value * 2 * math.pi;

    void light(double x, double y, double radius, Color color, double alpha) {
      final center = Offset(size.width * x, size.height * y);
      canvas.drawRect(
        bounds,
        Paint()
          ..shader =
              RadialGradient(
                colors: [
                  color.withValues(alpha: alpha * strength),
                  color.withValues(alpha: alpha * 0.45 * strength),
                  color.withValues(alpha: 0),
                ],
                stops: const [0, 0.45, 1],
              ).createShader(
                Rect.fromCircle(
                  center: center,
                  radius: size.longestSide * radius,
                ),
              ),
      );
    }

    // Whole-number speeds make the loop seamless.
    light(
      0.28 + 0.2 * math.sin(turn),
      0.4 + 0.12 * math.cos(turn * 2),
      0.42,
      colors.first,
      0.42,
    );
    light(
      0.66 + 0.18 * math.cos(turn),
      0.24 + 0.1 * math.sin(turn * 2 + 1),
      0.38,
      colors.last,
      0.4,
    );
  }

  @override
  bool shouldRepaint(_GlowPainter old) =>
      old.value != value ||
      old.strength != strength ||
      old.colors.first != colors.first ||
      old.colors.last != colors.last;
}
