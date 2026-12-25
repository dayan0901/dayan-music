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
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/constants/app_constants.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/main.dart';
import 'package:musify/screens/friends/friends_page.dart';
import 'package:musify/screens/now_playing_page.dart';
import 'package:musify/screens/profile_page.dart';
import 'package:musify/screens/spoken/spoken_home.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/services/friends/friends_service.dart';
import 'package:musify/services/home_cache.dart';
import 'package:musify/services/home_recommendations.dart';
import 'package:musify/services/listening_stats_service.dart';
import 'package:musify/services/mood_guide.dart';
import 'package:musify/services/mood_mixes.dart';
import 'package:musify/services/playlists_manager.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/services/spoken/spoken_word.dart';
import 'package:musify/services/taste_feedback.dart';
import 'package:musify/utilities/app_utils.dart';
import 'package:musify/utilities/async_loader.dart';
import 'package:musify/utilities/listening_stats_utils.dart';
import 'package:musify/utilities/platform_utils.dart';
import 'package:musify/utilities/tv.dart';
import 'package:musify/widgets/artist_shelf.dart';
import 'package:musify/widgets/home/assistant_bar.dart';
import 'package:musify/widgets/home/jolly_greeting.dart';
import 'package:musify/widgets/home/mood_row.dart';
import 'package:musify/widgets/home/mood_shelf.dart';
import 'package:musify/widgets/home/new_releases_shelf.dart';
import 'package:musify/widgets/home/quick_access_grid.dart';
import 'package:musify/widgets/home/recap_notice.dart';
import 'package:musify/widgets/home/section_switch.dart';
import 'package:musify/widgets/home/update_notice.dart';
import 'package:musify/widgets/listening_recap_card.dart';
import 'package:musify/widgets/mini_player_bottom_space.dart';
import 'package:musify/widgets/playlist_cube.dart';
import 'package:musify/widgets/recommended_songs_section.dart';
import 'package:musify/widgets/section_header.dart';
import 'package:musify/widgets/skeleton.dart';
import 'package:musify/widgets/skins/skin_background.dart';
import 'package:musify/widgets/tour/app_tour.dart';
import 'package:musify/widgets/tv/remote_tap.dart';
import 'package:musify/widgets/web/install_hint.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  _HomePageState createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  late final Future<List> _suggestedPlaylistsFuture;
  late Future<List> _recommendedSongsFuture;
  late Future<List<Map<String, dynamic>>> _artistsFuture;
  late Future<SongShelfData?> _becauseYouPlayedFuture;
  late Future<SongShelfData?> _moreFromArtistFuture;
  late Future<SongShelfData?> _basedOnPlaylistFuture;
  late Future<List<DailyMix>> _dailyMixesFuture;
  Timer? _prepareTimer;

  @override
  void initState() {
    super.initState();
    _suggestedPlaylistsFuture = getPlaylists(
      playlistsNum: recommendedCubesNumber,
    );
    _loadRecommendations();
    externalRecommendations.addListener(_refreshRecommendations);
    _prepareTimer = Timer(
      const Duration(seconds: 5),
      () => unawaited(_prepareLikelySongs()),
    );
  }

  @override
  void dispose() {
    _prepareTimer?.cancel();
    externalRecommendations.removeListener(_refreshRecommendations);
    super.dispose();
  }

  void _loadRecommendations({bool refresh = false}) {
    List<Map<String, dynamic>>? readList(dynamic stored) {
      if (stored is! List) return null;
      final items = tasteFeedback.value
          .visible(stored.whereType<Map>())
          .map(Map<String, dynamic>.from)
          .toList();
      return items.isEmpty ? null : items;
    }

    Future<List<Map<String, dynamic>>> list(
      String key,
      Future<List<Map<String, dynamic>>> Function() load,
    ) async =>
        await loadWithHomeCache<List<Map<String, dynamic>>>(
          key,
          refresh: refresh,
          load: () async {
            final items = await load();
            return items.isEmpty ? null : items;
          },
          encode: (items) => items,
          decode: readList,
        ) ??
        const [];

    // Rows built from the listening history ask YouTube for related songs,
    // which is what the "external recommendations" setting controls.
    Future<SongShelfData?> shelf(
      String key,
      Future<SongShelfData?> Function() load,
    ) => externalRecommendations.value
        ? loadWithHomeCache<SongShelfData>(
            key,
            refresh: refresh,
            load: load,
            encode: (shelf) => shelf.toStorage(),
            decode: SongShelfData.fromStorage,
          )
        : Future.value();

    final recommended = list(
      'recommended',
      () async => (await getRecommendedSongs())
          .whereType<Map>()
          .map(Map<String, dynamic>.from)
          .toList(),
    );
    _recommendedSongsFuture = recommended;
    _artistsFuture = list('artists', () => loadArtistsForYou(recommended));
    _becauseYouPlayedFuture = shelf('because', loadBecauseYouPlayed);
    _basedOnPlaylistFuture = shelf('playlist', loadBasedOnPlaylist);
    _moreFromArtistFuture = shelf('artist', loadMoreFromFavouriteArtist);
    _dailyMixesFuture = externalRecommendations.value
        ? _loadDailyMixes()
        : Future.value(const []);
  }

  Future<List<DailyMix>> _loadDailyMixes() async {
    try {
      return await loadDailyMixes();
    } catch (e, stackTrace) {
      logger.log('Daily mixes failed', error: e, stackTrace: stackTrace);
      return const [];
    }
  }

  /// Looks up the songs the user is most likely to tap, so they start faster.
  Future<void> _prepareLikelySongs() async {
    if (offlineMode.value || audioHandler.audioPlayer.playing) return;
    for (final song in userRecentlyPlayed.value.whereType<Map>().take(3)) {
      final id = song['ytid']?.toString() ?? '';
      if (id.isEmpty || isSongAlreadyOffline(id)) continue;
      await fetchSongStreamUrl(id, false);
      if (!mounted || audioHandler.audioPlayer.playing) return;
    }
  }

  void _refreshRecommendations() {
    if (!mounted) return;
    setState(() => _loadRecommendations(refresh: true));
  }

  Future<void> _onPullToRefresh() async {
    _refreshRecommendations();
    moodGuide.changes.value++;
    await Future.wait([
      _recommendedSongsFuture,
      _artistsFuture,
      _becauseYouPlayedFuture,
      _moreFromArtistFuture,
      _basedOnPlaylistFuture,
      _dailyMixesFuture,
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final playlistHeight = MediaQuery.sizeOf(context).height * 0.25 / 1.1;
    return SkinBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          titleSpacing: 16,
          centerTitle: false,
          title: const JollyGreeting(),
          bottom: offlineMode.value
              ? null
              : const PreferredSize(
                  preferredSize: Size.fromHeight(52),
                  child: TourTarget(
                    spot: TourSpot.sections,
                    child: SectionSwitch(),
                  ),
                ),
          actions: [
            ListenableBuilder(
              listenable: friendsService,
              builder: (context, _) => TourTarget(
                spot: TourSpot.friends,
                child: IconButton(
                  tooltip: context.l10n!.friends,
                  icon: Badge(
                    isLabelVisible: friendsService.unread > 0,
                    label: Text('${friendsService.unread}'),
                    backgroundColor: Theme.of(context).colorScheme.primary,
                    textColor: Theme.of(context).colorScheme.onPrimary,
                    child: const Icon(FluentIcons.people_24_regular),
                  ),
                  onPressed: () => openFriends(context),
                ),
              ),
            ),
            IconButton(
              tooltip: context.l10n!.yourProfile,
              padding: const EdgeInsets.all(6),
              icon: const ProfileAvatar(),
              onPressed: () => openProfile(context),
            ),
            const SizedBox(width: 6),
          ],
        ),
        body: ValueListenableBuilder<SpokenKind?>(
          valueListenable: homeSection,
          // The songs stay loaded behind the other sections.
          builder: (context, section, music) => Stack(
            fit: StackFit.expand,
            children: [
              Offstage(
                offstage: section != null,
                child: TickerMode(enabled: section == null, child: music!),
              ),
              if (section != null)
                SpokenHome(key: ValueKey(section), kind: section),
            ],
          ),
          child: RefreshIndicator(
            onRefresh: _onPullToRefresh,
            child: SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: commonSingleChildScrollViewPadding,
              child: Column(
                children: [
                  const SizedBox(height: 4),
                  if (isWeb) const InstallHint(),
                  const AssistantBar(),
                  const UpdateNotice(),
                  const RecapNotice(),
                  const SizedBox(height: 16),
                  FutureBuilder<List>(
                    future: _suggestedPlaylistsFuture,
                    builder: (_, snapshot) =>
                        QuickAccessGrid(suggestions: snapshot.data ?? const []),
                  ),
                  const SizedBox(height: 12),
                  const MoodRow(),
                  const MoodShelf(),
                  const NewReleasesShelf(),
                  _buildJumpBackIn(),
                  FutureBuilder<List<DailyMix>>(
                    future: _dailyMixesFuture,
                    builder: (_, snapshot) => _isWaiting(snapshot)
                        ? const ShelfSkeleton()
                        : DailyMixShelf(mixes: snapshot.data ?? const []),
                  ),
                  _buildSongShelf(
                    _becauseYouPlayedFuture,
                    icon: FluentIcons.sparkle_24_filled,
                    title: context.l10n!.becauseYouPlayed,
                  ),
                  _buildSongShelf(
                    _basedOnPlaylistFuture,
                    icon: FluentIcons.text_bullet_list_24_filled,
                    title: context.l10n!.basedOnPlaylist,
                  ),
                  _buildArtists(),
                  _buildSongShelf(
                    _moreFromArtistFuture,
                    icon: FluentIcons.person_24_filled,
                    title: context.l10n!.moreFromArtist,
                  ),
                  _buildSuggestedPlaylists(playlistHeight),
                  _buildSuggestedPlaylists(playlistHeight, showOnlyLiked: true),
                  _buildCurrentMonthRecapSection(),
                  _buildRecommendedSongsSection(),
                  const MiniPlayerBottomSpace(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildJumpBackIn() {
    return ValueListenableBuilder<List>(
      valueListenable: userRecentlyPlayed,
      builder: (context, recent, _) => ArtistShelf(
        title: context.l10n!.jumpBackIn,
        icon: FluentIcons.history_24_filled,
        items: recent
            .whereType<Map>()
            .take(12)
            .map(Map<String, dynamic>.from)
            .toList(),
        subtitleOf: _artistOf,
        onTap: (song) {
          unawaited(audioHandler.playNow(song));
          if (isTv) unawaited(openPlayer(context));
        },
      ),
    );
  }

  Widget _buildSongShelf(
    Future<SongShelfData?> future, {
    required IconData icon,
    required String Function(String basedOn) title,
  }) {
    return FutureBuilder<SongShelfData?>(
      future: future,
      builder: (context, snapshot) {
        if (_isWaiting(snapshot)) return const ShelfSkeleton();
        final shelf = snapshot.data;
        if (shelf == null) return const SizedBox.shrink();
        final sectionTitle = title(shelf.basedOn);
        return ArtistShelf(
          title: sectionTitle,
          icon: icon,
          items: shelf.songs,
          subtitleOf: _artistOf,
          onTap: (song) {
            unawaited(
              audioHandler.playPlaylistSong(
                playlist: {'title': sectionTitle, 'list': shelf.songs},
                songIndex: shelf.songs.indexOf(song),
                mix: 'mix',
              ),
            );
            if (isTv) unawaited(openPlayer(context));
          },
        );
      },
    );
  }

  Widget _buildArtists() {
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: _artistsFuture,
      builder: (context, snapshot) => _isWaiting(snapshot)
          ? const ShelfSkeleton(circular: true)
          : ArtistShelf(
              title: context.l10n!.artistsForYou,
              icon: FluentIcons.people_24_filled,
              items: snapshot.data ?? const [],
              circular: true,
              cubeIcon: FluentIcons.person_24_filled,
              onTap: (artist) => context.push(
                '/home/artist/${Uri.encodeComponent(artist['ytid'].toString())}',
                extra: artist,
              ),
            ),
    );
  }

  /// Whether to show a placeholder. A new user has nothing to wait for.
  bool _isWaiting(AsyncSnapshot<Object?> snapshot) =>
      snapshot.connectionState == ConnectionState.waiting &&
      userRecentlyPlayed.value.isNotEmpty;

  String _artistOf(Map<String, dynamic> song) =>
      song['artist']?.toString() ?? '';

  Widget _buildSuggestedPlaylists(
    double playlistHeight, {
    bool showOnlyLiked = false,
  }) {
    if (showOnlyLiked) {
      return ValueListenableBuilder<List<Map>>(
        valueListenable: userLikedPlaylists,
        builder: (_, likedPlaylists, __) => _buildSuggestedPlaylistsSection(
          playlistHeight,
          likedPlaylists
              .where((playlist) => !isArtistPlaylist(playlist))
              .take(recommendedCubesNumber)
              .toList(),
          showOnlyLiked: true,
        ),
      );
    }

    return AsyncLoader<List<dynamic>>(
      future: _suggestedPlaylistsFuture,
      builder: (context, playlists) =>
          _buildSuggestedPlaylistsSection(playlistHeight, playlists),
    );
  }

  Widget _buildSuggestedPlaylistsSection(
    double playlistHeight,
    List<dynamic> playlists, {
    bool showOnlyLiked = false,
  }) {
    if (playlists.isEmpty) return const SizedBox.shrink();

    final sectionTitle = showOnlyLiked
        ? context.l10n!.backToFavorites
        : context.l10n!.suggestedPlaylists;
    final itemsNumber = playlists.length.clamp(0, recommendedCubesNumber);
    final isLargeScreen = MediaQuery.of(context).size.width > 480;

    return Column(
      children: [
        SectionHeader(
          title: sectionTitle,
          icon: showOnlyLiked
              ? FluentIcons.heart_24_filled
              : FluentIcons.list_24_filled,
        ),
        ConstrainedBox(
          constraints: BoxConstraints(maxHeight: playlistHeight),
          child: isLargeScreen
              ? _buildHorizontalList(playlists, itemsNumber, playlistHeight)
              : _buildCarouselView(playlists, itemsNumber, playlistHeight),
        ),
      ],
    );
  }

  Widget _buildHorizontalList(
    List<dynamic> playlists,
    int itemCount,
    double height,
  ) {
    return ListView.builder(
      scrollDirection: Axis.horizontal,
      itemCount: itemCount,
      itemBuilder: (context, index) {
        final playlist = playlists[index];
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: RemoteTap(
            onTap: () => context.push('/home/playlist/${playlist['ytid']}'),
            child: PlaylistCube(playlist, size: height),
          ),
        );
      },
    );
  }

  Widget _buildCarouselView(
    List<dynamic> playlists,
    int itemCount,
    double height,
  ) {
    return CarouselView.weighted(
      flexWeights: const <int>[3, 2, 1],
      itemSnapping: true,
      onTap: (index) =>
          context.push('/home/playlist/${playlists[index]['ytid']}'),
      children: List.generate(itemCount, (index) {
        return PlaylistCube(playlists[index], size: height * 2);
      }),
    );
  }

  Widget _buildRecommendedSongsSection() {
    return AsyncLoader<List<dynamic>>(
      future: _recommendedSongsFuture,
      builder: (context, data) {
        if (data.isEmpty) return const SizedBox.shrink();
        return _buildRecommendedForYouSection(context, data);
      },
    );
  }

  Widget _buildCurrentMonthRecapSection() {
    return ValueListenableBuilder<bool>(
      valueListenable: wrappedEnabled,
      builder: (_, isEnabled, __) {
        if (!isEnabled) return const SizedBox.shrink();

        final currentMonthKey = listeningStatsMonthKey(DateTime.now());
        final monthStats = listeningStatsService.monthStats(currentMonthKey);
        final songs = listeningStatsService.monthTopSongs(currentMonthKey);
        final displayMinutes = monthDisplayMinutes(monthStats);
        if (displayMinutes <= 0 && songs.isEmpty) {
          return const SizedBox.shrink();
        }

        final previewSongs = songs.take(wrappedShareSongsLimit).toList();
        final periodLabel = formatMonthPeriodLabel(
          Localizations.localeOf(context),
          currentMonthKey,
        );

        return Column(
          children: [
            SectionHeader(
              title: context.l10n!.timeMachine,
              icon: FluentIcons.data_trending_24_filled,
            ),
            ListeningRecapCard(
              periodLabel: periodLabel,
              minutes: displayMinutes,
              songs: previewSongs,
              onSongTap: (index) => _playRecapSongs(previewSongs, index),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 10, 8, 0),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.tonalIcon(
                  onPressed: () => context.push('/home/timeMachine'),
                  icon: const Icon(FluentIcons.arrow_right_24_regular),
                  label: Text(context.l10n!.listeningStats),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Future<void> _playRecapSongs(
    List<Map<String, dynamic>> songs,
    int index,
  ) async {
    if (songs.isEmpty) return;
    await audioHandler.playPlaylistSong(
      playlist: {'title': context.l10n!.timeMachine, 'list': songs},
      songIndex: index,
    );
  }

  Widget _buildRecommendedForYouSection(
    BuildContext context,
    List<dynamic> data,
  ) {
    return RecommendedSongsSection(
      title: context.l10n!.recommendedForYou,
      songs: data,
      listKeyPrefix: 'home_recommended',
    );
  }
}
