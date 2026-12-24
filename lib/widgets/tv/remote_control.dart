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

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Makes the whole app usable with the arrows and OK of a remote control.
///
/// A glowing frame shows what is selected. It is drawn above the app and
/// follows the focus, so no button has to know about televisions.
class RemoteControl extends StatefulWidget {
  const RemoteControl({super.key, required this.child});

  final Widget child;

  /// Old televisions cut off a little at the edges.
  static const safeArea = EdgeInsets.symmetric(horizontal: 22, vertical: 12);

  @override
  State<RemoteControl> createState() => _RemoteControlState();
}

class _RemoteControlState extends State<RemoteControl>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_onTick);
  final _frame = ValueNotifier<Rect?>(null);
  final _stackKey = GlobalKey();
  final _policy = ReadingOrderTraversalPolicy(requestFocusCallback: _select);
  Timer? _firstSelection;
  Duration _lastTick = Duration.zero;

  @override
  void initState() {
    super.initState();
    FocusManager.instance
      ..highlightStrategy = FocusHighlightStrategy.alwaysTraditional
      ..addListener(_onFocusChange);
    WidgetsBinding.instance.addPostFrameCallback(_afterFrame);
  }

  @override
  void dispose() {
    FocusManager.instance
      ..highlightStrategy = FocusHighlightStrategy.automatic
      ..removeListener(_onFocusChange);
    _firstSelection?.cancel();
    _ticker.dispose();
    _frame.dispose();
    super.dispose();
  }

  /// Moves the selection and brings it smoothly to the middle of its lists.
  static void _select(
    FocusNode node, {
    ScrollPositionAlignmentPolicy? alignmentPolicy,
    double? alignment,
    Duration? duration,
    Curve? curve,
  }) {
    node.requestFocus();
    final target = node.context?.findRenderObject();
    if (target == null) return;
    // Every list around it moves the part of itself that holds the target.
    var part = target;
    var scrollable = Scrollable.maybeOf(node.context!);
    while (scrollable != null) {
      final position = scrollable.position;
      // The pages of a page view are no list to move through.
      if (position is! PageMetrics &&
          position.physics is! NeverScrollableScrollPhysics) {
        unawaited(
          position.ensureVisible(
            part,
            targetRenderObject: target,
            alignment: 0.5,
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
          ),
        );
      }
      part = scrollable.context.findRenderObject() ?? part;
      scrollable = Scrollable.maybeOf(scrollable.context);
    }
  }

  void _onFocusChange() {
    _firstSelection?.cancel();
    if (FocusManager.instance.primaryFocus is! FocusScopeNode) return;
    // A new page or menu selects its first button by itself.
    _firstSelection = Timer(const Duration(milliseconds: 450), () {
      final focus = FocusManager.instance.primaryFocus;
      if (mounted && focus is FocusScopeNode && focus.context != null) {
        _policy.next(focus);
      }
    });
  }

  EditableTextState? get _textField => FocusManager
      .instance
      .primaryFocus
      ?.context
      ?.findAncestorStateOfType<EditableTextState>();

  /// Text fields keep the arrows for their cursor, which would be a trap.
  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final direction = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowUp => TraversalDirection.up,
      LogicalKeyboardKey.arrowDown => TraversalDirection.down,
      _ => null,
    };
    final isOk =
        event.logicalKey == LogicalKeyboardKey.select ||
        event.logicalKey == LogicalKeyboardKey.gameButtonA;
    if (direction == null && !isOk) return KeyEventResult.ignored;

    final field = _textField;
    if (field == null) return KeyEventResult.ignored;
    if (direction != null) {
      FocusManager.instance.primaryFocus?.focusInDirection(direction);
    } else {
      field.requestKeyboard();
    }
    return KeyEventResult.handled;
  }

  /// A text field is framed as a whole and not only its text.
  static BuildContext? _frameContext(BuildContext? context) {
    if (context?.findAncestorStateOfType<EditableTextState>() == null) {
      return context;
    }
    BuildContext? field;
    context!.visitAncestorElements((element) {
      if (element.widget is TextField) field = element;
      if (element.widget is SearchBar) field = element;
      return element.widget is! SearchBar && element.widget is! Scaffold;
    });
    return field ?? context;
  }

  /// Where the frame belongs, or null when nothing is selected.
  Rect? _findTarget() {
    final focus = FocusManager.instance.primaryFocus;
    if (focus == null || focus is FocusScopeNode) return null;
    final area = _stackKey.currentContext?.findRenderObject();
    final box = _frameContext(focus.context)?.findRenderObject();
    if (area is! RenderBox ||
        box is! RenderBox ||
        !box.attached ||
        !box.hasSize ||
        !area.attached) {
      return null;
    }
    final rect = MatrixUtils.transformRect(
      box.getTransformTo(area),
      Offset.zero & box.size,
    );
    if (!rect.isFinite || rect.isEmpty) return null;
    final isWholePage =
        rect.width > area.size.width * 0.9 &&
        rect.height > area.size.height * 0.8;
    return isWholePage ? null : rect;
  }

  /// Looks after each frame that is drawn anyway, which also notices lists
  /// that move below the frame.
  void _afterFrame(Duration _) {
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback(_afterFrame);
    if (_ticker.isActive) return;
    if (_findTarget() == _frame.value) return;
    _lastTick = Duration.zero;
    unawaited(_ticker.start());
  }

  void _onTick(Duration elapsed) {
    final target = _findTarget();
    final current = _frame.value;
    final seconds = (elapsed - _lastTick).inMicroseconds / 1e6;
    _lastTick = elapsed;
    if (target == null || current == null) {
      _frame.value = target;
      _ticker.stop();
      return;
    }
    final next = Rect.lerp(current, target, 1 - math.exp(-seconds * 24))!;
    final distance =
        (next.topLeft - target.topLeft).distance +
        (next.bottomRight - target.bottomRight).distance;
    if (distance < 0.6) {
      _frame.value = target;
      _ticker.stop();
    } else {
      _frame.value = next;
    }
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return MediaQuery(
      data: media.copyWith(
        navigationMode: NavigationMode.directional,
        padding: RemoteControl.safeArea,
        viewPadding: RemoteControl.safeArea,
      ),
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: _onKey,
        child: FocusTraversalGroup(
          policy: _policy,
          child: Stack(
            key: _stackKey,
            fit: StackFit.expand,
            children: [
              widget.child,
              IgnorePointer(
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: _SelectionPainter(
                      _frame,
                      Theme.of(context).colorScheme.primary,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SelectionPainter extends CustomPainter {
  _SelectionPainter(this.frame, this.color) : super(repaint: frame);

  final ValueNotifier<Rect?> frame;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = frame.value;
    if (rect == null) return;
    final outline = rect.inflate(3);
    // Small buttons are round, everything else has rounded corners.
    final radius = outline.shortestSide < 72 && outline.longestSide < 90
        ? outline.shortestSide / 2
        : math.min<double>(18, outline.shortestSide / 2);
    final shape = RRect.fromRectAndRadius(outline, Radius.circular(radius));
    canvas
      ..drawRRect(
        shape,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 9
          ..color = color.withValues(alpha: 0.45)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7),
      )
      ..drawRRect(
        shape,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..color = Colors.white,
      );
  }

  @override
  bool shouldRepaint(_SelectionPainter old) =>
      old.color != color || old.frame != frame;
}
