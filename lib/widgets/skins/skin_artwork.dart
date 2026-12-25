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

import 'package:audio_service/audio_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/main.dart';
import 'package:musify/models/position_data.dart';
import 'package:musify/theme/skins.dart';
import 'package:musify/widgets/now_playing/song_opinion_buttons.dart';
import 'package:musify/widgets/skins/nimi_decor.dart';
import 'package:musify/widgets/skins/playing_builder.dart';
import 'package:musify/widgets/skins/scenes.dart';
import 'package:musify/widgets/skins/worlds.dart';
import 'package:musify/widgets/song_artwork.dart';

/// The big artwork of the player, drawn in the style of [skin].
class SkinArtwork extends StatelessWidget {
  const SkinArtwork({
    super.key,
    required this.skin,
    required this.metadata,
    required this.size,
  });

  final AppSkin skin;
  final MediaItem metadata;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    Widget cover(double size, double radius) => SongArtworkWidget(
      metadata: metadata,
      size: size,
      errorWidgetIconSize: size / 7,
      borderRadius: radius,
    );

    switch (skin) {
      case AppSkin.dayan:
        return ClipRRect(
          borderRadius: BorderRadius.circular(24),
          child: cover(size, 24),
        );
      case AppSkin.sakura:
        return BlossomCover(size: size, cover: cover(size * 0.66, 0));
      case AppSkin.ocean:
        return BubbleCover(size: size, cover: cover(size * 0.84, 0));
      case AppSkin.rain:
        return WindowCover(size: size, cover: cover(size * 0.86, size * 0.035));
      case AppSkin.neon:
        return PlayingBuilder(
          builder: (context, isPlaying) => AnimatedContainer(
            duration: const Duration(milliseconds: 500),
            width: size,
            height: size,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: colors.primary, width: 2),
              boxShadow: [
                for (final (color, blur) in [
                  (colors.primary, 34.0),
                  (colors.tertiary, 60.0),
                ])
                  BoxShadow(
                    color: color.withValues(alpha: isPlaying ? 0.5 : 0.18),
                    blurRadius: blur,
                  ),
              ],
            ),
            child: Stack(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(18),
                  child: cover(size - 4, 18),
                ),
                Positioned(
                  left: 14,
                  right: 14,
                  bottom: 12,
                  child: MusicBars(
                    color: colors.tertiary.withValues(alpha: 0.9),
                    size: Size(size - 32, size * 0.16),
                    bars: 26,
                    isActive: isPlaying,
                  ),
                ),
              ],
            ),
          ),
        );
      case AppSkin.vinyl:
        return VinylRecord(size: size, label: cover(size * 0.42, 0));
      case AppSkin.cassette:
        return CassetteTape(
          width: size * 1.08,
          title: metadata.title,
          artist: metadata.artist ?? '',
          cover: cover(size * 0.17, 2),
        );
      case AppSkin.nimi:
        return NimiFrame(size: size, cover: cover(size * 0.8, size * 0.09));
      case AppSkin.aurora:
        return AuroraFrame(size: size, cover: cover(size - 20, 38));
      case AppSkin.dusk:
        return SunCover(size: size, cover: cover(size, 0));
      case AppSkin.galaxy:
        return PlanetCover(size: size, cover: cover(size * 0.72, 0));
      case AppSkin.pop:
        return StickerCover(size: size, cover: cover(size * 0.74, 8));
      case AppSkin.minimal:
        return SizedBox(
          width: size,
          height: size,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.end,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              cover(size * 0.34, 2),
              const SizedBox(height: 24),
              Flexible(
                child: Text(
                  metadata.title,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.onSurface,
                    fontSize: size * 0.13,
                    height: 1.05,
                    letterSpacing: -1,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      metadata.artist ?? '',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.onSurfaceVariant,
                        fontSize: 18,
                      ),
                    ),
                  ),
                  SongOpinionButtons(metadata: metadata),
                ],
              ),
            ],
          ),
        );
    }
  }
}

/// A record that turns while music plays, with the cover as its label.
class VinylRecord extends StatelessWidget {
  const VinylRecord({
    super.key,
    required this.size,
    required this.label,
    this.showArm = true,
  });

  final double size;
  final Widget label;
  final bool showArm;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return PlayingBuilder(
      builder: (context, isPlaying) => SizedBox.square(
        dimension: size,
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.center,
          children: [
            // The reflection stays still while the record turns below it.
            CustomPaint(
              size: Size.square(size),
              painter: const _RecordPainter(),
            ),
            LoopingAnimation(
              isActive: isPlaying,
              // 33 1/3 turns a minute.
              period: const Duration(milliseconds: 1800),
              builder: (context, value, child) =>
                  Transform.rotate(angle: value * 2 * math.pi, child: child),
              child: ClipOval(child: label),
            ),
            Container(
              width: size * 0.035,
              height: size * 0.035,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: colors.surface,
                border: Border.all(color: Colors.white38, width: size * 0.004),
              ),
            ),
            if (showArm)
              Positioned(
                top: -size * 0.03,
                right: -size * 0.02,
                child: AnimatedRotation(
                  duration: const Duration(milliseconds: 700),
                  curve: Curves.easeInOut,
                  turns: isPlaying ? 0.07 : 0,
                  alignment: const Alignment(0.55, -0.88),
                  child: CustomPaint(
                    size: Size(size * 0.2, size * 0.56),
                    painter: _TonearmPainter(colors.primary),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _RecordPainter extends CustomPainter {
  const _RecordPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.width / 2;
    final bounds = Rect.fromCircle(center: center, radius: radius);

    canvas
      ..drawCircle(
        center,
        radius,
        Paint()
          ..color = Colors.black54
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, radius * 0.08),
      )
      ..drawCircle(center, radius, Paint()..color = const Color(0xFF131313));

    final groove = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(0.5, radius * 0.004);
    const grooves = 26;
    for (var i = 0; i < grooves; i++) {
      final isGap = i % 7 == 6;
      canvas.drawCircle(
        center,
        radius * (0.46 + 0.5 * i / grooves),
        groove..color = isGap ? Colors.black : const Color(0xFF2B2B2B),
      );
    }

    canvas
      ..drawCircle(
        center,
        radius,
        Paint()
          ..shader = SweepGradient(
            colors: [
              for (var i = 0; i < 4; i++) ...[
                Colors.white.withValues(alpha: i.isEven ? 0.15 : 0.05),
                Colors.white.withValues(alpha: 0),
              ],
              Colors.white.withValues(alpha: 0.15),
            ],
            transform: const GradientRotation(-0.7),
          ).createShader(bounds),
      )
      ..drawCircle(
        center,
        radius - 0.75,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = Colors.white24,
      );
  }

  @override
  bool shouldRepaint(_RecordPainter oldDelegate) => false;
}

class _TonearmPainter extends CustomPainter {
  const _TonearmPainter(this.accent);

  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final pivot = Offset(size.width * 0.775, size.height * 0.06);
    final elbow = Offset(size.width * 0.7, size.height * 0.74);
    final head = Offset(size.width * 0.3, size.height * 0.95);
    final metal = Paint()
      ..color = const Color(0xFFD6D6D6)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = size.width * 0.06;

    canvas
      ..drawPath(
        Path()
          ..moveTo(pivot.dx, pivot.dy)
          ..lineTo(elbow.dx, elbow.dy)
          ..lineTo(head.dx, head.dy),
        metal,
      )
      ..drawCircle(
        pivot,
        size.width * 0.17,
        Paint()..color = const Color(0xFF3A3A3A),
      )
      ..drawCircle(
        pivot,
        size.width * 0.08,
        Paint()..color = const Color(0xFFD6D6D6),
      )
      ..drawLine(
        Offset.lerp(elbow, head, 0.55)!,
        head,
        Paint()
          ..color = accent
          ..strokeCap = StrokeCap.round
          ..strokeWidth = size.width * 0.15,
      );
  }

  @override
  bool shouldRepaint(_TonearmPainter old) => old.accent != accent;
}

/// A tape whose reels turn, with the tape moving from one to the other as the
/// song goes on.
class CassetteTape extends StatelessWidget {
  const CassetteTape({
    super.key,
    required this.width,
    required this.title,
    required this.artist,
    required this.cover,
  });

  final double width;
  final String title;
  final String artist;
  final Widget cover;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final height = width * 0.64;

    return SizedBox(
      width: width,
      height: height,
      child: Stack(
        children: [
          Positioned.fill(
            child: CustomPaint(painter: _TapeBodyPainter(colors)),
          ),
          Positioned.fill(
            child: PlayingBuilder(
              builder: (context, isPlaying) => StreamBuilder<PositionData>(
                stream: audioHandler.positionDataStream,
                initialData: audioHandler.currentPositionData,
                builder: (context, snapshot) {
                  final data = snapshot.data;
                  final total = data?.duration.inMilliseconds ?? 0;
                  final progress = total <= 0
                      ? 0.0
                      : (data!.position.inMilliseconds / total).clamp(0.0, 1.0);
                  return LoopingAnimation(
                    isActive: isPlaying,
                    period: const Duration(seconds: 4),
                    builder: (context, value, _) => CustomPaint(
                      size: Size(width, height),
                      painter: _ReelsPainter(value, progress, colors),
                    ),
                  );
                },
              ),
            ),
          ),
          Positioned(
            left: width * 0.1,
            right: width * 0.1,
            top: height * 0.1,
            height: height * 0.24,
            child: Row(
              children: [
                cover,
                SizedBox(width: width * 0.03),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final (text, scale) in [
                        (title, 0.05),
                        (artist, 0.036),
                      ])
                        Text(
                          text,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textScaler: TextScaler.noScaling,
                          style: TextStyle(
                            fontFamily: 'SpaceMono',
                            fontFamilyFallback: const ['Outfit'],
                            color: const Color(0xFF2A1C10),
                            fontSize: width * scale,
                            height: 1.3,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TapeBodyPainter extends CustomPainter {
  const _TapeBodyPainter(this.colors);

  final ColorScheme colors;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    RRect box(double l, double t, double r, double b, double radius) =>
        RRect.fromLTRBR(
          w * l,
          h * t,
          w * r,
          h * b,
          Radius.circular(w * radius),
        );

    canvas
      ..drawRRect(
        box(0, 0, 1, 1, 0.035),
        Paint()..color = const Color(0xFF2B2622),
      )
      ..drawRRect(
        box(0.004, 0.006, 0.996, 0.994, 0.033),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = w * 0.007
          ..color = const Color(0xFF4A423B),
      )
      ..drawRRect(
        box(0.055, 0.075, 0.945, 0.76, 0.02),
        Paint()..color = const Color(0xFFF1E3C6),
      );

    // Coloured bands of the label.
    for (final (i, color) in [
      colors.tertiary,
      colors.primary,
      colors.tertiaryContainer,
    ].indexed) {
      final top = 0.375 + i * 0.06;
      canvas.drawRect(
        Rect.fromLTRB(w * 0.055, h * top, w * 0.945, h * (top + 0.06)),
        Paint()..color = color,
      );
    }

    canvas
      ..drawRRect(
        box(0.2, 0.42, 0.8, 0.7, 0.06),
        Paint()..color = const Color(0xFF171310),
      )
      ..drawPath(
        Path()
          ..moveTo(w * 0.2, h)
          ..lineTo(w * 0.235, h * 0.82)
          ..lineTo(w * 0.765, h * 0.82)
          ..lineTo(w * 0.8, h)
          ..close(),
        Paint()..color = const Color(0xFF3B342E),
      );

    final screw = Paint()..color = const Color(0xFF6B6158);
    for (final x in [0.03, 0.97]) {
      for (final y in [0.05, 0.95]) {
        canvas.drawCircle(Offset(w * x, h * y), w * 0.011, screw);
      }
    }
    final hole = Paint()..color = const Color(0xFF171310);
    for (final x in [0.31, 0.42, 0.58, 0.69]) {
      canvas.drawCircle(Offset(w * x, h * 0.915), w * 0.014, hole);
    }
  }

  @override
  bool shouldRepaint(_TapeBodyPainter old) => old.colors != colors;
}

class _ReelsPainter extends CustomPainter {
  const _ReelsPainter(this.turn, this.progress, this.colors);

  final double turn;
  final double progress;
  final ColorScheme colors;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final y = size.height * 0.56;
    canvas
      ..save()
      ..clipRRect(
        RRect.fromLTRBR(
          w * 0.2,
          size.height * 0.42,
          w * 0.8,
          size.height * 0.7,
          Radius.circular(w * 0.06),
        ),
      );
    for (final (x, amount) in [(0.33, 1 - progress), (0.67, progress)]) {
      canvas.drawCircle(
        Offset(w * x, y),
        w * (0.075 + 0.1 * amount),
        Paint()..color = const Color(0xFF5A3A24),
      );
    }
    canvas.restore();

    for (final x in [0.33, 0.67]) {
      final center = Offset(w * x, y);
      canvas
        ..drawCircle(center, w * 0.06, Paint()..color = const Color(0xFFF1E3C6))
        ..drawCircle(
          center,
          w * 0.036,
          Paint()..color = const Color(0xFF171310),
        );
      final tooth = Paint()
        ..color = const Color(0xFFF1E3C6)
        ..strokeWidth = w * 0.013
        ..strokeCap = StrokeCap.round;
      for (var i = 0; i < 6; i++) {
        final angle = (turn + i / 6) * 2 * math.pi;
        canvas.drawLine(
          center + Offset.fromDirection(angle, w * 0.021),
          center + Offset.fromDirection(angle, w * 0.042),
          tooth,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_ReelsPainter old) =>
      old.turn != turn || old.progress != progress || old.colors != colors;
}
