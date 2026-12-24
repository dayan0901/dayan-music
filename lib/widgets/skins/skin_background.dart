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

import 'dart:ui' as ui;

import 'package:audio_service/audio_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/main.dart';
import 'package:musify/services/appearance_service.dart';
import 'package:musify/theme/skins.dart';
import 'package:musify/widgets/skins/moving_glow.dart';
import 'package:musify/widgets/skins/nimi_decor.dart';
import 'package:musify/widgets/skins/scenes.dart';

/// The backdrop of the home screen and the player for the chosen look.
class SkinBackground extends StatelessWidget {
  const SkinBackground({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return ValueListenableBuilder<AppSkin>(
      valueListenable: appSkin,
      builder: (context, skin, _) => Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(color: colors.surface),
          switch (skin) {
            AppSkin.glass => const _BlurredCover(),
            AppSkin.neon => _Glow(
              top: colors.primary.withValues(alpha: 0.26),
              bottom: colors.tertiary.withValues(alpha: 0.2),
            ),
            AppSkin.vinyl => DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    colors.surfaceContainerHighest,
                    colors.surface,
                    colors.surface,
                  ],
                ),
              ),
            ),
            AppSkin.cassette => CustomPaint(
              painter: _StripesPainter([
                colors.tertiary,
                colors.primary,
                colors.tertiaryContainer,
              ]),
            ),
            AppSkin.nimi => Stack(
              fit: StackFit.expand,
              children: [
                _Glow(
                  top: colors.primary.withValues(alpha: 0.3),
                  bottom: colors.tertiary.withValues(alpha: 0.26),
                ),
                const DriftingHearts(),
              ],
            ),
            AppSkin.aurora => const MovingGlow(),
            AppSkin.dusk => const DuskSky(),
            AppSkin.galaxy => const StarrySky(),
            AppSkin.pop => const ComicDots(),
            AppSkin.dayan || AppSkin.minimal => const SizedBox.shrink(),
          },
          if (skin == AppSkin.nimi) TouchHearts(child: child) else child,
        ],
      ),
    );
  }
}

class _BlurredCover extends StatelessWidget {
  const _BlurredCover();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return StreamBuilder<MediaItem?>(
      stream: audioHandler.mediaItem,
      initialData: audioHandler.mediaItem.value,
      builder: (context, snapshot) {
        final item = snapshot.data;
        final cover = item == null ? null : coverImageOf(item);
        final glow = _Glow(
          top: colors.primary.withValues(alpha: 0.34),
          bottom: colors.tertiary.withValues(alpha: 0.24),
        );

        return RepaintBoundary(
          child: Stack(
            fit: StackFit.expand,
            children: [
              glow,
              if (cover != null)
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 600),
                  child: SizedBox.expand(
                    key: ValueKey(item!.id),
                    // Blurring a tiny copy looks the same and costs little.
                    child: ImageFiltered(
                      imageFilter: ui.ImageFilter.blur(
                        sigmaX: 38,
                        sigmaY: 38,
                        tileMode: TileMode.clamp,
                      ),
                      child: Image(
                        image: ResizeImage(
                          cover,
                          width: 64,
                          policy: ResizeImagePolicy.fit,
                        ),
                        fit: BoxFit.cover,
                        gaplessPlayback: true,
                        errorBuilder: (_, _, _) => const SizedBox.shrink(),
                      ),
                    ),
                  ),
                ),
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      colors.surface.withValues(alpha: 0.45),
                      colors.surface.withValues(alpha: 0.82),
                    ],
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

class _Glow extends StatelessWidget {
  const _Glow({required this.top, required this.bottom});

  final Color top;
  final Color bottom;

  @override
  Widget build(BuildContext context) {
    Widget spot(Alignment center, Color color) => DecoratedBox(
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: center,
          radius: 1.1,
          colors: [color, color.withValues(alpha: 0)],
        ),
      ),
    );

    return Stack(
      fit: StackFit.expand,
      children: [
        spot(const Alignment(-0.9, -0.9), top),
        spot(const Alignment(1, 0.75), bottom),
      ],
    );
  }
}

/// Retro stripes sweeping across the top corner.
class _StripesPainter extends CustomPainter {
  const _StripesPainter(this.colors);

  final List<Color> colors;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    const width = 16.0;
    for (final (i, color) in colors.indexed) {
      canvas.drawCircle(
        Offset(size.width + 20, -20),
        130 + i * (width + 5),
        Paint()
          ..color = color.withValues(alpha: 0.3)
          ..style = PaintingStyle.stroke
          ..strokeWidth = width,
      );
    }
  }

  @override
  bool shouldRepaint(_StripesPainter old) => old.colors != colors;
}
