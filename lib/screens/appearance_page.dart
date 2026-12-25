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

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/constants/app_constants.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/services/appearance_service.dart';
import 'package:musify/theme/palettes.dart';
import 'package:musify/theme/skins.dart';
import 'package:musify/widgets/mini_player_bottom_space.dart';
import 'package:musify/widgets/section_header.dart';
import 'package:musify/widgets/skins/skin_preview.dart';
import 'package:musify/widgets/tv/remote_tap.dart';

/// Lets the user pick a look and its colours, both with live previews.
class AppearancePage extends StatelessWidget {
  const AppearancePage({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n!;

    return Scaffold(
      appBar: AppBar(title: Text(l10n.appearance)),
      body: SingleChildScrollView(
        padding: commonSingleChildScrollViewPadding,
        child: ListenableBuilder(
          listenable: Listenable.merge([appSkin, paletteId, activePalette]),
          builder: (context, _) => Column(
            children: [
              SectionHeader(
                title: l10n.themes,
                icon: FluentIcons.paint_brush_24_filled,
              ),
              _Grid(
                minTileWidth: 150,
                aspectRatio: 0.72,
                children: [
                  for (final skin in AppSkin.values)
                    _Choice(
                      label: skin.label,
                      description: _describe(context, skin),
                      isSelected: appSkin.value == skin,
                      onTap: () => selectSkin(skin),
                      child: SkinPreview(
                        skin: skin,
                        // The look in use shows the colours in use.
                        palette: appSkin.value == skin
                            ? activePalette.value
                            : findPalette(skin.paletteId) ??
                                  AppPalette.fromColor(
                                    const Color(0xFF6C8CFF),
                                    id: 'preview',
                                    name: '',
                                  ),
                      ),
                    ),
                ],
              ),
              SectionHeader(
                title: l10n.colours,
                icon: FluentIcons.color_24_filled,
              ),
              _Grid(
                minTileWidth: 100,
                aspectRatio: 0.92,
                children: [
                  _Choice(
                    label: l10n.albumColours,
                    isSelected: paletteId.value == albumPaletteId,
                    onTap: () => selectPalette(albumPaletteId),
                    child: const _AlbumPreview(),
                  ),
                  for (final palette in appPalettes)
                    _Choice(
                      label: palette.name,
                      isSelected: paletteId.value == palette.id,
                      onTap: () => selectPalette(palette.id),
                      child: PalettePreview(palette: palette),
                    ),
                  _Choice(
                    label: l10n.makeYourOwn,
                    isSelected: paletteId.value == customPaletteId,
                    onTap: () => _pickColor(context),
                    child: PalettePreview(
                      palette: AppPalette.fromColor(
                        readCustomColor(),
                        id: customPaletteId,
                        name: '',
                      ),
                      icon: FluentIcons.eyedropper_24_filled,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              const MiniPlayerBottomSpace(),
            ],
          ),
        ),
      ),
    );
  }

  String _describe(BuildContext context, AppSkin skin) {
    final l10n = context.l10n!;
    return switch (skin) {
      AppSkin.dayan => l10n.skinDayan,
      AppSkin.sakura => l10n.skinSakura,
      AppSkin.ocean => l10n.skinOcean,
      AppSkin.rain => l10n.skinRain,
      AppSkin.vinyl => l10n.skinVinyl,
      AppSkin.neon => l10n.skinNeon,
      AppSkin.cassette => l10n.skinCassette,
      AppSkin.minimal => l10n.skinMinimal,
      AppSkin.nimi => l10n.skinNimi,
      AppSkin.aurora => l10n.skinAurora,
      AppSkin.dusk => l10n.skinDusk,
      AppSkin.galaxy => l10n.skinGalaxy,
      AppSkin.pop => l10n.skinPop,
    };
  }

  void _pickColor(BuildContext context) {
    // Applied at once, so the whole app previews the colour while dragging.
    selectPalette(customPaletteId);
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      barrierColor: Colors.black26,
      builder: (_) => const _ColorSheet(),
    );
  }
}

class _Grid extends StatelessWidget {
  const _Grid({
    required this.children,
    required this.minTileWidth,
    required this.aspectRatio,
  });

  final List<Widget> children;
  final double minTileWidth;
  final double aspectRatio;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => GridView.count(
        crossAxisCount: (constraints.maxWidth / minTileWidth).floor().clamp(
          2,
          6,
        ),
        childAspectRatio: aspectRatio,
        mainAxisSpacing: 12,
        crossAxisSpacing: 12,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        children: children,
      ),
    );
  }
}

class _Choice extends StatelessWidget {
  const _Choice({
    required this.label,
    required this.isSelected,
    required this.onTap,
    required this.child,
    this.description,
  });

  final String label;
  final String? description;
  final bool isSelected;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return Semantics(
      button: true,
      selected: isSelected,
      label: label,
      excludeSemantics: true,
      child: RemoteTap(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    width: 2.5,
                    color: isSelected ? colors.primary : Colors.transparent,
                  ),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(13),
                  child: child,
                ),
              ),
            ),
            const SizedBox(height: 6),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: isSelected ? colors.primary : colors.onSurface,
                ),
              ),
            ),
            if (description != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Text(
                  description!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.25,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _AlbumPreview extends StatelessWidget {
  const _AlbumPreview();

  @override
  Widget build(BuildContext context) => const DecoratedBox(
    decoration: BoxDecoration(
      gradient: SweepGradient(
        colors: [
          Color(0xFFB03A5B),
          Color(0xFFB7793A),
          Color(0xFF3F9A63),
          Color(0xFF3A6FB0),
          Color(0xFF7A48B5),
          Color(0xFFB03A5B),
        ],
      ),
    ),
    child: Center(
      child: Icon(FluentIcons.image_24_filled, color: Colors.white),
    ),
  );
}

class _ColorSheet extends StatefulWidget {
  const _ColorSheet();

  @override
  State<_ColorSheet> createState() => _ColorSheetState();
}

class _ColorSheetState extends State<_ColorSheet> {
  late HSLColor _color = HSLColor.fromColor(readCustomColor());

  void _set(HSLColor color) {
    setState(() => _color = color);
    selectCustomColor(color.toColor());
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n!;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l10n.makeYourOwn,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 16),
            Text(l10n.colour),
            _GradientSlider(
              value: _color.hue / 360,
              colors: [
                for (var hue = 0; hue <= 360; hue += 45)
                  HSLColor.fromAHSL(1, hue % 360, 0.8, 0.6).toColor(),
              ],
              // Stops short of 1, where the hue would wrap back to red.
              onChanged: (value) =>
                  _set(_color.withHue((value * 360).clamp(0, 359.9))),
            ),
            const SizedBox(height: 12),
            Text(l10n.strength),
            _GradientSlider(
              value: _color.saturation,
              colors: [
                for (final saturation in [0.0, 1.0])
                  HSLColor.fromAHSL(1, _color.hue, saturation, 0.6).toColor(),
              ],
              onChanged: (value) => _set(_color.withSaturation(value)),
            ),
          ],
        ),
      ),
    );
  }
}

class _GradientSlider extends StatelessWidget {
  const _GradientSlider({
    required this.value,
    required this.colors,
    required this.onChanged,
  });

  final double value;
  final List<Color> colors;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return Stack(
      alignment: Alignment.center,
      children: [
        Container(
          height: 14,
          margin: const EdgeInsets.symmetric(horizontal: 22),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(7),
            gradient: LinearGradient(colors: colors),
          ),
        ),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            activeTrackColor: Colors.transparent,
            inactiveTrackColor: Colors.transparent,
            thumbColor: Colors.white,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 11),
          ),
          child: Slider(value: value.clamp(0, 1), onChanged: onChanged),
        ),
      ],
    );
  }
}
