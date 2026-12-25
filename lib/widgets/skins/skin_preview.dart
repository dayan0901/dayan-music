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
import 'package:musify/theme/palettes.dart';
import 'package:musify/theme/skins.dart';
import 'package:musify/widgets/skins/nimi_decor.dart';
import 'package:musify/widgets/skins/worlds.dart';

/// A tiny drawing of the player in the given look and colours.
class SkinPreview extends StatelessWidget {
  const SkinPreview({super.key, required this.skin, required this.palette});

  final AppSkin skin;
  final AppPalette palette;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.infinite,
    painter: _SkinPreviewPainter(skin, palette),
  );
}

class _SkinPreviewPainter extends CustomPainter {
  const _SkinPreviewPainter(this.skin, this.palette);

  final AppSkin skin;
  final AppPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final bounds = Offset.zero & size;
    final accent = Paint()..color = palette.accent;
    final art = Rect.fromCenter(
      center: Offset(w / 2, h * 0.36),
      width: math.min(w * 0.66, h * 0.52),
      height: math.min(w * 0.66, h * 0.52),
    );
    final cover = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [palette.highlight, palette.accent, palette.deep],
      ).createShader(art);

    canvas.drawRect(bounds, Paint()..color = palette.background);

    void glow(Offset center, Color color) => canvas.drawRect(
      bounds,
      Paint()
        ..shader = RadialGradient(
          colors: [color.withValues(alpha: 0.5), color.withValues(alpha: 0)],
        ).createShader(Rect.fromCircle(center: center, radius: w * 0.8)),
    );

    RRect round(Rect rect, double radius) =>
        RRect.fromRectAndRadius(rect, Radius.circular(radius));

    switch (skin) {
      case AppSkin.dayan:
        canvas.drawRRect(round(art, 10), cover);
      case AppSkin.sakura:
        glow(Offset(w, 0), palette.accent);
        for (final (x, y, r) in [
          (0.96, 0.05, 0.1),
          (0.78, 0.04, 0.07),
          (0.93, 0.19, 0.06),
          (0.62, 0.08, 0.05),
        ]) {
          paintBlossom(
            canvas,
            Offset(w * x, h * y),
            w * r,
            palette.accent.withValues(alpha: 0.75),
            const Color(0xFFFFE7A3),
            turn: x * 9,
          );
        }
        paintBlossom(
          canvas,
          art.center,
          art.width * 0.58,
          palette.accent,
          palette.accent,
        );
        paintBlossom(
          canvas,
          art.center,
          art.width * 0.54,
          Color.lerp(palette.accent, Colors.white, 0.4)!,
          palette.accent,
          turn: math.pi / 5,
        );
        canvas.drawCircle(art.center, art.width * 0.31, cover);
      case AppSkin.ocean:
        canvas.drawRect(
          bounds,
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Color.lerp(palette.background, palette.highlight, 0.45)!,
                palette.background,
              ],
            ).createShader(bounds),
        );
        canvas.drawCircle(art.center, art.width * 0.44, cover);
        paintBubble(
          canvas,
          art.center,
          art.width * 0.5,
          palette.highlight,
          0.9,
        );
        for (final (x, y, r) in [
          (0.12, 0.3, 4.0),
          (0.2, 0.56, 6.0),
          (0.88, 0.16, 5.0),
          (0.84, 0.62, 3.5),
          (0.08, 0.78, 3.0),
        ]) {
          paintBubble(canvas, Offset(w * x, h * y), r, palette.highlight, 0.9);
        }
      case AppSkin.rain:
        glow(art.center, palette.accent);
        final drops = math.Random(4);
        for (var i = 0; i < 26; i++) {
          final x = drops.nextDouble() * w;
          final y = drops.nextDouble() * h * 0.8;
          canvas.drawLine(
            Offset(x, y),
            Offset(x - 1, y + 9),
            Paint()..color = palette.highlight.withValues(alpha: 0.4),
          );
        }
        canvas
          ..drawRRect(
            round(art.inflate(4), 8),
            Paint()..color = const Color(0xFF91674A),
          )
          ..drawRRect(round(art, 5), cover)
          ..drawRRect(
            round(
              Rect.fromLTWH(art.left - 9, art.bottom, art.width + 18, 7),
              3,
            ),
            Paint()..color = const Color(0xFF6B4A35),
          );
        paintCat(
          canvas,
          Offset(art.right - art.width * 0.2, art.bottom + 1),
          art.height * 0.34,
          const Color(0xFF05070D),
          palette.accent,
        );
      case AppSkin.vinyl:
        final radius = art.width / 2;
        canvas
          ..drawCircle(
            art.center,
            radius,
            Paint()..color = const Color(0xFF1A1A1A),
          )
          ..drawCircle(
            art.center,
            radius,
            Paint()
              ..style = PaintingStyle.stroke
              ..color = Colors.white30,
          );
        for (final scale in [0.88, 0.76, 0.64, 0.54]) {
          canvas.drawCircle(
            art.center,
            radius * scale,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 0.7
              ..color = Colors.white24,
          );
        }
        canvas
          ..drawCircle(art.center, radius * 0.42, cover)
          ..drawCircle(
            art.center,
            radius * 0.06,
            Paint()..color = palette.background,
          )
          ..drawLine(
            art.topRight,
            art.center + Offset(radius * 0.62, radius * 0.45),
            Paint()
              ..color = Colors.white70
              ..strokeWidth = 2.5
              ..strokeCap = StrokeCap.round,
          );
      case AppSkin.neon:
        glow(Offset.zero, palette.accent);
        canvas
          ..drawRRect(
            round(art, 9),
            Paint()
              ..color = palette.accent
              ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12),
          )
          ..drawRRect(round(art, 9), Paint()..color = palette.card)
          ..drawRRect(
            round(art, 9),
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2
              ..color = palette.accent,
          );
        const levels = [0.35, 0.7, 0.5, 0.9, 0.6, 0.8, 0.4, 0.65];
        final step = art.width * 0.8 / levels.length;
        for (final (i, level) in levels.indexed) {
          canvas.drawRect(
            Rect.fromLTRB(
              art.left + art.width * 0.1 + step * i,
              art.bottom - 8 - art.height * 0.55 * level,
              art.left + art.width * 0.1 + step * (i + 0.6),
              art.bottom - 8,
            ),
            Paint()..color = palette.highlight,
          );
        }
      case AppSkin.cassette:
        final tape = Rect.fromCenter(
          center: art.center,
          width: w * 0.78,
          height: w * 0.5,
        );
        final label = Rect.fromLTRB(
          tape.left + tape.width * 0.07,
          tape.top + tape.height * 0.1,
          tape.right - tape.width * 0.07,
          tape.top + tape.height * 0.74,
        );
        canvas
          ..drawRRect(round(tape, 5), Paint()..color = const Color(0xFF4A423B))
          ..drawRRect(round(label, 3), Paint()..color = const Color(0xFFF1E3C6))
          ..drawRect(
            Rect.fromLTWH(
              label.left,
              label.top + label.height * 0.42,
              label.width,
              label.height * 0.42,
            ),
            accent,
          );
        for (final x in [0.33, 0.67]) {
          final center = Offset(
            tape.left + tape.width * x,
            label.top + label.height * 0.63,
          );
          canvas
            ..drawCircle(
              center,
              tape.width * 0.09,
              Paint()..color = const Color(0xFF171310),
            )
            ..drawCircle(
              center,
              tape.width * 0.045,
              Paint()..color = const Color(0xFFF1E3C6),
            );
        }
      case AppSkin.aurora:
        glow(Offset(w * 0.15, h * 0.45), palette.accent);
        glow(Offset(w * 0.85, h * 0.15), palette.highlight);
        canvas
          ..drawRRect(
            round(art.inflate(4), 18),
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 3
              ..shader = SweepGradient(
                colors: [palette.accent, palette.highlight, palette.accent],
              ).createShader(art),
          )
          ..drawRRect(round(art, 15), cover);
      case AppSkin.dusk:
        canvas.drawRect(
          bounds,
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Color.lerp(palette.background, palette.highlight, 0.45)!,
                Color.lerp(palette.background, palette.accent, 0.4)!,
                palette.background,
              ],
            ).createShader(bounds),
        );
        canvas
          ..save()
          ..clipPath(Path()..addOval(art))
          ..drawRect(art, cover);
        for (var i = 0; i < 4; i++) {
          canvas.drawRect(
            Rect.fromLTWH(
              art.left,
              art.top + art.height * (0.66 + i * 0.09),
              art.width,
              1.5 + i,
            ),
            Paint()
              ..color = Color.lerp(palette.background, palette.accent, 0.3)!,
          );
        }
        canvas.restore();
      case AppSkin.galaxy:
        final stars = math.Random(3);
        for (var i = 0; i < 34; i++) {
          canvas.drawCircle(
            Offset(stars.nextDouble() * w, stars.nextDouble() * h),
            0.5 + stars.nextDouble(),
            Paint()..color = Colors.white70,
          );
        }
        final planet = Rect.fromCenter(
          center: art.center,
          width: art.width * 0.74,
          height: art.height * 0.74,
        );
        void ring(double start, double alpha) => canvas
          ..save()
          ..translate(art.center.dx, art.center.dy)
          ..rotate(-0.36)
          ..drawArc(
            Rect.fromCenter(
              center: Offset.zero,
              width: art.width * 1.1,
              height: art.height * 0.32,
            ),
            start,
            math.pi,
            false,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 3
              ..color = palette.accent.withValues(alpha: alpha),
          )
          ..restore();
        ring(math.pi, 0.5);
        canvas.drawOval(planet, cover);
        ring(0, 1);
      case AppSkin.pop:
        for (var row = 0; row < 7; row++) {
          for (var column = 0; column < 9; column++) {
            canvas.drawCircle(
              Offset(w - column * 9.0, row * 9.0),
              math.max(0, 3.4 - (row + column) * 0.36),
              Paint()..color = palette.accent.withValues(alpha: 0.5),
            );
          }
        }
        canvas
          ..save()
          ..translate(art.center.dx, art.center.dy)
          ..rotate(-0.07);
        final sticker = Rect.fromCenter(
          center: Offset.zero,
          width: art.width * 0.86,
          height: art.height * 0.86,
        );
        canvas
          ..drawRRect(round(sticker.shift(const Offset(5, 5)), 6), accent)
          ..drawRRect(round(sticker, 6), Paint()..color = Colors.white)
          ..drawRect(
            sticker.deflate(5),
            Paint()
              ..shader = LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [palette.highlight, palette.deep],
              ).createShader(sticker),
          )
          ..restore();
      case AppSkin.nimi:
        glow(Offset.zero, palette.accent);
        glow(Offset(w, h * 0.8), palette.highlight);
        final frame = Paint()..color = palette.accent;
        const dots = 7;
        for (var i = 0; i < dots; i++) {
          final t = (i + 0.5) / dots;
          for (final point in [
            Offset(art.left + art.width * t, art.top),
            Offset(art.left + art.width * t, art.bottom),
            Offset(art.left, art.top + art.height * t),
            Offset(art.right, art.top + art.height * t),
          ]) {
            canvas.drawCircle(point, art.width * 0.075, frame);
          }
        }
        canvas
          ..drawRRect(round(art, 10), frame)
          ..drawRRect(round(art.deflate(art.width * 0.05), 9), cover);
        for (final (x, y, r) in [
          (0.1, 0.12, 6.0),
          (0.9, 0.2, 5.0),
          (0.08, 0.6, 5.0),
          (0.92, 0.66, 7.0),
        ]) {
          canvas.drawPath(
            heartPath(Rect.fromCircle(center: Offset(w * x, h * y), radius: r)),
            Paint()..color = palette.highlight.withValues(alpha: 0.75),
          );
        }
        canvas
          ..save()
          ..translate(
            art.center.dx - art.width * 0.24,
            art.top - art.width * 0.16,
          );
        paintBow(
          canvas,
          Size(art.width * 0.48, art.width * 0.35),
          palette.accent,
          palette.highlight,
        );
        canvas.restore();
      case AppSkin.minimal:
        final left = w * 0.14;
        canvas.drawRect(
          Rect.fromLTWH(left, h * 0.2, w * 0.24, w * 0.24),
          cover,
        );
        for (final (y, width) in [(0.46, 0.66), (0.54, 0.44)]) {
          canvas.drawRect(
            Rect.fromLTWH(left, h * y, w * width, h * 0.05),
            Paint()..color = Colors.white,
          );
        }
    }

    // Progress line and play button.
    final line = h * 0.75;
    final stroke = Paint()
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round;
    canvas
      ..drawLine(
        Offset(w * 0.14, line),
        Offset(w * 0.86, line),
        stroke..color = Colors.white24,
      )
      ..drawLine(
        Offset(w * 0.14, line),
        Offset(w * 0.5, line),
        stroke..color = palette.accent,
      );

    final button = Offset(w / 2, h * 0.87);
    final r = h * 0.065;
    final buttonRect = Rect.fromCircle(center: button, radius: r);
    var icon = palette.onAccent;
    switch (skin) {
      case AppSkin.neon:
        canvas.drawCircle(
          button,
          r,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2
            ..color = palette.accent,
        );
        icon = palette.accent;
      case AppSkin.minimal:
        icon = Colors.white;
      case AppSkin.cassette:
        canvas.drawRRect(
          round(
            Rect.fromCenter(center: button, width: r * 3, height: r * 1.8),
            3,
          ),
          accent,
        );
      case AppSkin.sakura:
        canvas.drawPath(
          const BlossomBorder().getOuterPath(buttonRect.inflate(r * 0.2)),
          accent,
        );
      case AppSkin.nimi:
        canvas.drawPath(heartPath(buttonRect.inflate(r * 0.3)), accent);
      case AppSkin.pop:
        canvas
          ..drawRRect(
            round(buttonRect.shift(const Offset(3, 3)), 6),
            Paint()..color = palette.highlight,
          )
          ..drawRRect(round(buttonRect, 6), accent);
      case AppSkin.dayan ||
          AppSkin.ocean ||
          AppSkin.rain ||
          AppSkin.vinyl ||
          AppSkin.aurora ||
          AppSkin.dusk ||
          AppSkin.galaxy:
        canvas.drawOval(buttonRect, accent);
    }
    canvas.drawPath(
      Path()
        ..moveTo(button.dx - r * 0.3, button.dy - r * 0.45)
        ..lineTo(button.dx + r * 0.5, button.dy)
        ..lineTo(button.dx - r * 0.3, button.dy + r * 0.45)
        ..close(),
      Paint()..color = icon,
    );
  }

  @override
  bool shouldRepaint(_SkinPreviewPainter old) =>
      old.skin != skin || old.palette != palette;
}

/// The colours of a palette as background, card, accent and highlight.
class PalettePreview extends StatelessWidget {
  const PalettePreview({super.key, required this.palette, this.icon});

  final AppPalette palette;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: palette.background,
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(9),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [palette.cardHigh, palette.card],
            ),
          ),
          child: Center(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: palette.accent,
                  ),
                  child: icon == null
                      ? null
                      : Icon(icon, size: 17, color: palette.onAccent),
                ),
                const SizedBox(width: 6),
                Container(
                  width: 15,
                  height: 15,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: palette.highlight,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
