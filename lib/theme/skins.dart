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

import 'package:material_ui/material_ui.dart';
import 'package:musify/theme/palettes.dart';

/// A complete look for the app: shapes, headings, home tiles, player artwork
/// and backgrounds. Colours come from the separately chosen [AppPalette].
enum AppSkin {
  dayan(
    label: 'Dayan',
    paletteId: 'emerald',
    tileRadius: 8,
    coverRadius: 16,
    pillRadius: 28,
    miniPlayerRadius: 20,
  ),
  vinyl(
    label: 'Vinyl',
    paletteId: 'ember',
    headingFont: 'DMSerifDisplay',
    tileRadius: 28,
    coverRadius: 100,
    pillRadius: 28,
    miniPlayerRadius: 36,
  ),
  neon(
    label: 'Neon',
    paletteId: 'ultraviolet',
    headingFont: 'Orbitron',
    headingScale: 0.8,
    tileRadius: 12,
    coverRadius: 14,
    pillRadius: 14,
    miniPlayerRadius: 16,
  ),
  cassette(
    label: 'Cassette',
    paletteId: 'sepia',
    headingFont: 'SpaceMono',
    headingScale: 0.82,
    tileRadius: 4,
    coverRadius: 4,
    pillRadius: 6,
    miniPlayerRadius: 6,
  ),
  minimal(
    label: 'Minimal',
    paletteId: 'mono',
    tileRadius: 0,
    coverRadius: 2,
    pillRadius: 0,
    miniPlayerRadius: 0,
  ),
  nimi(
    label: 'Nimi',
    paletteId: 'blossom',
    headingFont: 'DancingScript',
    headingScale: 1.2,
    tileRadius: 20,
    coverRadius: 24,
    pillRadius: 26,
    miniPlayerRadius: 26,
  ),
  sakura(
    label: 'Sakura',
    paletteId: 'sakura',
    headingFont: 'DMSerifDisplay',
    tileRadius: 22,
    coverRadius: 26,
    pillRadius: 28,
    miniPlayerRadius: 28,
  ),
  ocean(
    label: 'Ocean',
    paletteId: 'ocean',
    tileRadius: 24,
    coverRadius: 30,
    pillRadius: 30,
    miniPlayerRadius: 32,
  ),
  rain(
    label: 'Rain',
    paletteId: 'rain',
    tileRadius: 12,
    coverRadius: 14,
    pillRadius: 20,
    miniPlayerRadius: 18,
  ),
  aurora(
    label: 'Aurora',
    paletteId: 'aurora',
    tileRadius: 18,
    coverRadius: 26,
    pillRadius: 28,
    miniPlayerRadius: 28,
  ),
  dusk(
    label: 'Dusk',
    paletteId: 'dusk',
    headingFont: 'DMSerifDisplay',
    tileRadius: 14,
    coverRadius: 18,
    pillRadius: 24,
    miniPlayerRadius: 22,
  ),
  galaxy(
    label: 'Galaxy',
    paletteId: 'cosmos',
    headingFont: 'Orbitron',
    headingScale: 0.78,
    tileRadius: 22,
    coverRadius: 100,
    pillRadius: 28,
    miniPlayerRadius: 32,
  ),
  pop(
    label: 'Pop',
    paletteId: 'pop',
    headingFont: 'SpaceMono',
    headingScale: 0.84,
    tileRadius: 10,
    coverRadius: 10,
    pillRadius: 12,
    miniPlayerRadius: 14,
  );

  const AppSkin({
    required this.label,
    required this.paletteId,
    required this.tileRadius,
    required this.coverRadius,
    required this.pillRadius,
    required this.miniPlayerRadius,
    this.headingFont = 'Outfit',
    this.headingScale = 1,
  });

  final String label;

  /// The palette that suits this look; the user can pick another afterwards.
  final String paletteId;
  final String headingFont;

  /// Evens out fonts that are wider than Outfit at the same size.
  final double headingScale;
  final double tileRadius;
  final double coverRadius;
  final double pillRadius;
  final double miniPlayerRadius;

  TextStyle heading(double size, Color color) => TextStyle(
    fontFamily: headingFont,
    fontFamilyFallback: const ['Outfit'],
    fontSize: size * headingScale,
    fontWeight: headingFont == 'DMSerifDisplay'
        ? FontWeight.w400
        : FontWeight.w700,
    color: color,
  );

  /// Background and outline for tiles, cards and the mini player.
  BoxDecoration surface(ColorScheme colors, {required double radius}) {
    final borderRadius = BorderRadius.circular(radius);
    return switch (this) {
      AppSkin.neon => BoxDecoration(
        borderRadius: borderRadius,
        color: colors.surfaceContainer,
        border: Border.all(
          color: colors.primary.withValues(alpha: 0.7),
          width: 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: colors.primary.withValues(alpha: 0.22),
            blurRadius: 10,
          ),
        ],
      ),
      AppSkin.cassette => BoxDecoration(
        borderRadius: borderRadius,
        color: colors.surfaceContainerHigh,
        border: Border.all(color: colors.outlineVariant, width: 1.5),
      ),
      AppSkin.minimal => BoxDecoration(
        border: Border(bottom: BorderSide(color: colors.outlineVariant)),
      ),
      AppSkin.nimi => BoxDecoration(
        borderRadius: borderRadius,
        gradient: LinearGradient(
          colors: [
            Color.lerp(colors.surfaceContainerHigh, colors.primary, 0.12)!,
            Color.lerp(colors.surfaceContainerHigh, colors.tertiary, 0.1)!,
          ],
        ),
        border: Border.all(color: colors.primary.withValues(alpha: 0.32)),
      ),
      AppSkin.sakura => BoxDecoration(
        borderRadius: borderRadius,
        gradient: LinearGradient(
          colors: [
            Color.lerp(
              colors.surfaceContainerHigh,
              colors.primary,
              0.16,
            )!.withValues(alpha: 0.95),
            Color.lerp(
              colors.surfaceContainerHigh,
              colors.tertiary,
              0.08,
            )!.withValues(alpha: 0.95),
          ],
        ),
        border: Border.all(color: colors.primary.withValues(alpha: 0.24)),
      ),
      AppSkin.ocean => BoxDecoration(
        borderRadius: borderRadius,
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color.lerp(
              colors.surfaceContainerHigh,
              colors.tertiary,
              0.16,
            )!.withValues(alpha: 0.95),
            colors.surfaceContainer.withValues(alpha: 0.95),
          ],
        ),
        border: Border.all(color: colors.tertiary.withValues(alpha: 0.26)),
      ),
      AppSkin.rain => BoxDecoration(
        borderRadius: borderRadius,
        color: Color.lerp(
          colors.surfaceContainerHigh,
          colors.tertiary,
          0.05,
        )!.withValues(alpha: 0.95),
        border: Border.all(color: colors.primary.withValues(alpha: 0.18)),
      ),
      AppSkin.aurora => BoxDecoration(
        borderRadius: borderRadius,
        gradient: LinearGradient(
          colors: [
            Color.lerp(
              colors.surfaceContainerHigh,
              colors.primary,
              0.1,
            )!.withValues(alpha: 0.78),
            Color.lerp(
              colors.surfaceContainerHigh,
              colors.tertiary,
              0.1,
            )!.withValues(alpha: 0.78),
          ],
        ),
      ),
      AppSkin.dusk => BoxDecoration(
        borderRadius: borderRadius,
        color: Color.lerp(
          colors.surfaceContainerHigh,
          colors.primary,
          0.06,
        )!.withValues(alpha: 0.86),
      ),
      AppSkin.galaxy => BoxDecoration(
        borderRadius: borderRadius,
        color: colors.surfaceContainer.withValues(alpha: 0.8),
        border: Border.all(color: colors.primary.withValues(alpha: 0.22)),
      ),
      AppSkin.pop => BoxDecoration(
        borderRadius: borderRadius,
        color: colors.surfaceContainerHigh,
        border: Border.all(color: colors.onSurface, width: 2),
        boxShadow: [
          BoxShadow(color: colors.primary, offset: const Offset(3, 3)),
        ],
      ),
      AppSkin.dayan || AppSkin.vinyl => BoxDecoration(
        borderRadius: borderRadius,
        color: colors.surfaceContainerHigh,
      ),
    };
  }
}
