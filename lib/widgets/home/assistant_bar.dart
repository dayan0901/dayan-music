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
import 'package:musify/extensions/l10n.dart';
import 'package:musify/services/appearance_service.dart';
import 'package:musify/widgets/home/assistant_sheet.dart';

/// The "say or type a song" pill at the top of the home screen.
class AssistantBar extends StatelessWidget {
  const AssistantBar({super.key});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    final skin = appSkin.value;

    return DecoratedBox(
      decoration: skin.surface(colorScheme, radius: skin.pillRadius),
      child: Material(
        type: MaterialType.transparency,
        borderRadius: BorderRadius.circular(skin.pillRadius),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => showAssistantSheet(context),
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(18, 4, 4, 4),
            child: Row(
              children: [
                Icon(
                  FluentIcons.sparkle_24_filled,
                  size: 20,
                  color: colorScheme.primary,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    context.l10n!.assistantHint,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: colorScheme.onSurfaceVariant),
                  ),
                ),
                IconButton.filled(
                  tooltip: context.l10n!.speak,
                  icon: const Icon(FluentIcons.mic_24_filled),
                  onPressed: () =>
                      showAssistantSheet(context, startListening: true),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
