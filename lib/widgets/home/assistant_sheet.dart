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
import 'package:musify/services/common_services.dart';
import 'package:musify/services/native_bridge.dart';
import 'package:musify/services/recent_searches.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/services/song_assistant.dart';
import 'package:musify/services/speech_service.dart';
import 'package:musify/utilities/app_utils.dart';
import 'package:musify/utilities/mediaitem.dart';
import 'package:musify/widgets/now_playing/playback_speed_button.dart';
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
    showDragHandle: true,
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
    final l10n = context.l10n!;
    final requestId = ++_requestId;
    bool isStale() => !mounted || requestId != _requestId;

    _focusNode.unfocus();
    setState(() {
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
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          0,
          16,
          16 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.75,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  l10n.assistantTitle,
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _controller,
                  focusNode: _focusNode,
                  autofocus: !widget.startListening,
                  textInputAction: TextInputAction.search,
                  onSubmitted: _submit,
                  decoration: InputDecoration(
                    hintText: l10n.assistantHint,
                    filled: true,
                    fillColor: colorScheme.surfaceContainerHighest,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: BorderSide.none,
                    ),
                    suffixIcon: IconButton(
                      tooltip: l10n.speak,
                      icon: Icon(
                        FluentIcons.mic_24_filled,
                        color: colorScheme.primary,
                      ),
                      onPressed: _isListening ? null : _listen,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final (tag, label) in [
                      ('', l10n.voiceLanguageAuto),
                      ('en-IN', 'English'),
                      ('hi-IN', 'हिन्दी'),
                    ])
                      ChoiceChip(
                        label: Text(label),
                        showCheckmark: false,
                        selected: _language == tag,
                        onSelected: (_) => _setLanguage(tag),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                Semantics(
                  liveRegion: true,
                  child: Row(
                    children: [
                      if (_isBusy) ...[
                        const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                        const SizedBox(width: 12),
                      ],
                      Expanded(
                        child: Text(
                          _status ?? l10n.assistantExamples,
                          style: TextStyle(color: colorScheme.onSurfaceVariant),
                        ),
                      ),
                    ],
                  ),
                ),
                if (_alternatives.isEmpty && !_isBusy) ...[
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 8,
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
                if (_alternatives.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Text(
                    l10n.assistantNotThisOne,
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: colorScheme.primary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  for (final (index, song) in _alternatives.indexed)
                    SongBar(
                      song,
                      true,
                      key: ValueKey('assistant_${song['ytid']}'),
                      showMusicDuration: true,
                      showQueueActions: false,
                      backgroundColor: colorScheme.surfaceContainerHigh,
                      borderRadius: getItemBorderRadius(
                        index,
                        _alternatives.length,
                      ),
                      onPlay: () {
                        unawaited(audioHandler.playNow(song));
                        Navigator.pop(context);
                      },
                    ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
