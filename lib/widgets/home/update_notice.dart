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
import 'package:musify/constants/version.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/services/app_update.dart';
import 'package:musify/services/appearance_service.dart';
import 'package:musify/widgets/dayan_logo.dart';
import 'package:musify/widgets/skins/moving_glow.dart';

/// One quiet line on the home page when there is a new version. Closing it
/// hides it until the next one.
class UpdateNotice extends StatelessWidget {
  const UpdateNotice({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: appUpdater,
      builder: (context, _) => AnimatedSize(
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
        alignment: Alignment.topCenter,
        child: appUpdater.isAnnounced
            ? _line(context, appUpdater.update!)
            : const SizedBox(width: double.infinity),
      ),
    );
  }

  Widget _line(BuildContext context, AppUpdate update) {
    final colors = Theme.of(context).colorScheme;
    final skin = appSkin.value;
    return Container(
      margin: const EdgeInsets.only(top: 12),
      decoration: skin.surface(colors, radius: skin.tileRadius),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(skin.tileRadius),
          onTap: () => showUpdateSheet(context),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 4, 4, 4),
            child: Row(
              children: [
                Icon(
                  FluentIcons.sparkle_20_filled,
                  color: colors.primary,
                  size: 20,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    context.l10n!.updateReady(update.version),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colors.onSurface,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () => showUpdateSheet(context),
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    foregroundColor: colors.primary,
                  ),
                  child: Text(context.l10n!.updateNow),
                ),
                IconButton(
                  tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                  visualDensity: VisualDensity.compact,
                  onPressed: appUpdater.close,
                  icon: Icon(
                    FluentIcons.dismiss_16_regular,
                    size: 16,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A small dot on [child] while there is a new version.
class UpdateDot extends StatelessWidget {
  const UpdateDot({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: appUpdater,
    builder: (context, child) => Badge(
      isLabelVisible: appUpdater.update != null,
      smallSize: 8,
      backgroundColor: Theme.of(context).colorScheme.primary,
      child: child,
    ),
    child: child,
  );
}

Future<void> showUpdateSheet(BuildContext context) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useRootNavigator: true,
      useSafeArea: true,
      clipBehavior: Clip.antiAlias,
      builder: (_) => const _UpdateSheet(),
    );

/// What is new, and the way to get it.
class _UpdateSheet extends StatelessWidget {
  const _UpdateSheet();

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n!;
    final colors = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: appUpdater,
      builder: (context, _) {
        final update = appUpdater.update;
        if (update == null) return const SizedBox.shrink();
        return Stack(
          children: [
            const Positioned.fill(child: MovingGlow(strength: 0.7)),
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(22, 26, 22, 8),
                    child: Column(
                      children: [
                        const DayanMark(size: 64),
                        const SizedBox(height: 14),
                        Text(
                          l10n.updateReady(update.version),
                          textAlign: TextAlign.center,
                          style: appSkin.value.heading(26, colors.onSurface),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          l10n.updateYouHave(dayanVersion),
                          style: TextStyle(color: colors.onSurfaceVariant),
                        ),
                        const SizedBox(height: 18),
                        for (final note in update.notes)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Icon(
                                  FluentIcons.checkmark_circle_20_filled,
                                  size: 20,
                                  color: colors.primary,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    note,
                                    style: TextStyle(
                                      color: colors.onSurface,
                                      height: 1.35,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(22, 4, 22, 18),
                  child: _actions(context, update),
                ),
              ],
            ),
          ],
        );
      },
    );
  }

  Widget _actions(BuildContext context, AppUpdate update) {
    final l10n = context.l10n!;
    final colors = Theme.of(context).colorScheme;
    final step = appUpdater.step;
    final isLoading = step == UpdateStep.loading;
    final megabytes = (update.size / 1000000).round();
    return Column(
      children: [
        Text(
          switch (step) {
            UpdateStep.waiting => l10n.updateKeepsMusic(megabytes),
            UpdateStep.loading => l10n.updateLoading(
              (appUpdater.progress * 100).round(),
            ),
            UpdateStep.ready => l10n.updateInstall,
            UpdateStep.failed => l10n.updateFailed,
          },
          textAlign: TextAlign.center,
          style: TextStyle(color: colors.onSurfaceVariant, fontSize: 13),
        ),
        const SizedBox(height: 12),
        if (isLoading) ...[
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: appUpdater.progress == 0 ? null : appUpdater.progress,
              minHeight: 6,
            ),
          ),
          const SizedBox(height: 12),
        ],
        Row(
          children: [
            Expanded(
              child: SizedBox(
                height: 50,
                child: OutlinedButton(
                  onPressed: () {
                    if (isLoading) {
                      appUpdater.cancel();
                    } else {
                      Navigator.of(context).pop();
                    }
                  },
                  child: Text(isLoading ? l10n.cancel : l10n.updateLater),
                ),
              ),
            ),
            if (!isLoading) ...[
              const SizedBox(width: 12),
              Expanded(
                child: SizedBox(
                  height: 50,
                  child: FilledButton.icon(
                    autofocus: true,
                    icon: const Icon(FluentIcons.arrow_download_20_filled),
                    label: Text(l10n.updateNow),
                    onPressed: () => unawaited(appUpdater.start()),
                  ),
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }
}
