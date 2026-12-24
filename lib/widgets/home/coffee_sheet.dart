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
import 'dart:math' as math;

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/services/appearance_service.dart';
import 'package:musify/services/support_service.dart';
import 'package:musify/utilities/flutter_toast.dart';
import 'package:musify/widgets/dayan_logo.dart';
import 'package:musify/widgets/skins/moving_glow.dart';
import 'package:musify/widgets/skins/playing_builder.dart';

/// Asks for a coffee. Closing it in any way counts as "Cancel".
Future<void> showCoffeeSheet(
  BuildContext context,
  SupportReminder reminder,
) async {
  // Stored before anything is tapped: an app that is closed now would
  // otherwise ask again every time it starts.
  await reminder.askLater();
  if (!context.mounted) return;
  final wasSent = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useRootNavigator: true,
    useSafeArea: true,
    clipBehavior: Clip.antiAlias,
    builder: (_) => CoffeeSheet(reminder),
  );
  if (wasSent != true) return;
  await reminder.neverAskAgain();
  if (context.mounted) {
    showToast(
      context,
      context.l10n!.coffeeThanks,
      icon: FluentIcons.heart_20_filled,
    );
  }
}

enum _Way { easypaisa, meezan, binance }

class CoffeeSheet extends StatefulWidget {
  const CoffeeSheet(this.reminder, {super.key});

  final SupportReminder reminder;

  @override
  State<CoffeeSheet> createState() => _CoffeeSheetState();
}

class _CoffeeSheetState extends State<CoffeeSheet> {
  _Way? _open;
  bool _remind = true;

  void _toggle(_Way way) {
    unawaited(HapticFeedback.selectionClick());
    setState(() => _open = _open == way ? null : way);
  }

  void _setRemind(bool remind) {
    setState(() => _remind = remind);
    unawaited(
      remind ? widget.reminder.askLater() : widget.reminder.neverAskAgain(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n!;
    final colors = Theme.of(context).colorScheme;

    return Stack(
      children: [
        const Positioned.fill(child: MovingGlow(strength: 0.8)),
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 22, 20, 8),
                child: Column(
                  children: [
                    const _Cup(),
                    const SizedBox(height: 14),
                    Text(
                      l10n.coffeeTitle,
                      textAlign: TextAlign.center,
                      style: appSkin.value.heading(28, colors.onSurface),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      l10n.coffeeText,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: colors.onSurfaceVariant,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 18),
                    _WayTile(
                      icon: FluentIcons.phone_24_regular,
                      title: 'Easypaisa',
                      subtitle: l10n.mobileAccount,
                      isOpen: _open == _Way.easypaisa,
                      onTap: () => _toggle(_Way.easypaisa),
                      details: [
                        (
                          label: l10n.mobileNumber,
                          value: SupportAccounts.easypaisa,
                        ),
                      ],
                      facts: [
                        (label: l10n.accountName, value: SupportAccounts.name),
                      ],
                    ),
                    _WayTile(
                      icon: FluentIcons.building_bank_24_regular,
                      title: 'Meezan Bank',
                      subtitle: l10n.bankTransfer,
                      isOpen: _open == _Way.meezan,
                      onTap: () => _toggle(_Way.meezan),
                      details: [
                        (
                          label: l10n.accountNumber,
                          value: SupportAccounts.meezanAccount,
                        ),
                        (label: 'IBAN', value: SupportAccounts.meezanIban),
                      ],
                      facts: [
                        (label: l10n.accountName, value: SupportAccounts.name),
                        (
                          label: l10n.branch,
                          value: SupportAccounts.meezanBranch,
                        ),
                      ],
                      qrCode: 'assets/support/meezan_qr.png',
                    ),
                    _WayTile(
                      icon: FluentIcons.money_24_regular,
                      title: 'Binance',
                      subtitle: 'USDT',
                      isOpen: _open == _Way.binance,
                      onTap: () => _toggle(_Way.binance),
                      details: [
                        (
                          label: l10n.walletAddress,
                          value: SupportAccounts.binanceAddress,
                        ),
                      ],
                      facts: [
                        (
                          label: l10n.network,
                          value: 'BSC, BNB Smart Chain (BEP20)',
                        ),
                      ],
                      qrCode: 'assets/support/binance_qr.png',
                      warning: l10n.binanceWarning,
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
              child: Column(
                children: [
                  CheckboxListTile(
                    value: _remind,
                    onChanged: (value) => _setRemind(value ?? false),
                    title: Text(
                      l10n.remindInAWeek,
                      style: TextStyle(color: colors.onSurface),
                    ),
                    controlAffinity: ListTileControlAffinity.leading,
                    contentPadding: EdgeInsets.zero,
                    visualDensity: VisualDensity.compact,
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Expanded(
                        child: SizedBox(
                          height: 50,
                          child: OutlinedButton(
                            onPressed: () => Navigator.of(context).pop(),
                            child: Text(l10n.cancel),
                          ),
                        ),
                      ),
                      // Only of use to someone who saw where to send it.
                      if (_open != null) ...[
                        const SizedBox(width: 12),
                        Expanded(
                          child: SizedBox(
                            height: 50,
                            child: FilledButton.icon(
                              icon: const Icon(FluentIcons.heart_20_filled),
                              label: Text(l10n.iSentIt),
                              onPressed: () => Navigator.of(context).pop(true),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// A way to pay that opens to show where the money goes.
class _WayTile extends StatelessWidget {
  const _WayTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.isOpen,
    required this.onTap,
    required this.details,
    required this.facts,
    this.qrCode,
    this.warning,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool isOpen;
  final VoidCallback onTap;

  /// To copy.
  final List<PaymentDetail> details;

  /// To compare with what the bank's app shows.
  final List<PaymentDetail> facts;
  final String? qrCode;
  final String? warning;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final skin = appSkin.value;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: skin.surface(colors, radius: skin.tileRadius),
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          children: [
            Semantics(
              expanded: isOpen,
              child: ListTile(
                onTap: onTap,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(skin.tileRadius),
                ),
                leading: Icon(icon, color: colors.primary),
                title: Text(
                  title,
                  style: TextStyle(
                    color: colors.onSurface,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text(
                  subtitle,
                  style: TextStyle(color: colors.onSurfaceVariant),
                ),
                trailing: AnimatedRotation(
                  turns: isOpen ? 0.5 : 0,
                  duration: const Duration(milliseconds: 250),
                  child: const Icon(FluentIcons.chevron_down_20_regular),
                ),
              ),
            ),
            AnimatedSize(
              duration: const Duration(milliseconds: 280),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: isOpen
                  ? _Details(
                      details: details,
                      facts: facts,
                      qrCode: qrCode,
                      warning: warning,
                    )
                  : const SizedBox(width: double.infinity),
            ),
          ],
        ),
      ),
    );
  }
}

class _Details extends StatefulWidget {
  const _Details({
    required this.details,
    required this.facts,
    required this.qrCode,
    required this.warning,
  });

  final List<PaymentDetail> details;
  final List<PaymentDetail> facts;
  final String? qrCode;
  final String? warning;

  @override
  State<_Details> createState() => _DetailsState();
}

class _DetailsState extends State<_Details> {
  @override
  void initState() {
    super.initState();
    // The last way would otherwise open below the edge of the screen. This
    // waits until it has its full height.
    Timer(const Duration(milliseconds: 380), () {
      if (!mounted) return;
      unawaited(
        Scrollable.ensureVisible(
          context,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOutCubic,
          alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n!;
    final colors = Theme.of(context).colorScheme;
    final small = TextStyle(color: colors.onSurfaceVariant, fontSize: 13);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final fact in widget.facts)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _Value(fact),
            ),
          for (final detail in widget.details)
            Row(
              children: [
                Expanded(child: _Value(detail)),
                _CopyButton(detail),
              ],
            ),
          if (widget.warning != null) ...[
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  FluentIcons.warning_20_regular,
                  size: 18,
                  color: colors.primary,
                ),
                const SizedBox(width: 8),
                Expanded(child: Text(widget.warning!, style: small)),
              ],
            ),
          ],
          if (widget.qrCode != null) ...[
            const SizedBox(height: 14),
            Center(
              child: Column(
                children: [
                  Container(
                    // White around a code is part of it.
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Image.asset(
                      widget.qrCode!,
                      width: 150,
                      height: 150,
                      semanticLabel: 'QR',
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(l10n.scanToPay, style: small),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Value extends StatelessWidget {
  const _Value(this.detail);

  final PaymentDetail detail;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          detail.label,
          style: TextStyle(color: colors.onSurfaceVariant, fontSize: 12.5),
        ),
        Text(
          detail.value,
          // Numbers read from the left in every language.
          textDirection: TextDirection.ltr,
          style: TextStyle(
            color: colors.onSurface,
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}

/// Shows that it worked by itself: a message would be hidden by the sheet.
class _CopyButton extends StatefulWidget {
  const _CopyButton(this.detail);

  final PaymentDetail detail;

  @override
  State<_CopyButton> createState() => _CopyButtonState();
}

class _CopyButtonState extends State<_CopyButton> {
  Timer? _back;

  @override
  void dispose() {
    _back?.cancel();
    super.dispose();
  }

  void _copy() {
    unawaited(Clipboard.setData(ClipboardData(text: widget.detail.value)));
    unawaited(HapticFeedback.lightImpact());
    _back?.cancel();
    setState(() {
      _back = Timer(const Duration(seconds: 2), () {
        setState(() => _back = null);
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n!;
    final isCopied = _back != null;
    return IconButton.filledTonal(
      tooltip: isCopied ? l10n.copied : l10n.copyValue(widget.detail.label),
      icon: Icon(
        isCopied
            ? FluentIcons.checkmark_24_filled
            : FluentIcons.copy_24_regular,
      ),
      onPressed: _copy,
    );
  }
}

/// A steaming cup with the logo.
class _Cup extends StatelessWidget {
  const _Cup();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ExcludeSemantics(
      child: SizedBox(
        width: 132,
        height: 116,
        child: Stack(
          children: [
            Positioned.fill(
              child: LoopingAnimation(
                isActive: !MediaQuery.disableAnimationsOf(context),
                period: const Duration(seconds: 3),
                builder: (context, value, _) => CustomPaint(
                  painter: _CupPainter(value, colors.onSurface, colors.primary),
                ),
              ),
            ),
            const Positioned(left: 43, top: 58, child: _CupMark()),
          ],
        ),
      ),
    );
  }
}

/// The logo in a colour that can be read on the light cup.
class _CupMark extends StatelessWidget {
  const _CupMark();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Theme(
      data: theme.copyWith(
        colorScheme: theme.colorScheme.copyWith(
          primary: Color.lerp(theme.colorScheme.primary, Colors.black, 0.35),
        ),
      ),
      child: const DayanMark(size: 28),
    );
  }
}

class _CupPainter extends CustomPainter {
  const _CupPainter(this.value, this.cup, this.steam);

  final double value;
  final Color cup;
  final Color steam;

  @override
  void paint(Canvas canvas, Size size) {
    final body = Paint()..color = cup;
    canvas
      ..drawRRect(
        RRect.fromLTRBAndCorners(
          22,
          46,
          94,
          100, //
          topLeft: const Radius.circular(6),
          topRight: const Radius.circular(6),
          bottomLeft: const Radius.circular(26),
          bottomRight: const Radius.circular(26),
        ),
        body,
      )
      ..drawArc(
        const Rect.fromLTWH(80, 54, 30, 28),
        -math.pi / 2,
        math.pi,
        false,
        Paint()
          ..color = cup
          ..style = PaintingStyle.stroke
          ..strokeWidth = 8,
      )
      ..drawRRect(
        RRect.fromLTRBR(10, 105, 106, 112, const Radius.circular(4)),
        Paint()..color = cup.withValues(alpha: 0.7),
      );

    // Three wisps, each a third of a turn after the one before.
    for (var i = 0; i < 3; i++) {
      final time = (value + i / 3) % 1;
      final path = Path();
      for (var step = 0; step <= 12; step++) {
        final rise = step / 12;
        final x =
            40 + i * 18 + math.sin((rise * 1.4 + time) * 2 * math.pi) * 3.5;
        final y = 38 - rise * 24 - time * 8;
        step == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = steam.withValues(alpha: math.sin(time * math.pi) * 0.9)
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = 4,
      );
    }
  }

  @override
  bool shouldRepaint(_CupPainter oldDelegate) =>
      oldDelegate.value != value ||
      oldDelegate.cup != cup ||
      oldDelegate.steam != steam;
}
