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

import 'package:audio_service/audio_service.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/main.dart';
import 'package:musify/models/position_data.dart';
import 'package:musify/services/appearance_service.dart';
import 'package:musify/utilities/formatter.dart';
import 'package:musify/utilities/tv.dart';
import 'package:musify/widgets/flip_card.dart';
import 'package:musify/widgets/now_playing/bottom_actions_row.dart';
import 'package:musify/widgets/now_playing/now_playing_artwork.dart';
import 'package:musify/widgets/now_playing/now_playing_controls.dart';
import 'package:musify/widgets/now_playing/song_lyrics.dart';
import 'package:musify/widgets/now_playing/song_opinion_buttons.dart';

/// The player for a television: a big cover next to big lyrics, and one row
/// of buttons below, as a remote control moves best in rows.
class TvPlayer extends StatelessWidget {
  const TvPlayer({
    super.key,
    required this.metadata,
    required this.lyricsController,
  });

  final MediaItem metadata;
  final FlipCardController lyricsController;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final isLive = metadata.extras?['isLive'] == true;
    final size = MediaQuery.sizeOf(context);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        children: [
          Expanded(
            child: SongLyricsBuilder(
              metadata: metadata,
              builder: (context, lyrics, _) => LayoutBuilder(
                builder: (context, constraints) {
                  final height = constraints.maxHeight;
                  final artwork = NowPlayingArtwork(
                    size: size,
                    // Some looks draw a little outside of their cover.
                    artworkSize: height * 0.88,
                    metadata: metadata,
                    lyricsController: lyricsController,
                    flipsToLyrics: false,
                  );
                  // Moves aside for the lyrics instead of jumping.
                  return Stack(
                    children: [
                      AnimatedAlign(
                        duration: const Duration(milliseconds: 500),
                        curve: Curves.easeOutCubic,
                        alignment: lyrics == null
                            ? Alignment.center
                            : const Alignment(-0.82, 0),
                        child: artwork,
                      ),
                      Align(
                        alignment: Alignment.centerRight,
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 500),
                          child: lyrics == null
                              ? const SizedBox.shrink()
                              : SizedBox(
                                  key: ValueKey(metadata.id),
                                  width: constraints.maxWidth * 0.55,
                                  child: LyricsCard(
                                    lyrics: lyrics,
                                    height: height - 8,
                                  ),
                                ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      metadata.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: appSkin.value.heading(24, colors.onSurface),
                    ),
                    Text(
                      metadata.artist ?? '',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.onSurfaceVariant,
                        fontSize: 16,
                      ),
                    ),
                  ],
                ),
              ),
              if (!isLive) SongOpinionButtons(metadata: metadata),
            ],
          ),
          if (!isLive) const TvSeekBar(),
          Row(
            children: [
              Expanded(
                child: PlayerControlButtons(
                  metadata: metadata,
                  iconSize: 32,
                  miniIconSize: 22,
                  autofocus: true,
                ),
              ),
              SizedBox(
                width: 330,
                child: BottomActionsRow(
                  metadata: metadata,
                  iconSize: 22,
                  isLargeScreen: false,
                  lyricsController: lyricsController,
                  showLyricsButton: false,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Moves through the song in steps of ten seconds, faster when the arrow is
/// held. The sound follows as soon as the arrows rest.
class TvSeekBar extends StatefulWidget {
  const TvSeekBar({super.key});

  @override
  State<TvSeekBar> createState() => _TvSeekBarState();
}

/// The place after one press. [repeats] counts how long the arrow is held.
Duration tvSeekTarget(
  Duration from,
  Duration length, {
  required bool isForward,
  int repeats = 0,
}) {
  final step = Duration(seconds: repeats > 8 ? 20 : 10);
  final target = isForward ? from + step : from - step;
  // The last moments are left, or holding the arrow would skip the song.
  final end = length - const Duration(seconds: 3);
  if (target.isNegative || end.isNegative) return Duration.zero;
  return target > end ? end : target;
}

class _TvSeekBarState extends State<TvSeekBar> {
  late final _seek = Settled<Duration>((position) {
    audioHandler.seek(position);
    if (mounted) setState(() {});
  });
  int _repeats = 0;
  bool _isSelected = false;

  @override
  void dispose() {
    _seek.dispose();
    super.dispose();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final isForward = event.logicalKey == LogicalKeyboardKey.arrowRight;
    if (!isForward && event.logicalKey != LogicalKeyboardKey.arrowLeft) {
      return KeyEventResult.ignored;
    }
    if (event is KeyUpEvent) return KeyEventResult.handled;
    _repeats = event is KeyRepeatEvent ? _repeats + 1 : 0;
    final data = audioHandler.currentPositionData;
    if (data.duration > Duration.zero) {
      setState(
        () => _seek.add(
          tvSeekTarget(
            _seek.pending ?? data.position,
            data.duration,
            isForward: isForward,
            repeats: _repeats,
          ),
        ),
      );
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final label = TextStyle(color: colors.onSurfaceVariant, fontSize: 14);

    return Focus(
      onKeyEvent: _onKey,
      onFocusChange: (isSelected) => setState(() => _isSelected = isSelected),
      child: StreamBuilder<PositionData>(
        stream: audioHandler.positionDataStream,
        initialData: audioHandler.currentPositionData,
        builder: (context, snapshot) {
          final data = snapshot.data!;
          final position = _seek.pending ?? data.position;
          final length = data.duration.inMilliseconds;
          final progress = length <= 0
              ? 0.0
              : (position.inMilliseconds / length).clamp(0.0, 1.0);

          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Row(
              children: [
                Text(formatDuration(position.inSeconds), style: label),
                const SizedBox(width: 14),
                Expanded(
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(end: _isSelected ? 10 : 5),
                    duration: const Duration(milliseconds: 180),
                    builder: (_, thickness, _) => ClipRRect(
                      borderRadius: BorderRadius.circular(5),
                      child: LinearProgressIndicator(
                        value: progress,
                        minHeight: thickness,
                        color: colors.primary,
                        backgroundColor: colors.onSurface.withValues(
                          alpha: 0.18,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Text(formatDuration(data.duration.inSeconds), style: label),
              ],
            ),
          );
        },
      ),
    );
  }
}
