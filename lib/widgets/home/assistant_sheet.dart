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
import 'package:musify/main.dart';
import 'package:musify/services/appearance_service.dart';
import 'package:musify/services/assistant_activities.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/services/native_bridge.dart';
import 'package:musify/services/profile_service.dart';
import 'package:musify/services/recent_searches.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/services/song_assistant.dart';
import 'package:musify/services/speech_service.dart';
import 'package:musify/utilities/app_utils.dart';
import 'package:musify/utilities/mediaitem.dart';
import 'package:musify/widgets/home/assistant_activity_panel.dart';
import 'package:musify/widgets/now_playing/playback_speed_button.dart';
import 'package:musify/widgets/skins/moving_glow.dart';
import 'package:musify/widgets/song_bar.dart';

class _Outcome {
  const _Outcome(
    this.status, {
    this.alternatives = const [],
    this.isAnnounced = false,
  });

  final String status;
  final List<Map<String, dynamic>> alternatives;

  /// The song was already named out loud.
  final bool isAnnounced;
}

Future<void> showAssistantSheet(
  BuildContext context, {
  bool startListening = false,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useRootNavigator: true,
    useSafeArea: true,
    clipBehavior: Clip.antiAlias,
    builder: (_) => AssistantSheet(startListening: startListening),
  );
}

/// Finds and plays a song from its name or from remembered lyrics, typed or
/// spoken.
class AssistantSheet extends StatefulWidget {
  const AssistantSheet({super.key, this.startListening = false});

  final bool startListening;

  @override
  State<AssistantSheet> createState() => _AssistantSheetState();
}

class _AssistantSheetState extends State<AssistantSheet> {
  static const _languageKey = 'assistantLanguage';

  final _controller = TextEditingController();
  final _focusNode = FocusNode();

  /// Empty means the phone's own language.
  String _language =
      Hive.box('settings').get(_languageKey, defaultValue: '') as String;
  String? _status;
  bool _isBusy = false;
  bool _isListening = false;
  List<Map<String, dynamic>> _alternatives = const [];
  int _requestId = 0;
  AssistantActivity? _activity;
  String _activityRequest = '';

  @override
  void initState() {
    super.initState();
    if (widget.startListening) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _listen());
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  Future<void> _listen() async {
    if (_isListening) return;
    final l10n = context.l10n!;
    final words = MaterialLocalizations.of(context);
    _focusNode.unfocus();

    // Music from the speaker would drown out the user.
    final wasPlaying = audioHandler.audioPlayer.playing;
    if (wasPlaying) await audioHandler.pause();
    if (!mounted) return;

    setState(() {
      _isListening = true;
      _status = l10n.assistantListening;
    });

    String? heard;
    String? problem;
    try {
      heard = await NativeBridge.listen(
        languageTag: _language.isEmpty ? null : _language,
        prompt: l10n.assistantTitle,
        done: words.okButtonLabel,
        cancel: words.cancelButtonLabel,
      );
    } on PlatformException catch (e, stackTrace) {
      logger.log('Voice input failed', error: e, stackTrace: stackTrace);
      problem = l10n.voiceUnavailable;
    } on MissingPluginException {
      problem = l10n.voiceUnavailable;
    }

    final request = heard == null ? null : parseAssistantRequest(heard);
    // "Pause" must not start the music again.
    if (wasPlaying && request?.action != AssistantAction.pause) {
      unawaited(audioHandler.play());
    }
    if (!mounted) return;

    setState(() {
      _isListening = false;
      _status = problem;
    });
    if (heard != null) {
      _controller.text = heard;
      await _submit(heard);
    }
  }

  Future<void> _submit(String input) async {
    if (input.trim().isEmpty) return;
    final activity = AssistantActivity.fromRequest(input);
    if (activity != null) {
      _open(activity, request: input);
      return;
    }
    final l10n = context.l10n!;
    final requestId = ++_requestId;
    bool isStale() => !mounted || requestId != _requestId;

    _focusNode.unfocus();
    setState(() {
      _activity = null;
      _isBusy = true;
      _status = l10n.assistantSearching;
      _alternatives = const [];
    });

    var status = l10n.assistantNothing;
    var alternatives = const <Map<String, dynamic>>[];
    try {
      final outcome = await _run(parseAssistantRequest(input));
      status = outcome.status;
      if (!outcome.isAnnounced) speakReply(status);
      alternatives = outcome.alternatives;
    } catch (e, stackTrace) {
      logger.log('Assistant request failed', error: e, stackTrace: stackTrace);
      status = l10n.error;
    }

    if (isStale()) return;
    setState(() {
      _isBusy = false;
      _status = status;
      _alternatives = alternatives;
    });
  }

  Future<_Outcome> _run(AssistantRequest request) async {
    final l10n = context.l10n!;
    _Outcome done([String? status]) => _Outcome(status ?? l10n.assistantDone);
    _Outcome found(int count) =>
        done(count == 0 ? l10n.assistantNothing : l10n.assistantMix(count));

    switch (request.action) {
      case AssistantAction.play:
      case AssistantAction.queue:
        return _findSong(request);
      case AssistantAction.mix:
        return found(await playMix(request.query));
      case AssistantAction.surprise:
        return found(await playSurprise());
      case AssistantAction.similar:
        final count = await queueSimilarSongs();
        if (count == null) return done(l10n.assistantNothingPlaying);
        return done(
          count == 0 ? l10n.assistantNothing : l10n.assistantSimilar(count),
        );
      case AssistantAction.pause:
        await audioHandler.pause();
        return done();
      case AssistantAction.resume:
        // Completes only when playback ends, so it is not awaited.
        unawaited(audioHandler.play());
        return done();
      case AssistantAction.next:
        unawaited(audioHandler.skipToNext());
        return done();
      case AssistantAction.previous:
        unawaited(audioHandler.skipToPrevious());
        return done();
      case AssistantAction.like:
        final item = audioHandler.mediaItem.value;
        if (item == null || item.extras?['isLive'] == true) {
          return done(l10n.assistantNothingPlaying);
        }
        await updateSongLikeStatus(
          item.extras?['ytid'],
          true,
          songData: mediaItemToMap(item),
        );
        return done(l10n.addedToLikedSongs);
      case AssistantAction.nameSong:
        final item = audioHandler.mediaItem.value;
        return done(
          item == null
              ? l10n.assistantNothingPlaying
              : '${item.title} · ${item.artist ?? ''}',
        );
      case AssistantAction.faster:
        return _changeSpeed(playbackSpeed.value + 0.25);
      case AssistantAction.slower:
        return _changeSpeed(playbackSpeed.value - 0.25);
      case AssistantAction.normalSpeed:
        return _changeSpeed(1);
      case AssistantAction.sleepTimer:
        await audioHandler.setSleepTimer(request.duration!);
        return done(l10n.sleepTimerSet);
    }
  }

  Future<_Outcome> _changeSpeed(double speed) async {
    final label = context.l10n!.playbackSpeed;
    await audioHandler.setSpeed(speed.clamp(0.5, 2));
    return _Outcome('$label ${formatPlaybackSpeed(playbackSpeed.value)}');
  }

  Future<_Outcome> _findSong(AssistantRequest request) async {
    final l10n = context.l10n!;
    final requestId = _requestId;
    final songs = request.query.isEmpty
        ? const <Map<String, dynamic>>[]
        : await findSongs(request.query);
    if (songs.isEmpty) return _Outcome(l10n.assistantNothing);
    // A newer request replaced this one while it was searching.
    if (requestId != _requestId) return _Outcome(l10n.assistantDone);

    // Uploads titled "Song - Artist" get the two swapped, so show both.
    final title = '${songs.first['title']} · ${songs.first['artist']}';
    final alternatives = songs.skip(1).toList();
    if (request.action == AssistantAction.queue) {
      unawaited(audioHandler.queueAfterCurrent(songs.first));
      return _Outcome(l10n.queuedSong(title), alternatives: alternatives);
    }
    addRecentSearchSong(songs.first);
    announceRequestedSong(
      songs.first,
      query: request.query,
      preferHindi: _language == 'hi-IN',
    );
    unawaited(audioHandler.playNow(songs.first));
    return _Outcome(
      l10n.assistantPlaying(title),
      alternatives: alternatives,
      isAnnounced: true,
    );
  }

  void _open(AssistantActivity activity, {String request = ''}) {
    _focusNode.unfocus();
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      _requestId++;
      _isBusy = false;
      _status = null;
      _alternatives = const [];
      _activity = activity;
      _activityRequest = request;
    });
  }

  void _goBack() => setState(() {
    _activity = null;
    _status = null;
    _alternatives = const [];
  });

  void _tryExample(String request) {
    _controller.text = request;
    unawaited(_submit(request));
  }

  void _setLanguage(String language) {
    setState(() => _language = language);
    unawaited(Hive.box('settings').put(_languageKey, language));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n!;
    final isHome = _activity == null && _status == null && !_isBusy;

    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.92,
      child: PopScope(
        canPop: isHome,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _goBack();
        },
        child: Stack(
          fit: StackFit.expand,
          children: [
            const MovingGlow(strength: 0.85),
            Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                10,
                20,
                12 + MediaQuery.viewInsetsOf(context).bottom,
              ),
              child: Column(
                children: [
                  Container(
                    width: 42,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.white38,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(height: 6),
                  SizedBox(
                    height: 48,
                    child: Row(
                      children: [
                        if (!isHome)
                          IconButton(
                            tooltip: MaterialLocalizations.of(context)
                                .backButtonTooltip,
                            icon: const Icon(FluentIcons.arrow_left_24_regular),
                            onPressed: _goBack,
                          ),
                        Text(
                          _activity?.label(context) ?? l10n.askTitle,
                          style: Theme.of(context).textTheme.titleLarge
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 320),
                      layoutBuilder: (child, previous) => Stack(
                        alignment: Alignment.topCenter,
                        children: [...previous, ?child],
                      ),
                      switchInCurve: Curves.easeOutCubic,
                      transitionBuilder: (child, animation) => FadeTransition(
                        opacity: animation,
                        child: SlideTransition(
                          position: animation.drive(
                            Tween(
                              begin: const Offset(0, 0.04),
                              end: Offset.zero,
                            ),
                          ),
                          child: child,
                        ),
                      ),
                      child: SingleChildScrollView(
                        key: ValueKey((_activity, _activityRequest, isHome)),
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        child: switch (_activity) {
                          final activity? => AssistantActivityPanel(
                            activity: activity,
                            request: _activityRequest,
                          ),
                          null when isHome => _buildHome(context),
                          null => _buildAnswer(context),
                        },
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  _buildInput(context),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHome(BuildContext context) {
    final l10n = context.l10n!;
    final colors = Theme.of(context).colorScheme;
    final name = userProfile.value?.firstName ?? '';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 24),
        TypedText(
          name.isEmpty ? l10n.askWelcome : l10n.askWelcomeName(name),
          style: appSkin.value
              .heading(36, colors.onSurface)
              .copyWith(height: 1.15),
        ),
        const SizedBox(height: 36),
        for (final (index, activity) in AssistantActivity.values.indexed)
          _Appearing(
            delay: Duration(milliseconds: 60 * index),
            child: InkWell(
              onTap: () => _open(activity),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 16),
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(
                      color: colors.onSurface.withValues(alpha: 0.18),
                    ),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(activity.icon, color: colors.primary, size: 22),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Text(
                        activity.label(context),
                        style: TextStyle(
                          color: colors.onSurface,
                          fontSize: 17,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        const SizedBox(height: 18),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (final (label, request) in [
              (l10n.surpriseMe, 'surprise me'),
              (l10n.moreLikeThis, 'more like this'),
              (l10n.whatSongIsThis, 'what song is this'),
              (l10n.sleepIn30, 'sleep timer 30 minutes'),
            ])
              ActionChip(
                label: Text(label),
                onPressed: () => _tryExample(request),
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildAnswer(BuildContext context) {
    final l10n = context.l10n!;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          liveRegion: true,
          child: Row(
            children: [
              if (_isBusy) ...[
                const SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(strokeWidth: 2.5),
                ),
                const SizedBox(width: 14),
              ],
              Expanded(
                child: TypedText(
                  _status ?? '',
                  style: TextStyle(
                    fontFamily: 'Outfit',
                    color: colors.onSurface,
                    fontSize: 22,
                    height: 1.3,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
        if (_alternatives.isNotEmpty) ...[
          const SizedBox(height: 22),
          Text(
            l10n.assistantNotThisOne,
            style: theme.textTheme.titleSmall?.copyWith(color: colors.primary),
          ),
          const SizedBox(height: 8),
          for (final (index, song) in _alternatives.indexed)
            SongBar(
              song,
              true,
              key: ValueKey('assistant_${song['ytid']}'),
              showMusicDuration: true,
              showQueueActions: false,
              backgroundColor: colors.surfaceContainerHigh.withValues(
                alpha: 0.75,
              ),
              borderRadius: getItemBorderRadius(index, _alternatives.length),
              onPlay: () {
                unawaited(audioHandler.playNow(song));
                Navigator.pop(context);
              },
            ),
        ],
      ],
    );
  }

  Widget _buildInput(BuildContext context) {
    final l10n = context.l10n!;
    final colors = Theme.of(context).colorScheme;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          controller: _controller,
          focusNode: _focusNode,
          textInputAction: TextInputAction.search,
          onSubmitted: _submit,
          decoration: InputDecoration(
            hintText: l10n.askAnything,
            filled: true,
            fillColor: Colors.white.withValues(alpha: 0.12),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 22,
              vertical: 16,
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(30),
              borderSide: BorderSide.none,
            ),
            suffixIcon: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                PopupMenuButton<String>(
                  tooltip: l10n.language,
                  initialValue: _language,
                  onSelected: _setLanguage,
                  icon: Text(
                    switch (_language) {
                      'hi-IN' => 'हि',
                      'en-IN' => 'EN',
                      'ur-PK' => 'اُ',
                      _ => 'A',
                    },
                    style: TextStyle(
                      color: colors.onSurfaceVariant,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  itemBuilder: (_) => [
                    for (final (tag, label) in [
                      ('', l10n.voiceLanguageAuto),
                      ('en-IN', 'English'),
                      ('hi-IN', 'हिन्दी'),
                      ('ur-PK', 'اُردُو'),
                    ])
                      PopupMenuItem(value: tag, child: Text(label)),
                  ],
                ),
                IconButton(
                  tooltip: l10n.speak,
                  icon: Icon(FluentIcons.mic_24_filled, color: colors.primary),
                  onPressed: _isListening ? null : _listen,
                ),
                const SizedBox(width: 6),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          l10n.askPrivacy,
          textAlign: TextAlign.center,
          style: TextStyle(color: colors.onSurfaceVariant, fontSize: 12),
        ),
      ],
    );
  }
}

/// Slides its child in once, a moment after the one before it.
class _Appearing extends StatefulWidget {
  const _Appearing({required this.delay, required this.child});

  final Duration delay;
  final Widget child;

  @override
  State<_Appearing> createState() => _AppearingState();
}

class _AppearingState extends State<_Appearing> {
  bool _isVisible = false;
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(
      widget.delay + const Duration(milliseconds: 250),
      () => setState(() => _isVisible = true),
    );
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedSlide(
    duration: const Duration(milliseconds: 420),
    curve: Curves.easeOutCubic,
    offset: _isVisible ? Offset.zero : const Offset(0.06, 0),
    child: AnimatedOpacity(
      duration: const Duration(milliseconds: 420),
      opacity: _isVisible ? 1 : 0,
      child: widget.child,
    ),
  );
}
