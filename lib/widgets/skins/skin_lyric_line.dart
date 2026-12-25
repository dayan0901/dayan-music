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
import 'package:musify/theme/skins.dart';

/// One line of live lyrics, animated in the style of [skin].
class SkinLyricLine extends StatelessWidget {
  const SkinLyricLine({
    super.key,
    required this.skin,
    required this.text,
    required this.distance,
    required this.color,
    required this.fontSize,
    required this.textAlign,
  });

  final AppSkin skin;
  final String text;

  /// Lines away from the one being sung; 0 is the current line.
  final int distance;
  final Color color;
  final double fontSize;
  final TextAlign textAlign;

  bool get _isActive => distance == 0;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final isStill = MediaQuery.disableAnimationsOf(context);
    Duration time(int milliseconds) =>
        isStill ? Duration.zero : Duration(milliseconds: milliseconds);

    TextStyle style({
      String font = 'Outfit',
      double inactive = 0.45,
      double scale = 1,
      FontWeight weight = FontWeight.w800,
      List<Shadow>? shadows,
      Color? active,
    }) => TextStyle(
      fontFamily: font,
      fontFamilyFallback: const ['Outfit'],
      fontSize: fontSize * scale,
      height: 1.35,
      fontWeight: weight,
      color: _isActive ? active ?? color : color.withValues(alpha: inactive),
      shadows: shadows,
    );

    Widget line(TextStyle style, int milliseconds, {Widget? child}) =>
        AnimatedDefaultTextStyle(
          duration: time(milliseconds),
          curve: Curves.easeOut,
          style: style,
          textAlign: textAlign,
          child: child ?? Text(text),
        );

    // Scaling instead of a larger font keeps the line breaks where they are.
    Widget grow(Widget child, {double from = 0.88, Curve? curve}) =>
        AnimatedScale(
          duration: time(420),
          curve: curve ?? Curves.easeOutCubic,
          scale: _isActive ? 1 : from,
          alignment: switch (textAlign) {
            TextAlign.center => Alignment.center,
            _ => AlignmentDirectional.centerStart.resolve(
              Directionality.of(context),
            ),
          },
          child: child,
        );

    switch (skin) {
      case AppSkin.neon:
        return line(
          style(
            active: Color.lerp(colors.primary, Colors.white, 0.7),
            inactive: 0.35,
            shadows: [
              for (final (glow, radius) in [
                (colors.primary, 10.0),
                (colors.primary, 26.0),
                (colors.tertiary, 44.0),
              ])
                Shadow(
                  color: glow.withValues(alpha: _isActive ? 0.9 : 0),
                  blurRadius: _isActive ? radius : 0,
                ),
            ],
          ),
          350,
        );

      case AppSkin.nimi:
        final sung = style(inactive: 0.5, weight: FontWeight.w700);
        return grow(
          curve: Curves.easeOutBack,
          from: 0.86,
          _isActive
              ? Stack(
                  clipBehavior: Clip.none,
                  children: [
                    ShaderMask(
                      blendMode: BlendMode.srcIn,
                      shaderCallback: (bounds) => LinearGradient(
                        colors: [
                          Colors.white,
                          Color.lerp(colors.primary, Colors.white, 0.45)!,
                          Color.lerp(colors.tertiary, Colors.white, 0.35)!,
                        ],
                      ).createShader(bounds),
                      child: line(sung, 250),
                    ),
                    if (!isStill)
                      Positioned(
                        right: 0,
                        top: -6,
                        child: _RisingHeart(
                          key: ValueKey(text),
                          color: colors.primary,
                        ),
                      ),
                  ],
                )
              : line(sung, 250),
        );

      case AppSkin.aurora:
        // Lines sink into the dark the further away they are.
        final fade = switch (distance.abs()) {
          0 => 1.0,
          1 => 0.5,
          2 => 0.32,
          _ => 0.2,
        };
        return grow(
          from: 0.92,
          AnimatedOpacity(
            duration: time(450),
            opacity: fade,
            child: ShaderMask(
              blendMode: BlendMode.srcIn,
              shaderCallback: (bounds) => LinearGradient(
                colors: _isActive
                    ? [
                        Color.lerp(colors.primary, Colors.white, 0.35)!,
                        Color.lerp(colors.tertiary, Colors.white, 0.35)!,
                      ]
                    : [color, color],
              ).createShader(bounds),
              child: line(style(inactive: 1), 350),
            ),
          ),
        );

      case AppSkin.dusk:
        return AnimatedPadding(
          duration: time(450),
          curve: Curves.easeOutCubic,
          padding: EdgeInsetsDirectional.only(
            start: _isActive && textAlign != TextAlign.center ? 14 : 0,
          ),
          child: line(
            style(
              font: 'DMSerifDisplay',
              weight: FontWeight.w400,
              scale: 1.08,
              active: Color.lerp(colors.primary, Colors.white, 0.45),
              inactive: 0.4,
            ),
            450,
          ),
        );

      case AppSkin.galaxy:
        return grow(
          from: 0.9,
          line(
            style(
              inactive: distance.abs() == 1 ? 0.5 : 0.3,
              active: Color.lerp(colors.tertiary, Colors.white, 0.6),
              shadows: [
                Shadow(
                  color: colors.primary.withValues(alpha: _isActive ? 0.9 : 0),
                  blurRadius: _isActive ? 22 : 0,
                ),
              ],
            ),
            400,
          ),
        );

      case AppSkin.pop:
        return grow(
          from: 0.9,
          curve: Curves.easeOutBack,
          AnimatedContainer(
            duration: time(260),
            curve: Curves.easeOut,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            decoration: BoxDecoration(
              color: colors.primary.withValues(alpha: _isActive ? 1 : 0),
              borderRadius: BorderRadius.circular(8),
              boxShadow: [
                BoxShadow(
                  color: colors.tertiary.withValues(alpha: _isActive ? 1 : 0),
                  offset: const Offset(4, 4),
                ),
              ],
            ),
            child: line(style(active: colors.onPrimary), 200),
          ),
        );

      // The other looks keep their lyrics calm.
      case AppSkin.dayan ||
          AppSkin.sakura ||
          AppSkin.ocean ||
          AppSkin.rain ||
          AppSkin.vinyl ||
          AppSkin.cassette ||
          AppSkin.minimal:
        return line(style(), 200);
    }
  }
}

class _RisingHeart extends StatelessWidget {
  const _RisingHeart({super.key, required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: TweenAnimationBuilder<double>(
      duration: const Duration(milliseconds: 1600),
      curve: Curves.easeOut,
      tween: Tween(begin: 0, end: 1),
      builder: (context, value, _) => Opacity(
        opacity: (value < 0.2 ? value * 5 : 1 - (value - 0.2) / 0.8).clamp(
          0.0,
          1.0,
        ),
        child: Transform.translate(
          offset: Offset(0, -26 * value),
          child: Icon(Icons.favorite, size: 16, color: color),
        ),
      ),
    ),
  );
}
