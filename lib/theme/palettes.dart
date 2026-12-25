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

const dayanGreen = Color(0xFF1FDB64);

/// A matched set of dark colours for the whole app.
@immutable
class AppPalette {
  const AppPalette({
    required this.id,
    required this.name,
    required this.background,
    required this.card,
    required this.cardHigh,
    required this.accent,
    required this.highlight,
    this.deepColor,
  });

  /// Builds a full dark set around one colour, e.g. one the user picked or
  /// the main colour of an album cover.
  factory AppPalette.fromColor(
    Color color, {
    required String id,
    required String name,
  }) {
    final hsl = HSLColor.fromColor(color);
    final isGrey = hsl.saturation < 0.08;
    Color tone(double saturation, double lightness, {double shift = 0}) =>
        HSLColor.fromAHSL(
          1,
          (hsl.hue + shift) % 360,
          isGrey ? 0 : saturation,
          lightness,
        ).toColor();

    // Blues look much darker than other colours of the same lightness.
    var lightness = isGrey ? 0.9 : 0.64;
    var accent = tone(hsl.saturation.clamp(0.55, 0.9), lightness);
    while (accent.computeLuminance() < 0.22) {
      lightness += 0.02;
      accent = tone(hsl.saturation.clamp(0.55, 0.9), lightness);
    }

    return AppPalette(
      id: id,
      name: name,
      background: tone(0.45, 0.035),
      card: tone(0.32, 0.095),
      cardHigh: tone(0.28, 0.155),
      accent: accent,
      highlight: tone(0.7, 0.76, shift: 32),
    );
  }

  final String id;
  final String name;
  final Color background;
  final Color card;
  final Color cardHigh;
  final Color accent;

  /// A second colour for gradients and small details.
  final Color highlight;

  /// Replaces [deep] where darkening [accent] gives a dull colour.
  final Color? deepColor;

  /// Text and icons on [accent].
  Color get onAccent => _readableOn(accent);

  /// A deep version of [accent] that white text stays readable on.
  Color get deep {
    if (deepColor case final color?) return color;
    final hsl = HSLColor.fromColor(accent);
    return hsl
        .withLightness(hsl.saturation < 0.08 ? 0.2 : 0.23)
        .withSaturation((hsl.saturation * 0.85).clamp(0.0, 0.85))
        .toColor();
  }

  ColorScheme toColorScheme() {
    Color onCard(double amount) => Color.lerp(cardHigh, Colors.white, amount)!;
    final container = Color.lerp(card, accent, 0.2)!;

    return ColorScheme.fromSeed(
      seedColor: accent,
      brightness: Brightness.dark,
    ).copyWith(
      primary: accent,
      onPrimary: onAccent,
      primaryContainer: container,
      onPrimaryContainer: accent,
      secondary: Colors.white,
      onSecondary: Colors.black,
      secondaryContainer: Color.lerp(card, accent, 0.14),
      onSecondaryContainer: Color.lerp(accent, Colors.white, 0.7),
      tertiary: highlight,
      onTertiary: _readableOn(highlight),
      tertiaryContainer: deep,
      onTertiaryContainer: Colors.white,
      surface: background,
      surfaceDim: background,
      surfaceBright: onCard(0.1),
      surfaceContainerLowest: background,
      surfaceContainerLow: Color.lerp(background, card, 0.7),
      surfaceContainer: card,
      surfaceContainerHigh: Color.lerp(card, cardHigh, 0.45),
      surfaceContainerHighest: cardHigh,
      onSurface: Colors.white,
      onSurfaceVariant: Color.lerp(onCard(0.62), Colors.white, 0.1),
      outline: onCard(0.35),
      outlineVariant: onCard(0.12),
      surfaceTint: Colors.transparent,
    );
  }
}

Color _readableOn(Color color) =>
    color.computeLuminance() > 0.179 ? Colors.black : Colors.white;

/// Follows the cover of the current song.
const albumPaletteId = 'album';

/// Built from a colour the user picked.
const customPaletteId = 'custom';

const appPalettes = <AppPalette>[
  AppPalette(
    id: 'emerald',
    name: 'Emerald',
    background: Color(0xFF000000),
    card: Color(0xFF161616),
    cardHigh: Color(0xFF282828),
    accent: dayanGreen,
    highlight: Color(0xFF9BF0B8),
  ),
  AppPalette(
    id: 'midnight',
    name: 'Midnight',
    background: Color(0xFF040814),
    card: Color(0xFF0E172B),
    cardHigh: Color(0xFF1B2947),
    accent: Color(0xFF86C5FF),
    highlight: Color(0xFFB9A8FF),
  ),
  AppPalette(
    id: 'crimson',
    name: 'Crimson',
    background: Color(0xFF0B0305),
    card: Color(0xFF1C0A0F),
    cardHigh: Color(0xFF30131C),
    accent: Color(0xFFFF5C7A),
    highlight: Color(0xFFFFB199),
  ),
  AppPalette(
    id: 'royal',
    name: 'Royal',
    background: Color(0xFF080412),
    card: Color(0xFF160E29),
    cardHigh: Color(0xFF281B45),
    accent: Color(0xFFF2C14E),
    highlight: Color(0xFFB794F6),
  ),
  AppPalette(
    id: 'ocean',
    name: 'Ocean',
    background: Color(0xFF010D0F),
    card: Color(0xFF082023),
    cardHigh: Color(0xFF12363B),
    accent: Color(0xFF3FE0D0),
    highlight: Color(0xFF7FB8FF),
  ),
  AppPalette(
    id: 'ember',
    name: 'Ember',
    background: Color(0xFF0D0906),
    card: Color(0xFF1D1510),
    cardHigh: Color(0xFF31241B),
    accent: Color(0xFFFF9447),
    highlight: Color(0xFFFFD27A),
  ),
  AppPalette(
    id: 'ultraviolet',
    name: 'Ultraviolet',
    background: Color(0xFF05020C),
    card: Color(0xFF130922),
    cardHigh: Color(0xFF241340),
    accent: Color(0xFFFF4DF0),
    highlight: Color(0xFF29F3FF),
  ),
  AppPalette(
    id: 'sepia',
    name: 'Sepia',
    background: Color(0xFF120D08),
    card: Color(0xFF231A11),
    cardHigh: Color(0xFF3A2B1C),
    accent: Color(0xFFF0B45A),
    highlight: Color(0xFFE4703F),
  ),
  AppPalette(
    id: 'blossom',
    name: 'Peach blossom',
    background: Color(0xFF1C0E17),
    card: Color(0xFF2F1927),
    cardHigh: Color(0xFF47293B),
    accent: Color(0xFFFF9EC5),
    highlight: Color(0xFFFFB27F),
  ),
  AppPalette(
    id: 'sakura',
    name: 'Sakura',
    background: Color(0xFF150C19),
    card: Color(0xFF26182D),
    cardHigh: Color(0xFF3C2845),
    accent: Color(0xFFFFBDD3),
    highlight: Color(0xFFCDB0FF),
  ),
  AppPalette(
    id: 'rain',
    name: 'Rainy night',
    background: Color(0xFF070B16),
    card: Color(0xFF121A2B),
    cardHigh: Color(0xFF202C44),
    accent: Color(0xFFFFC977),
    highlight: Color(0xFF93BCFF),
  ),
  AppPalette(
    id: 'tangerine',
    name: 'Tangerine',
    background: Color(0xFF170A08),
    card: Color(0xFF2B1512),
    cardHigh: Color(0xFF45241F),
    accent: Color(0xFFFF9266),
    highlight: Color(0xFFFF9EC5),
  ),
  AppPalette(
    id: 'aurora',
    name: 'Aurora',
    background: Color(0xFF09070F),
    card: Color(0xFF17131F),
    cardHigh: Color(0xFF272034),
    accent: Color(0xFFC68CFF),
    highlight: Color(0xFFFF8E9E),
  ),
  AppPalette(
    id: 'dusk',
    name: 'Dusk',
    background: Color(0xFF0F0A18),
    card: Color(0xFF1F1527),
    cardHigh: Color(0xFF35223B),
    accent: Color(0xFFFF9A5C),
    highlight: Color(0xFFB58CFF),
  ),
  AppPalette(
    id: 'cosmos',
    name: 'Cosmos',
    background: Color(0xFF04050F),
    card: Color(0xFF0F1126),
    cardHigh: Color(0xFF1D2041),
    accent: Color(0xFF9DA8FF),
    highlight: Color(0xFF6FF0E0),
  ),
  AppPalette(
    id: 'pop',
    name: 'Pop',
    background: Color(0xFF120C1C),
    card: Color(0xFF21172F),
    cardHigh: Color(0xFF352648),
    accent: Color(0xFFFFE04A),
    highlight: Color(0xFFFF5D8F),
    deepColor: Color(0xFF86214F),
  ),
  AppPalette(
    id: 'mono',
    name: 'Mono',
    background: Color(0xFF000000),
    card: Color(0xFF141414),
    cardHigh: Color(0xFF272727),
    accent: Color(0xFFFFFFFF),
    highlight: Color(0xFFBDBDBD),
  ),
];

AppPalette? findPalette(String id) {
  for (final palette in appPalettes) {
    if (palette.id == id) return palette;
  }
  return null;
}
