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
import 'package:flutter/services.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/services/appearance_service.dart';
import 'package:musify/utilities/platform_utils.dart';
import 'package:musify/widgets/skins/playing_builder.dart';

/// Places in the app that the tour points at.
enum TourSpot { sections, search, friends, library }

final _spots = <TourSpot, GlobalKey>{};

/// Marks [child] as a place the tour can point at.
class TourTarget extends StatelessWidget {
  const TourTarget({super.key, required this.spot, required this.child});

  final TourSpot spot;
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      KeyedSubtree(key: _spots.putIfAbsent(spot, GlobalKey.new), child: child);
}

const _tourKey = 'tourSeen';

bool get isTourSeen => Hive.box('settings').get(_tourKey) == true;

/// Shows new users around. Ends with the last step or "Skip".
Future<void> showTour(BuildContext context) async {
  await Hive.box('settings').put(_tourKey, true);
  if (!context.mounted) return;
  await Navigator.of(context, rootNavigator: true).push(
    PageRouteBuilder<void>(
      opaque: false,
      transitionDuration: const Duration(milliseconds: 350),
      transitionsBuilder: (_, animation, _, child) =>
          FadeTransition(opacity: animation, child: child),
      pageBuilder: (_, _, _) => const _Tour(),
    ),
  );
}

class _Step {
  const _Step(this.icon, this.title, this.text, {this.spot, this.picture});

  final IconData icon;
  final String title;
  final String text;

  /// What is lit up; without one, [picture] shows where to look.
  final TourSpot? spot;
  final Widget? picture;
}

class _Tour extends StatefulWidget {
  const _Tour();

  @override
  State<_Tour> createState() => _TourState();
}

class _TourState extends State<_Tour> {
  int _index = 0;

  List<_Step> _steps(BuildContext context) {
    final l10n = context.l10n!;
    return [
      _Step(
        FluentIcons.search_24_filled,
        l10n.tourSearch,
        l10n.tourSearchText,
        spot: TourSpot.search,
      ),
      _Step(
        FluentIcons.headphones_24_filled,
        l10n.tourSections,
        l10n.tourSectionsText,
        spot: TourSpot.sections,
      ),
      if (!isWeb)
        _Step(
          FluentIcons.arrow_download_24_filled,
          l10n.tourDownload,
          l10n.tourDownloadText,
          picture: const _PlayerPicture(),
        ),
      _Step(
        FluentIcons.book_24_filled,
        l10n.tourLibrary,
        isWeb ? l10n.tourLibraryTextWeb : l10n.tourLibraryText,
        spot: TourSpot.library,
      ),
      _Step(
        FluentIcons.people_add_24_filled,
        l10n.tourFriend,
        l10n.tourFriendText,
        spot: TourSpot.friends,
      ),
      _Step(
        FluentIcons.people_24_filled,
        l10n.tourTogether,
        l10n.tourTogetherText,
        picture: const _TogetherPicture(),
      ),
    ];
  }

  Rect? _rectOf(TourSpot? spot) {
    if (spot == null) return null;
    final box = _spots[spot]?.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    final rect = box.localToGlobal(Offset.zero) & box.size;
    final screen = Offset.zero & MediaQuery.sizeOf(context);
    return screen.overlaps(rect) ? rect.inflate(6).intersect(screen) : null;
  }

  void _next(int count) {
    unawaited(HapticFeedback.selectionClick());
    if (_index == count - 1) {
      Navigator.of(context).pop();
    } else {
      setState(() => _index++);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n!;
    final colors = Theme.of(context).colorScheme;
    final steps = _steps(context);
    final step = steps[_index];
    final size = MediaQuery.sizeOf(context);
    final target = _rectOf(step.spot);
    // Away from what is lit up, so that both can be seen.
    final isTargetBelow = target != null && target.center.dy > size.height / 2;

    return Material(
      type: MaterialType.transparency,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _next(steps.length),
        child: Stack(
          children: [
            Positioned.fill(
              child: TweenAnimationBuilder<Rect?>(
                tween: RectTween(
                  end:
                      target ??
                      Rect.fromCenter(
                        center: size.center(Offset.zero),
                        width: 0,
                        height: 0,
                      ),
                ),
                duration: const Duration(milliseconds: 480),
                curve: Curves.easeInOutCubic,
                builder: (context, rect, _) => LoopingAnimation(
                  isActive: true,
                  period: const Duration(milliseconds: 1700),
                  builder: (context, value, _) => CustomPaint(
                    painter: _SpotPainter(
                      rect ?? Rect.zero,
                      value,
                      colors.primary,
                    ),
                  ),
                ),
              ),
            ),
            SafeArea(
              child: Align(
                alignment: AlignmentDirectional.topEnd,
                child: Padding(
                  // Below the button that adds friends.
                  padding: EdgeInsets.fromLTRB(
                    16,
                    step.spot == TourSpot.friends ? 60 : 10,
                    16,
                    0,
                  ),
                  child: FilledButton.tonal(
                    onPressed: () => Navigator.of(context).pop(),
                    child: Text(l10n.skipAll),
                  ),
                ),
              ),
            ),
            AnimatedAlign(
              duration: const Duration(milliseconds: 480),
              curve: Curves.easeInOutCubic,
              alignment: target == null
                  ? Alignment.center
                  : isTargetBelow
                  ? const Alignment(0, 0.5)
                  : const Alignment(0, 0.1),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: _buildCard(context, step, steps.length),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCard(BuildContext context, _Step step, int count) {
    final l10n = context.l10n!;
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.surfaceContainerHigh,
      elevation: 12,
      borderRadius: BorderRadius.circular(28),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 22, 22, 16),
        child: AnimatedSize(
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOutCubic,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 300),
            child: Column(
              key: ValueKey(_index),
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (step.picture case final picture?) ...[
                  picture,
                  const SizedBox(height: 18),
                ],
                Row(
                  children: [
                    CircleAvatar(
                      radius: 22,
                      backgroundColor: colors.primary,
                      child: Icon(step.icon, color: colors.onPrimary),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Text(
                        step.title,
                        style: appSkin.value.heading(22, colors.onSurface),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  step.text,
                  style: TextStyle(
                    color: colors.onSurfaceVariant,
                    fontSize: 15.5,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    for (var i = 0; i < count; i++)
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 300),
                        margin: const EdgeInsetsDirectional.only(end: 5),
                        width: i == _index ? 20 : 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: i <= _index
                              ? colors.primary
                              : colors.outlineVariant,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    const Spacer(),
                    FilledButton(
                      autofocus: true,
                      onPressed: () => _next(count),
                      child: Text(
                        _index == count - 1
                            ? l10n.startListening
                            : l10n.continueLabel,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Darkens the app except for one place, which has a pulsing ring.
class _SpotPainter extends CustomPainter {
  const _SpotPainter(this.rect, this.value, this.color);

  final Rect rect;
  final double value;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final shade = Paint()..color = Colors.black.withValues(alpha: 0.72);
    if (rect.isEmpty) {
      canvas.drawRect(Offset.zero & size, shade);
      return;
    }
    final radius = Radius.circular((rect.shortestSide / 2).clamp(0, 26));
    final hole = RRect.fromRectAndRadius(rect, radius);
    canvas
      ..drawPath(
        Path()
          ..fillType = PathFillType.evenOdd
          ..addRect(Offset.zero & size)
          ..addRRect(hole),
        shade,
      )
      ..drawRRect(
        hole,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5
          ..color = color,
      )
      ..drawRRect(
        hole.inflate(14 * value),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5
          ..color = color.withValues(alpha: 1 - value),
      );
  }

  @override
  bool shouldRepaint(_SpotPainter old) =>
      old.rect != rect || old.value != value || old.color != color;
}

/// The buttons of the player, with the one for downloads lit up.
class _PlayerPicture extends StatelessWidget {
  const _PlayerPicture();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ExcludeSemantics(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 10),
        decoration: BoxDecoration(
          color: colors.surfaceContainerLowest,
          borderRadius: BorderRadius.circular(20),
        ),
        child: LoopingAnimation(
          isActive: true,
          period: const Duration(milliseconds: 1500),
          builder: (context, value, _) => Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: colors.primary,
                  boxShadow: [
                    BoxShadow(
                      color: colors.primary.withValues(
                        alpha: 0.6 * (1 - value),
                      ),
                      spreadRadius: 12 * value,
                    ),
                  ],
                ),
                child: Icon(
                  FluentIcons.arrow_download_24_regular,
                  color: colors.onPrimary,
                ),
              ),
              for (final icon in const [
                FluentIcons.timer_24_regular,
                FluentIcons.add_24_regular,
                FluentIcons.text_quote_24_regular,
              ])
                Icon(icon, color: colors.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}

/// Two phones that move to the same beat.
class _TogetherPicture extends StatelessWidget {
  const _TogetherPicture();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    Widget phone(Color color) => Container(
      width: 62,
      height: 104,
      decoration: BoxDecoration(
        color: colors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color, width: 2.5),
      ),
      alignment: Alignment.center,
      child: MusicBars(color: color, size: const Size(34, 30), isActive: true),
    );
    return ExcludeSemantics(
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          phone(colors.primary),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: Icon(
              FluentIcons.heart_24_filled,
              color: colors.primary,
              size: 30,
            ),
          ),
          phone(colors.tertiary),
        ],
      ),
    );
  }
}
