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

import 'dart:math';

import 'package:audio_service/audio_service.dart';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/main.dart';
import 'package:musify/services/friends/friends_app.dart';
import 'package:musify/services/web/web_player.dart';
import 'package:musify/utilities/platform_utils.dart';
import 'package:musify/utilities/tv.dart';
import 'package:musify/widgets/dayan_logo.dart';
import 'package:musify/widgets/flip_card.dart';
import 'package:musify/widgets/friends/listen_banner.dart';
import 'package:musify/widgets/now_playing/bottom_actions_row.dart';
import 'package:musify/widgets/now_playing/now_playing_artwork.dart';
import 'package:musify/widgets/now_playing/now_playing_controls.dart';
import 'package:musify/widgets/now_playing/playback_speed_button.dart';
import 'package:musify/widgets/now_playing/song_lyrics.dart';
import 'package:musify/widgets/now_playing/synced_lyrics_view.dart';
import 'package:musify/widgets/queue_list_view.dart';
import 'package:musify/widgets/skins/skin_background.dart';
import 'package:musify/widgets/tv/tv_player.dart';
import 'package:musify/widgets/web/video_slot.dart';

bool _isOpen = false;

/// Shows the player above everything else, unless it is there already.
Future<void> openPlayer(BuildContext context) async {
  if (_isOpen) return;
  _isOpen = true;
  try {
    await Navigator.of(context, rootNavigator: true).push(
      PageRouteBuilder<void>(
        pageBuilder: (_, _, _) => const NowPlayingPage(),
        transitionDuration: const Duration(milliseconds: 380),
        reverseTransitionDuration: const Duration(milliseconds: 280),
        transitionsBuilder: (_, animation, _, child) => SlideTransition(
          position: animation.drive(
            Tween(
              begin: const Offset(0, 1),
              end: Offset.zero,
            ).chain(CurveTween(curve: Curves.easeOutCubic)),
          ),
          child: child,
        ),
      ),
    );
  } finally {
    _isOpen = false;
  }
}

class NowPlayingPage extends StatefulWidget {
  const NowPlayingPage({super.key});

  @override
  State<NowPlayingPage> createState() => _NowPlayingPageState();
}

class _NowPlayingPageState extends State<NowPlayingPage> {
  final _lyricsController = FlipCardController();

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final isLargeScreen = size.width > 800 && size.height > 600;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final screenWidth = size.width;
    final baseIconSize = screenWidth < 360
        ? 36.0
        : screenWidth < 400
        ? 40.0
        : 44.0;
    final miniIconSize = screenWidth < 360 ? 18.0 : 22.0;

    return Scaffold(
      backgroundColor: colorScheme.surface,
      body: SkinBackground(
        child: SafeArea(
          child: StreamBuilder<MediaItem?>(
            stream: audioHandler.mediaItem,
            // The cover can only grow into a player that is there at once.
            initialData: audioHandler.mediaItem.value,
            builder: (context, snapshot) {
              if (snapshot.data == null || !snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final metadata = snapshot.data!;
              return Column(
                children: [
                  _buildAppBar(
                    context,
                    colorScheme,
                    isLive: metadata.extras?['isLive'] == true,
                  ),
                  // In the browser the video needs this room.
                  if (!isWeb)
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 12),
                      child: ListenBanner(),
                    ),
                  Expanded(
                    child: isTv
                        ? TvPlayer(
                            metadata: metadata,
                            lyricsController: _lyricsController,
                          )
                        : isLargeScreen
                        ? _DesktopLayout(
                            metadata: metadata,
                            size: size,
                            adjustedIconSize: baseIconSize,
                            adjustedMiniIconSize: miniIconSize,
                            lyricsController: _lyricsController,
                          )
                        : _MobileLayout(
                            metadata: metadata,
                            size: size,
                            adjustedIconSize: baseIconSize,
                            adjustedMiniIconSize: miniIconSize,
                            isLargeScreen: isLargeScreen,
                            lyricsController: _lyricsController,
                          ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildAppBar(
    BuildContext context,
    ColorScheme colorScheme, {
    required bool isLive,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Stack(
        alignment: Alignment.center,
        children: [
          const DayanWordmark(),
          Row(
            children: [
              IconButton(
                iconSize: 26,
                tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                icon: const Icon(FluentIcons.chevron_down_24_regular),
                color: colorScheme.onSurface,
                onPressed: () => Navigator.pop(context),
              ),
              const Spacer(),
              // Two phones only stay together at the same speed.
              if (!isLive)
                ListenableBuilder(
                  listenable: listenTogether,
                  builder: (_, _) => listenTogether.isActive
                      ? const SizedBox.shrink()
                      : const PlaybackSpeedButton(),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DesktopLayout extends StatelessWidget {
  const _DesktopLayout({
    required this.metadata,
    required this.size,
    required this.adjustedIconSize,
    required this.adjustedMiniIconSize,
    required this.lyricsController,
  });
  final MediaItem metadata;
  final Size size;
  final double adjustedIconSize;
  final double adjustedMiniIconSize;
  final FlipCardController lyricsController;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Column(
              children: [
                const SizedBox(height: 16),
                Expanded(
                  flex: 5,
                  child: Center(
                    child: isWebVideo(metadata)
                        ? const _WideVideo()
                        : NowPlayingArtwork(
                            size: size,
                            metadata: metadata,
                            lyricsController: lyricsController,
                          ),
                  ),
                ),
                if (!(metadata.extras?['isLive'] ?? false))
                  Expanded(
                    flex: 4,
                    child: NowPlayingControls(
                      size: size,
                      audioId: metadata.extras?['ytid'],
                      adjustedIconSize: adjustedIconSize,
                      adjustedMiniIconSize: adjustedMiniIconSize,
                      metadata: metadata,
                    ),
                  ),
                BottomActionsRow(
                  metadata: metadata,
                  iconSize: adjustedMiniIconSize,
                  isLargeScreen: true,
                  lyricsController: lyricsController,
                ),
                const SizedBox(height: 16),
              ],
            ),
          ),
        ),
        const Expanded(child: QueueWidget()),
      ],
    );
  }
}

class _MobileLayout extends StatelessWidget {
  const _MobileLayout({
    required this.metadata,
    required this.size,
    required this.adjustedIconSize,
    required this.adjustedMiniIconSize,
    required this.isLargeScreen,
    required this.lyricsController,
  });
  final MediaItem metadata;
  final Size size;
  final double adjustedIconSize;
  final double adjustedMiniIconSize;
  final bool isLargeScreen;
  final FlipCardController lyricsController;

  @override
  Widget build(BuildContext context) {
    final isLandscape = size.width > size.height;

    if (isLandscape) {
      return _buildLandscapeLayout(context);
    }
    return _buildPortraitLayout(context);
  }

  Widget _buildPortraitLayout(BuildContext context) {
    final isLive = metadata.extras?['isLive'] ?? false;
    if (isWebVideo(metadata)) return _buildVideoLayout(context);

    return _PlayerWithLyrics(
      metadata: metadata,
      player: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Column(
          children: [
            const SizedBox(height: 8),
            Expanded(
              flex: 5,
              child: Center(
                child: NowPlayingArtwork(
                  size: size,
                  metadata: metadata,
                  lyricsController: lyricsController,
                  flipsToLyrics: false,
                ),
              ),
            ),
            if (!isLive)
              Expanded(
                flex: 4,
                child: NowPlayingControls(
                  size: size,
                  audioId: metadata.extras?['ytid'],
                  adjustedIconSize: adjustedIconSize,
                  adjustedMiniIconSize: adjustedMiniIconSize,
                  metadata: metadata,
                ),
              ),
            BottomActionsRow(
              metadata: metadata,
              iconSize: adjustedMiniIconSize,
              isLargeScreen: isLargeScreen,
              lyricsController: lyricsController,
              showLyricsButton: false,
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  /// The video stays at the top while everything else can be scrolled.
  Widget _buildVideoLayout(BuildContext context) {
    final width = size.width - 24;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
          child: SizedBox(
            height: (width * 3 / 4).clamp(
              smallestVideo,
              max(smallestVideo, size.height * 0.34),
            ),
            child: const VideoSlot(radius: 20),
          ),
        ),
        VideoHint(color: Theme.of(context).colorScheme.primary),
        Expanded(
          child: _PlayerWithLyrics(
            metadata: metadata,
            showsLines: true,
            player: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Column(
                children: [
                  Expanded(
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 320),
                        child: NowPlayingControls(
                          size: size,
                          audioId: metadata.extras?['ytid'],
                          adjustedIconSize: adjustedIconSize,
                          adjustedMiniIconSize: adjustedMiniIconSize,
                          metadata: metadata,
                        ),
                      ),
                    ),
                  ),
                  BottomActionsRow(
                    metadata: metadata,
                    iconSize: adjustedMiniIconSize,
                    isLargeScreen: isLargeScreen,
                    lyricsController: lyricsController,
                    showLyricsButton: false,
                  ),
                  const SizedBox(height: 8),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildLandscapeLayout(BuildContext context) {
    final isLive = metadata.extras?['isLive'] ?? false;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
      child: Row(
        children: [
          Expanded(
            flex: 4,
            child: Center(
              child: isWebVideo(metadata)
                  ? const _WideVideo()
                  : NowPlayingArtwork(
                      size: size,
                      metadata: metadata,
                      lyricsController: lyricsController,
                    ),
            ),
          ),
          const SizedBox(width: 24),
          Expanded(
            flex: 5,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (!isLive)
                  Expanded(
                    child: NowPlayingControls(
                      size: size,
                      audioId: metadata.extras?['ytid'],
                      adjustedIconSize: adjustedIconSize,
                      adjustedMiniIconSize: adjustedMiniIconSize,
                      metadata: metadata,
                    ),
                  ),
                BottomActionsRow(
                  metadata: metadata,
                  iconSize: adjustedMiniIconSize,
                  isLargeScreen: isLargeScreen,
                  lyricsController: lyricsController,
                ),
                const SizedBox(height: 8),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _WideVideo extends StatelessWidget {
  const _WideVideo();

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => SizedBox(
      width: constraints.maxWidth,
      height: (constraints.maxWidth * 9 / 16).clamp(
        smallestVideo,
        max(smallestVideo, constraints.maxHeight),
      ),
      child: const VideoSlot(radius: 20),
    ),
  );
}

/// The player with its lyrics below. The page only scrolls when the song has
/// lyrics; the top of the card then peeks out to show there is more.
/// Pulling down closes the player.
class _PlayerWithLyrics extends StatefulWidget {
  const _PlayerWithLyrics({
    required this.metadata,
    required this.player,
    this.showsLines = false,
  });

  final MediaItem metadata;
  final Widget player;

  /// Shows the line that is sung above the player as well.
  final bool showsLines;

  @override
  State<_PlayerWithLyrics> createState() => _PlayerWithLyricsState();
}

class _PlayerWithLyricsState extends State<_PlayerWithLyrics> {
  static const _pullToClose = 90.0;
  static const _closeVelocity = 400.0;

  final _scrollController = ScrollController();
  bool _isClosing = false;

  @override
  void didUpdateWidget(_PlayerWithLyrics oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The next song starts at the top again.
    if (oldWidget.metadata.id != widget.metadata.id &&
        _scrollController.hasClients &&
        _scrollController.offset > 0) {
      _scrollController.jumpTo(0);
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _close() {
    if (_isClosing) return;
    _isClosing = true;
    Navigator.of(context).pop();
  }

  bool _onScroll(ScrollNotification notification) {
    // A null dragDetails means the finger was lifted.
    if (notification is ScrollUpdateNotification &&
        notification.depth == 0 &&
        notification.dragDetails == null &&
        notification.metrics.pixels < -_pullToClose) {
      _close();
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    return SongLyricsBuilder(
      metadata: widget.metadata,
      builder: (context, lyrics, _) => LayoutBuilder(
        builder: (context, constraints) {
          final height = constraints.maxHeight;
          final hasLyrics = lyrics != null;
          // The buttons need their room first, also on a small screen.
          final linesHeight = min(
            height * 0.22,
            height - LyricsCard.headerHeight - 290,
          ).clamp(0.0, 120.0);

          final content = NotificationListener<ScrollNotification>(
            onNotification: _onScroll,
            child: SingleChildScrollView(
              controller: _scrollController,
              physics: hasLyrics
                  ? const BouncingScrollPhysics()
                  : const NeverScrollableScrollPhysics(),
              child: Column(
                children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 350),
                    curve: Curves.easeOutCubic,
                    height: hasLyrics
                        ? height - LyricsCard.headerHeight - 4
                        : height,
                    child: Column(
                      children: [
                        if (widget.showsLines &&
                            linesHeight >= 44 &&
                            lyrics?.synced != null)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
                            child: SizedBox(
                              height: linesHeight,
                              child: SyncedLyricsView(
                                lyrics: lyrics!,
                                isPreview: true,
                                fontSize: 19,
                              ),
                            ),
                          ),
                        Expanded(child: widget.player),
                      ],
                    ),
                  ),
                  if (hasLyrics)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
                      child: LyricsCard(
                        lyrics: lyrics,
                        height: (height * 0.62).clamp(260.0, 460.0),
                      ),
                    ),
                ],
              ),
            ),
          );

          // Always the same widgets, as rebuilding the player when its lyrics
          // arrive would interrupt the animation of the cover.
          return GestureDetector(
            behavior: HitTestBehavior.translucent,
            onVerticalDragEnd: hasLyrics
                ? null
                : (details) {
                    if ((details.primaryVelocity ?? 0) > _closeVelocity) {
                      _close();
                    }
                  },
            child: content,
          );
        },
      ),
    );
  }
}
