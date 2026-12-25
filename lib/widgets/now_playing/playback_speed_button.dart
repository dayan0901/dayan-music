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
import 'package:musify/extensions/l10n.dart';
import 'package:musify/main.dart';
import 'package:musify/services/settings_manager.dart';

const _presets = [0.75, 1.0, 1.25, 1.5, 2.0];
const _sliderMin = 0.5;
const _sliderMax = 2.0;

String formatPlaybackSpeed(double speed) {
  final text = speed
      .toStringAsFixed(2)
      .replaceFirst(RegExp(r'0+$'), '')
      .replaceFirst(RegExp(r'\.$'), '');
  return '$text×';
}

Future<void> showPlaybackSpeed(BuildContext context) =>
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (_) => const PlaybackSpeedSheet(),
    );

/// Shows the current speed and opens the speed picker.
class PlaybackSpeedButton extends StatelessWidget {
  const PlaybackSpeedButton({super.key});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return ValueListenableBuilder<double>(
      valueListenable: playbackSpeed,
      builder: (context, speed, _) {
        final isChanged = speed != 1;
        return Tooltip(
          message: context.l10n!.playbackSpeed,
          child: TextButton(
            style: TextButton.styleFrom(
              backgroundColor: isChanged
                  ? colorScheme.primaryContainer
                  : colorScheme.surfaceContainerHighest,
              foregroundColor: isChanged
                  ? colorScheme.onPrimaryContainer
                  : colorScheme.onSurfaceVariant,
              minimumSize: const Size(56, 42),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            onPressed: () => showPlaybackSpeed(context),
            child: Text(
              formatPlaybackSpeed(speed),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        );
      },
    );
  }
}

class PlaybackSpeedSheet extends StatelessWidget {
  const PlaybackSpeedSheet({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: ValueListenableBuilder<double>(
          valueListenable: playbackSpeed,
          builder: (context, speed, _) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                context.l10n!.playbackSpeed,
                style: theme.textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              Text(
                formatPlaybackSpeed(speed),
                style: theme.textTheme.displaySmall?.copyWith(
                  color: theme.colorScheme.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Slider(
                min: _sliderMin,
                max: _sliderMax,
                divisions: 30,
                value: speed.clamp(_sliderMin, _sliderMax),
                label: formatPlaybackSpeed(speed),
                // Slider steps carry rounding errors, so snap to 0.05.
                onChanged: (value) =>
                    audioHandler.setSpeed((value * 20).round() / 20),
              ),
              Wrap(
                spacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  for (final preset in _presets)
                    ChoiceChip(
                      label: Text(formatPlaybackSpeed(preset)),
                      showCheckmark: false,
                      selected: preset == speed,
                      onSelected: (_) => audioHandler.setSpeed(preset),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: speed == 1 ? null : () => audioHandler.setSpeed(1),
                child: Text(context.l10n!.resetToNormal),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
