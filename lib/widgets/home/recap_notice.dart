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

import 'dart:async';

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/screens/recap/recap_page.dart';
import 'package:musify/services/appearance_service.dart';
import 'package:musify/services/monthly_recap.dart';

/// Offers the recap of the last month on the home screen until it was seen.
class RecapNotice extends StatelessWidget {
  const RecapNotice({super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<String?>(
    valueListenable: recapSeen,
    builder: (context, _, _) {
      final recap = dueRecap();
      if (recap == null) return const SizedBox.shrink();
      final l10n = context.l10n!;
      final colors = Theme.of(context).colorScheme;
      final radius = BorderRadius.circular(
        appSkin.value.coverRadius.clamp(0, 26),
      );
      return Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Material(
          color: colors.primaryContainer,
          borderRadius: radius,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => unawaited(openRecap(context, recap)),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 4, 14),
              child: Row(
                children: [
                  Icon(
                    FluentIcons.gift_24_filled,
                    size: 30,
                    color: colors.onPrimaryContainer,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l10n.recapReady(recapMonth(context, recap)),
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: colors.onPrimaryContainer,
                          ),
                        ),
                        Text(
                          l10n.recapReadyNote,
                          style: TextStyle(color: colors.onPrimaryContainer),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: MaterialLocalizations.of(context)
                        .closeButtonTooltip,
                    icon: Icon(
                      FluentIcons.dismiss_20_regular,
                      color: colors.onPrimaryContainer,
                    ),
                    onPressed: () => markRecapSeen(recap.monthKey),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}
