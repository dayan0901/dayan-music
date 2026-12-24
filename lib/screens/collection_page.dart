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
import 'package:material_ui/material_ui.dart';
import 'package:musify/constants/app_constants.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/main.dart';
import 'package:musify/screens/playlist_page.dart';
import 'package:musify/services/mood_mixes.dart';
import 'package:musify/services/playlists_manager.dart';
import 'package:musify/services/taste_feedback.dart';
import 'package:musify/utilities/app_utils.dart';
import 'package:musify/utilities/flutter_toast.dart';
import 'package:musify/widgets/mini_player_bottom_space.dart';
import 'package:musify/widgets/playlist_artwork.dart';
import 'package:musify/widgets/section_header.dart';
import 'package:musify/widgets/skeleton.dart';
import 'package:musify/widgets/song_bar.dart';
import 'package:musify/widgets/tv/remote_tap.dart';

/// A page of recommended songs, such as a mood or a daily mix. Nothing plays
/// until the user picks something.
class CollectionPage extends StatefulWidget {
  const CollectionPage({
    super.key,
    required this.title,
    required this.icon,
    required this.colors,
    required this.load,
    this.subtitle,
    this.mix = 'mix',
  });

  final String title;
  final String? subtitle;
  final IconData icon;
  final (Color, Color) colors;
  final Future<SongCollection> Function({bool refresh}) load;

  /// Names the kind of page, so that the app learns what fits it.
  final String mix;

  @override
  State<CollectionPage> createState() => _CollectionPageState();
}

class _CollectionPageState extends State<CollectionPage> {
  SongCollection? _collection;
  bool _isSaved = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load({bool refresh = false}) async {
    SongCollection collection;
    try {
      collection = await widget.load(refresh: refresh);
    } catch (e, stackTrace) {
      logger.log('Collection failed', error: e, stackTrace: stackTrace);
      // Keeps what is there when only the refresh failed.
      collection = _collection ?? const SongCollection();
    }
    if (!mounted) return;
    setState(() {
      _collection = collection;
      _isSaved = false;
    });
  }

  Future<void> _play(List<Map> songs, {int index = 0, bool shuffle = false}) {
    return audioHandler.addPlaylistToQueue(
      songs,
      replace: true,
      startIndex: shuffle ? null : index,
      shuffle: shuffle,
      mix: widget.mix,
    );
  }

  void _save(List<Map> songs) {
    final (_, id) = createCustomPlaylist(
      widget.title,
      songs.firstOrNull?['image']?.toString(),
      context,
    );
    addSongsInCustomPlaylist(context, id, songs);
    setState(() => _isSaved = true);
    showToast(context, context.l10n!.savedAsPlaylist);
  }

  void _openMix(ArtistMix mix) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PlaylistPage(
          playlistData: {
            'ytid': 'smart-${widget.title}-${mix.artist}',
            'title': mix.artist,
            'image': mix.songs.first['image'],
            'source': 'smart',
            'list': mix.songs,
          },
        ),
      ),
    );
  }

  void _notForMe(Map song) {
    setNotForMe(song, isHidden: true);
    showToastWithButton(
      context,
      context.l10n!.notForMeDone,
      context.l10n!.undo.toUpperCase(),
      () => setNotForMe(song, isHidden: false),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n!;

    return Scaffold(
      body: RefreshIndicator(
        onRefresh: () => _load(refresh: true),
        child: ValueListenableBuilder<TasteFeedback>(
          valueListenable: tasteFeedback,
          builder: (context, feedback, _) {
            final collection = _collection?.without(feedback);
            final songs = collection?.all ?? const <Map>[];

            return CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                _buildCover(),
                SliverPadding(
                  padding: commonSingleChildScrollViewPadding,
                  sliver: SliverList.list(
                    children: [
                      _buildActions(songs),
                      if (collection == null) ...[
                        const ShelfSkeleton(),
                        const SongListSkeleton(),
                      ] else if (collection.isEmpty)
                        Padding(
                          padding: const EdgeInsets.all(40),
                          child: Text(
                            l10n.moodEmpty,
                            textAlign: TextAlign.center,
                          ),
                        )
                      else ...[
                        if (collection.yours.isEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 16),
                            child: Text(
                              l10n.moodNewUser,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurfaceVariant,
                              ),
                            ),
                          ),
                        ..._buildSongs(
                          l10n.fromYourMusic,
                          FluentIcons.person_heart_24_filled,
                          collection.yours.take(8).toList(),
                        ),
                        if (collection.mixes.isNotEmpty) ...[
                          SectionHeader(
                            title: l10n.mixesForYou,
                            icon: FluentIcons.grid_24_filled,
                          ),
                          _buildMixes(collection.mixes),
                        ],
                        ..._buildSongs(
                          l10n.newForYou,
                          FluentIcons.sparkle_24_filled,
                          collection.discover,
                          canReject: true,
                        ),
                      ],
                      const MiniPlayerBottomSpace(),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildCover() {
    final (start, end) = widget.colors;
    return SliverAppBar(
      pinned: true,
      expandedHeight: 210,
      backgroundColor: Color.lerp(end, Colors.black, 0.35),
      foregroundColor: Colors.white,
      leading: IconButton(
        icon: const Icon(
          FluentIcons.arrow_left_24_regular,
          color: Colors.white,
        ),
        tooltip: context.l10n!.back,
        onPressed: () => Navigator.pop(context),
      ),
      flexibleSpace: FlexibleSpaceBar(
        centerTitle: true,
        titlePadding: const EdgeInsets.fromLTRB(56, 0, 56, 17),
        title: Text(
          widget.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).appBarTheme.titleTextStyle
              ?.copyWith(color: Colors.white, fontSize: 21),
        ),
        background: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [start, end],
            ),
          ),
          child: Stack(
            children: [
              Positioned(
                right: -26,
                top: 18,
                child: Transform.rotate(
                  angle: 0.22,
                  child: Icon(
                    widget.icon,
                    size: 190,
                    color: Colors.white.withValues(alpha: 0.13),
                  ),
                ),
              ),
              Align(
                alignment: const Alignment(0, 0.25),
                child: Icon(widget.icon, size: 58, color: Colors.white),
              ),
              if (widget.subtitle != null)
                Align(
                  alignment: Alignment.bottomCenter,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(24, 0, 24, 6),
                    child: Text(
                      widget.subtitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 12,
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

  Widget _buildActions(List<Map> songs) {
    final l10n = context.l10n!;
    final isEnabled = songs.isNotEmpty;

    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Row(
        children: [
          Expanded(
            child: FilledButton.icon(
              icon: const Icon(FluentIcons.play_24_filled),
              label: Text(l10n.play),
              onPressed: isEnabled ? () => _play(songs) : null,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: FilledButton.tonalIcon(
              icon: const Icon(FluentIcons.arrow_shuffle_24_filled),
              label: Text(l10n.shuffle),
              onPressed: isEnabled ? () => _play(songs, shuffle: true) : null,
            ),
          ),
          const SizedBox(width: 6),
          IconButton(
            tooltip: l10n.saveAsPlaylist,
            icon: Icon(
              _isSaved
                  ? FluentIcons.checkmark_circle_24_filled
                  : FluentIcons.add_circle_24_regular,
            ),
            onPressed: isEnabled && !_isSaved ? () => _save(songs) : null,
          ),
        ],
      ),
    );
  }

  List<Widget> _buildSongs(
    String title,
    IconData icon,
    List<Map> songs, {
    bool canReject = false,
  }) {
    if (songs.isEmpty) return const [];
    return [
      SectionHeader(title: title, icon: icon),
      for (final (index, song) in songs.indexed)
        SongBar(
          song,
          true,
          key: ValueKey('$title ${song['ytid']}'),
          borderRadius: getItemBorderRadius(index, songs.length),
          onPlay: () => _play(songs, index: index),
          onNotForMe: canReject ? () => _notForMe(song) : null,
        ),
    ];
  }

  Widget _buildMixes(List<ArtistMix> mixes) {
    final colors = Theme.of(context).colorScheme;

    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = (constraints.maxWidth / 180).floor().clamp(2, 5);
        final width = (constraints.maxWidth - 12 * (columns - 1)) / columns;
        return Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            for (final mix in mixes)
              RemoteTap(
                onTap: () => _openMix(mix),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: SizedBox(
                    width: width.floorToDouble(),
                    height: 104,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        FittedBox(
                          fit: BoxFit.cover,
                          child: PlaylistArtwork(
                            playlistArtwork: _imageOf(mix.songs.first),
                          ),
                        ),
                        DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: [
                                widget.colors.$1.withValues(alpha: 0.92),
                                widget.colors.$2.withValues(alpha: 0.35),
                              ],
                            ),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.end,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                mix.artist,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 16,
                                  height: 1.15,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                '${mix.songs.length} ${context.l10n!.songs}',
                                style: TextStyle(
                                  color: colors.onSurface.withValues(
                                    alpha: 0.8,
                                  ),
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  String? _imageOf(Map song) {
    final image = song['image']?.toString() ?? '';
    return image.isEmpty ? null : image;
  }
}
