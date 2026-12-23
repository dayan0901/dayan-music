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

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/main.dart';

/// Lets the user swipe [child] left for the next song and right for the
/// previous one.
class SwipeToSkip extends StatefulWidget {
  const SwipeToSkip({super.key, required this.child, this.enabled = true});

  final Widget child;
  final bool enabled;

  @override
  State<SwipeToSkip> createState() => _SwipeToSkipState();
}

class _SwipeToSkipState extends State<SwipeToSkip>
    with SingleTickerProviderStateMixin {
  static const _minVelocity = 500.0;

  /// Horizontal offset of the child in pixels.
  late final AnimationController _offset = AnimationController.unbounded(
    vsync: this,
    value: 0,
  );
  bool _isSkipping = false;

  @override
  void dispose() {
    _offset.dispose();
    super.dispose();
  }

  bool _canSkip(double direction) =>
      direction < 0 ? audioHandler.canSkipToNext : audioHandler.hasPrevious;

  void _onUpdate(DragUpdateDetails details) {
    if (_isSkipping) return;
    final next = _offset.value + details.delta.dx;
    // Resist when there is nothing to skip to.
    _offset.value += details.delta.dx * (_canSkip(next) ? 1 : 0.25);
  }

  Future<void> _onEnd(DragEndDetails details) async {
    if (_isSkipping) return;
    final width = context.size?.width ?? 300;
    final velocity = details.primaryVelocity ?? 0;
    final offset = _offset.value;
    final isFling =
        velocity.abs() > _minVelocity && velocity.sign == offset.sign;

    if (offset == 0 ||
        !_canSkip(offset) ||
        (!isFling && offset.abs() < width * 0.3)) {
      await _settle();
      return;
    }

    _isSkipping = true;
    unawaited(HapticFeedback.lightImpact());
    await _offset.animateTo(
      width * offset.sign,
      duration: const Duration(milliseconds: 140),
      curve: Curves.easeOut,
    );
    unawaited(
      offset < 0 ? audioHandler.skipToNext() : audioHandler.skipToPrevious(),
    );
    if (!mounted) return;
    // The new song slides in from the other side.
    _offset.value = -width * 0.5 * offset.sign;
    _isSkipping = false;
    await _settle();
  }

  Future<void> _settle() => _offset
      .animateTo(
        0,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
      )
      .orCancel
      .catchError((_) {});

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onHorizontalDragUpdate: _onUpdate,
      onHorizontalDragEnd: _onEnd,
      onHorizontalDragCancel: () => unawaited(_settle()),
      child: AnimatedBuilder(
        animation: _offset,
        builder: (context, child) {
          final width = MediaQuery.sizeOf(context).width;
          return Opacity(
            opacity: (1 - _offset.value.abs() / width).clamp(0.0, 1.0),
            child: Transform.translate(
              offset: Offset(_offset.value, 0),
              child: child,
            ),
          );
        },
        child: widget.child,
      ),
    );
  }
}
