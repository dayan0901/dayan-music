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

import 'package:lottie/lottie.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/main.dart';

/// Plays the Dayan logo animation over [child] once per app start.
///
/// Returning from the background keeps the process alive and does not replay
/// it. [child] is built underneath straight away, so the home screen is
/// already loading while the animation runs.
class StartupAnimation extends StatefulWidget {
  const StartupAnimation({super.key, required this.child});

  static const asset = 'assets/animations/dayan_startup.json';

  final Widget child;

  @override
  State<StartupAnimation> createState() => _StartupAnimationState();
}

/// Lives as long as the process, so rebuilding the app does not replay it.
bool _hasPlayed = false;

class _StartupAnimationState extends State<StartupAnimation>
    with TickerProviderStateMixin {
  /// Never leave the user behind a black screen if the asset fails to load.
  static const _loadTimeout = Duration(seconds: 2);

  late final AnimationController _logo = AnimationController(vsync: this);
  late final AnimationController _reveal = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 450),
    value: _hasPlayed ? 1 : 0,
  );
  late final Animation<double> _curve = CurvedAnimation(
    parent: _reveal,
    curve: Curves.easeOutQuart,
  );
  Timer? _timeout;
  late bool _showLogo = !_hasPlayed;

  @override
  void initState() {
    super.initState();
    if (_showLogo) _timeout = Timer(_loadTimeout, _finish);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_showLogo && MediaQuery.disableAnimationsOf(context)) _finish();
  }

  @override
  void dispose() {
    _timeout?.cancel();
    _logo.dispose();
    _reveal.dispose();
    super.dispose();
  }

  void _play(LottieComposition composition) {
    if (!mounted || !_showLogo) return;
    _timeout?.cancel();
    _logo
      ..duration = composition.duration
      ..forward().whenComplete(_finish);
  }

  void _finish() {
    if (!mounted || !_showLogo) return;
    _timeout?.cancel();
    _hasPlayed = true;
    // Waits a frame because this can run while the tree is being built.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() => _showLogo = false);
      _reveal.forward();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: Colors.black,
      child: Stack(
        fit: StackFit.expand,
        children: [
          FadeTransition(
            opacity: _curve,
            child: ScaleTransition(
              scale: Tween<double>(begin: 0.93, end: 1).animate(_curve),
              child: widget.child,
            ),
          ),
          if (_showLogo)
            AbsorbPointer(
              child: ColoredBox(
                color: Colors.black,
                child: RepaintBoundary(
                  child: Lottie.asset(
                    StartupAnimation.asset,
                    controller: _logo,
                    fit: BoxFit.cover,
                    frameRate: FrameRate.max,
                    onLoaded: _play,
                    errorBuilder: (_, error, stackTrace) {
                      logger.log(
                        'Startup animation failed',
                        error: error,
                        stackTrace: stackTrace,
                      );
                      _finish();
                      return const SizedBox.shrink();
                    },
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
