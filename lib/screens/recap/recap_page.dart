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
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/main.dart';
import 'package:musify/services/appearance_service.dart';
import 'package:musify/services/monthly_recap.dart';
import 'package:musify/utilities/flutter_toast.dart';
import 'package:musify/utilities/shared_image.dart';
import 'package:musify/widgets/dayan_logo.dart';
import 'package:musify/widgets/skins/moving_glow.dart';
import 'package:share_plus/share_plus.dart';

Future<void> openRecap(BuildContext context, MonthlyRecap recap) {
  markRecapSeen(recap.monthKey);
  return Navigator.of(context, rootNavigator: true).push(
    PageRouteBuilder<void>(
      transitionDuration: const Duration(milliseconds: 450),
      transitionsBuilder: (_, animation, _, child) =>
          FadeTransition(opacity: animation, child: child),
      pageBuilder: (_, _, _) => RecapPage(recap: recap),
    ),
  );
}

String recapMonth(BuildContext context, MonthlyRecap recap) =>
    DateFormat.MMMM(Localizations.localeOf(context).toString())
        .format(recap.month);

/// The last month as flash cards. The user guesses before each answer.
class RecapPage extends StatefulWidget {
  const RecapPage({super.key, required this.recap});

  final MonthlyRecap recap;

  @override
  State<RecapPage> createState() => _RecapPageState();
}

class _RecapPageState extends State<RecapPage> {
  final _pages = PageController();
  final _shareKey = GlobalKey();
  int _page = 0;

  /// What was chosen on each card with a question.
  final Map<String, int> _guesses = {};

  MonthlyRecap get _recap => widget.recap;

  late final List<(String, WidgetBuilder)> _cards = [
    ('start', _buildStart),
    if (_recap.minutesQuestion != null) ('minutes', _buildMinutes),
    if (_recap.artistQuestion != null) ('artist', _buildArtist),
    if (_recap.songQuestion != null) ('song', _buildSong),
    ('kind', _buildKind),
    ('end', _buildEnd),
  ];

  int _answerOf(String id) => switch (id) {
    'minutes' => _recap.minutesQuestion!.answer,
    'artist' => _recap.artistQuestion!.answer,
    'song' => _recap.songQuestion!.answer,
    _ => -1,
  };

  int get _questions => _cards.where((card) => _answerOf(card.$1) >= 0).length;
  int get _score => _guesses.entries
      .where((guess) => guess.value == _answerOf(guess.key))
      .length;

  bool get _isQuestionOpen {
    final id = _cards[_page].$1;
    return _answerOf(id) >= 0 && !_guesses.containsKey(id);
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _next() {
    if (_page == _cards.length - 1) {
      Navigator.of(context).pop();
      return;
    }
    unawaited(HapticFeedback.selectionClick());
    unawaited(
      _pages.nextPage(
        duration: const Duration(milliseconds: 420),
        curve: Curves.easeOutCubic,
      ),
    );
  }

  void _guess(String id, int choice) {
    if (_guesses.containsKey(id)) return;
    setState(() => _guesses[id] = choice);
    unawaited(
      choice == _answerOf(id)
          ? HapticFeedback.mediumImpact()
          : HapticFeedback.lightImpact(),
    );
  }

  Future<void> _share() async {
    final l10n = context.l10n!;
    try {
      final boundary =
          _shareKey.currentContext?.findRenderObject()
              as RenderRepaintBoundary?;
      if (boundary == null) return;
      final image = await boundary.toImage(pixelRatio: 3);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      if (data == null) return;
      final name = 'dayan-${_recap.monthKey}.png';
      final file = await imageToShare(data.buffer.asUint8List(), name);
      await SharePlus.instance.share(
        ShareParams(files: [file], fileNameOverrides: [name]),
      );
    } catch (e, stackTrace) {
      logger.log('Recap not shared', error: e, stackTrace: stackTrace);
      if (mounted) showToast(context, l10n.error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n!;
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      body: Stack(
        fit: StackFit.expand,
        children: [
          const MovingGlow(),
          SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 8, 0),
                  child: Row(
                    children: [
                      for (var i = 0; i < _cards.length; i++)
                        Expanded(
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 300),
                            height: 4,
                            margin: const EdgeInsets.only(right: 5),
                            decoration: BoxDecoration(
                              color: i <= _page
                                  ? colors.primary
                                  : colors.outlineVariant,
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ),
                      IconButton(
                        tooltip: MaterialLocalizations.of(context)
                            .closeButtonTooltip,
                        icon: const Icon(FluentIcons.dismiss_24_regular),
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: PageView.builder(
                    controller: _pages,
                    physics: _isQuestionOpen
                        ? const NeverScrollableScrollPhysics()
                        : null,
                    itemCount: _cards.length,
                    onPageChanged: (page) => setState(() => _page = page),
                    itemBuilder: (context, index) => Center(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 24,
                          vertical: 12,
                        ),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 460),
                          child: _cards[index].$2(context),
                        ),
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 4, 24, 20),
                  child: SizedBox(
                    width: double.infinity,
                    height: 52,
                    child: _isQuestionOpen
                        ? TextButton(
                            onPressed: () => _guess(_cards[_page].$1, -1),
                            child: Text(l10n.recapTellMe),
                          )
                        : FilledButton(
                            onPressed: _next,
                            child: Text(
                              _page == _cards.length - 1
                                  ? l10n.recapDone
                                  : l10n.continueLabel,
                            ),
                          ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _heading(String text, {double size = 32}) {
    final colors = Theme.of(context).colorScheme;
    return Text(
      text,
      textAlign: TextAlign.center,
      style: appSkin.value.heading(size, colors.onSurface),
    );
  }

  Widget _note(String text) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Text(
      text,
      textAlign: TextAlign.center,
      style: TextStyle(
        fontSize: 16,
        height: 1.4,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    ),
  );

  Widget _buildStart(BuildContext context) => Column(
    children: [
      const DayanMark(size: 92),
      const SizedBox(height: 28),
      _heading(context.l10n!.recapTitle(recapMonth(context, _recap)), size: 38),
      _note(context.l10n!.recapIntro),
    ],
  );

  /// Right, wrong, or that the answer was only asked for.
  Widget _verdict(String id) {
    final l10n = context.l10n!;
    final guess = _guesses[id];
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 350),
      switchInCurve: Curves.easeOutBack,
      transitionBuilder: (child, animation) => ScaleTransition(
        scale: animation,
        child: FadeTransition(opacity: animation, child: child),
      ),
      child: guess == null
          ? const SizedBox(height: 46)
          : SizedBox(
              key: ValueKey(guess),
              height: 46,
              child: Center(
                child: Text(
                  guess == _answerOf(id)
                      ? l10n.recapRight
                      : guess < 0
                      ? l10n.recapHereItIs
                      : l10n.recapWrong,
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ),
              ),
            ),
    );
  }

  String _number(int number) =>
      NumberFormat.decimalPattern(Localizations.localeOf(context).toString())
          .format(number);

  Widget _buildMinutes(BuildContext context) {
    final l10n = context.l10n!;
    final question = _recap.minutesQuestion!;
    final before = _recap.minutesBefore;
    final isOpen = !_guesses.containsKey('minutes');
    return Column(
      children: [
        _heading(l10n.recapAskMinutes),
        _verdict('minutes'),
        for (final (index, minutes) in question.options.indexed)
          _Option(
            state: _stateOf('minutes', index),
            onTap: () => _guess('minutes', index),
            child: Text(
              l10n.recapMinutes(_number(minutes)),
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
            ),
          ),
        if (!isOpen && before != null && before > 0)
          _note(
            _recap.minutes >= before
                ? l10n.recapMore(_recap.minutes - before)
                : l10n.recapLess(before - _recap.minutes),
          ),
      ],
    );
  }

  Widget _buildArtist(BuildContext context) => Column(
    children: [
      _heading(context.l10n!.recapAskArtist),
      _verdict('artist'),
      for (final (index, artist) in _recap.artistQuestion!.options.indexed)
        _Option(
          state: _stateOf('artist', index),
          onTap: () => _guess('artist', index),
          child: Text(
            artist,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
          ),
        ),
    ],
  );

  Widget _buildSong(BuildContext context) {
    final options = _recap.songQuestion!.options;
    return Column(
      children: [
        _heading(context.l10n!.recapAskSong),
        _verdict('song'),
        for (final (index, song) in options.indexed)
          _Option(
            state: _stateOf('song', index),
            onTap: () => _guess('song', index),
            child: Row(
              children: [
                _cover(song, 54),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${song['title']}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        _guesses.containsKey('song')
                            ? context.l10n!.recapPlays(
                                song['playCount'] is int
                                    ? song['playCount'] as int
                                    : 0,
                              )
                            : '${song['artist']}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildKind(BuildContext context) {
    final l10n = context.l10n!;
    final colors = Theme.of(context).colorScheme;
    final (icon, title, text) = switch (_recap.kind) {
      ListenerKind.loyal => (
        FluentIcons.heart_24_filled,
        l10n.kindLoyal,
        l10n.kindLoyalNote(_recap.artists.first),
      ),
      ListenerKind.explorer => (
        FluentIcons.compass_northwest_24_filled,
        l10n.kindExplorer,
        l10n.kindExplorerNote(_recap.artists.length),
      ),
      ListenerKind.repeater => (
        FluentIcons.arrow_repeat_all_24_filled,
        l10n.kindRepeater,
        l10n.kindRepeaterNote('${_recap.songs.first['title']}'),
      ),
      ListenerKind.balanced => (
        FluentIcons.headphones_24_filled,
        l10n.kindBalanced,
        l10n.kindBalancedNote,
      ),
    };
    return Column(
      children: [
        TweenAnimationBuilder<double>(
          tween: Tween(begin: 0.4, end: 1),
          duration: const Duration(milliseconds: 700),
          curve: Curves.elasticOut,
          builder: (_, value, child) =>
              Transform.scale(scale: value, child: child),
          child: CircleAvatar(
            radius: 58,
            backgroundColor: colors.primaryContainer,
            child: Icon(icon, size: 56, color: colors.onPrimaryContainer),
          ),
        ),
        const SizedBox(height: 26),
        Text(
          l10n.recapYouAre,
          style: TextStyle(fontSize: 16, color: colors.onSurfaceVariant),
        ),
        const SizedBox(height: 4),
        _heading(title, size: 36),
        _note(text),
      ],
    );
  }

  Widget _buildEnd(BuildContext context) {
    final l10n = context.l10n!;
    final colors = Theme.of(context).colorScheme;
    return Column(
      children: [
        RepaintBoundary(
          key: _shareKey,
          child: Container(
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [colors.primaryContainer, colors.surfaceContainerHigh],
              ),
              borderRadius: BorderRadius.circular(26),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const DayanMark(size: 24),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        l10n.recapTitle(recapMonth(context, _recap)),
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 17,
                          color: colors.onSurface,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Text(
                  l10n.recapMinutes(_number(_recap.minutes)),
                  style: appSkin.value.heading(30, colors.primary),
                ),
                const SizedBox(height: 14),
                for (final (index, song) in _recap.songs.take(5).indexed)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 24,
                          child: Text(
                            '${index + 1}',
                            style: TextStyle(
                              color: colors.primary,
                              fontWeight: FontWeight.w800,
                              fontSize: 16,
                            ),
                          ),
                        ),
                        _cover(song, 42),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${song['title']}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: colors.onSurface,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                '${song['artist']}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: colors.onSurfaceVariant,
                                  fontSize: 12.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (_questions > 0) _note(l10n.recapScore(_score, _questions)),
        const SizedBox(height: 14),
        OutlinedButton.icon(
          icon: const Icon(FluentIcons.share_24_regular, size: 20),
          label: Text(l10n.shareRecap),
          onPressed: _share,
        ),
      ],
    );
  }

  Widget _cover(Map<String, dynamic> song, double size) => ClipRRect(
    borderRadius: BorderRadius.circular(10),
    child: SizedBox.square(
      dimension: size,
      child: CachedNetworkImage(
        imageUrl: '${song['lowResImage'] ?? song['image'] ?? ''}',
        fit: BoxFit.cover,
        errorWidget: (_, _, _) => ColoredBox(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          child: const Icon(FluentIcons.music_note_1_24_regular),
        ),
      ),
    ),
  );

  _OptionState _stateOf(String id, int index) {
    final guess = _guesses[id];
    if (guess == null) return _OptionState.open;
    if (index == _answerOf(id)) return _OptionState.right;
    return index == guess ? _OptionState.wrong : _OptionState.other;
  }
}

enum _OptionState { open, right, wrong, other }

class _Option extends StatelessWidget {
  const _Option({
    required this.state,
    required this.onTap,
    required this.child,
  });

  final _OptionState state;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final (background, foreground) = switch (state) {
      _OptionState.right => (colors.primary, colors.onPrimary),
      _OptionState.wrong => (colors.errorContainer, colors.onErrorContainer),
      _ => (
        colors.surfaceContainerHighest.withValues(alpha: 0.85),
        colors.onSurface,
      ),
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: AnimatedScale(
        scale: state == _OptionState.right ? 1.03 : 1,
        duration: const Duration(milliseconds: 420),
        curve: Curves.easeOutBack,
        child: AnimatedOpacity(
          opacity: state == _OptionState.other ? 0.45 : 1,
          duration: const Duration(milliseconds: 300),
          child: Material(
            color: background,
            borderRadius: BorderRadius.circular(18),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: state == _OptionState.open ? onTap : null,
              child: Container(
                width: double.infinity,
                constraints: const BoxConstraints(minHeight: 60),
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                child: DefaultTextStyle.merge(
                  style: TextStyle(color: foreground),
                  child: child,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
