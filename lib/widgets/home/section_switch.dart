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
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/services/appearance_service.dart';
import 'package:musify/services/spoken/spoken_word.dart';

/// What the home screen shows; null is music. It is not stored: the app always
/// opens with music, so that nobody wonders where the songs are.
final homeSection = ValueNotifier<SpokenKind?>(null);

/// Changes between music, podcasts and audiobooks.
class SectionSwitch extends StatelessWidget implements PreferredSizeWidget {
  const SectionSwitch({super.key});

  @override
  Size get preferredSize => const Size.fromHeight(52);

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n!;
    final colors = Theme.of(context).colorScheme;
    return SizedBox(
      height: 52,
      child: ValueListenableBuilder(
        valueListenable: homeSection,
        builder: (context, current, _) => ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
          children: [
            for (final (section, label, icon) in [
              (null, l10n.music, FluentIcons.music_note_2_24_filled),
              (SpokenKind.podcast, l10n.podcasts, FluentIcons.mic_24_filled),
              (
                SpokenKind.book,
                l10n.audiobooks,
                FluentIcons.book_open_24_filled,
              ),
            ])
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 8),
                child: Semantics(
                  button: true,
                  selected: section == current,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 260),
                    curve: Curves.easeOutCubic,
                    decoration: BoxDecoration(
                      color: section == current
                          ? colors.primary
                          : colors.surfaceContainerHighest.withValues(
                              alpha: 0.8,
                            ),
                      borderRadius: BorderRadius.circular(
                        appSkin.value.pillRadius,
                      ),
                    ),
                    child: Material(
                      type: MaterialType.transparency,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(
                          appSkin.value.pillRadius,
                        ),
                        onTap: () {
                          HapticFeedback.selectionClick();
                          homeSection.value = section;
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          child: Row(
                            children: [
                              Icon(
                                icon,
                                size: 18,
                                color: section == current
                                    ? colors.onPrimary
                                    : colors.onSurfaceVariant,
                              ),
                              const SizedBox(width: 7),
                              Text(
                                label,
                                style: TextStyle(
                                  color: section == current
                                      ? colors.onPrimary
                                      : colors.onSurface,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
