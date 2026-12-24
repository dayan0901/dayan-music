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
import 'package:material_ui/material_ui.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/main.dart';
import 'package:musify/services/assistant_activities.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/services/listening_stats_service.dart';
import 'package:musify/services/mood_mixes.dart';
import 'package:musify/services/playlists_manager.dart';
import 'package:musify/services/profile_service.dart';
import 'package:musify/services/song_assistant.dart';
import 'package:musify/services/taste_feedback.dart';
import 'package:musify/services/taste_profile.dart';
import 'package:musify/utilities/app_utils.dart';
import 'package:musify/utilities/mediaitem.dart';
import 'package:musify/widgets/home/mood_style.dart';
import 'package:musify/widgets/song_bar.dart';

extension AssistantActivityLabel on AssistantActivity {
  String label(BuildContext context) {
    final l10n = context.l10n!;
    return switch (this) {
      AssistantActivity.mix => l10n.askMix,
      AssistantActivity.artists => l10n.askArtists,
      AssistantActivity.playlist => l10n.askPlaylist,
      AssistantActivity.podcasts => l10n.askPodcasts,
      AssistantActivity.listening => l10n.askListening,
      AssistantActivity.improve => l10n.askImprove,
      AssistantActivity.deepDive => l10n.askDeepDive,
    };
  }

  IconData get icon => switch (this) {
    AssistantActivity.mix => FluentIcons.sparkle_24_regular,
    AssistantActivity.artists => FluentIcons.person_search_24_regular,
    AssistantActivity.playlist => FluentIcons.apps_list_24_regular,
    AssistantActivity.podcasts => FluentIcons.mic_24_regular,
    AssistantActivity.listening => FluentIcons.data_histogram_24_regular,
    AssistantActivity.improve => FluentIcons.thumb_like_24_regular,
    AssistantActivity.deepDive => FluentIcons.info_24_regular,
  };
}

/// Text that is written letter by letter, like an answer in a conversation.
class TypedText extends StatelessWidget {
  const TypedText(this.text, {super.key, required this.style});

  final String text;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final letters = text.characters;
    if (MediaQuery.disableAnimationsOf(context)) {
      return Text(text, style: style);
    }
    return TweenAnimationBuilder<int>(
      key: ValueKey(text),
      duration: Duration(milliseconds: (letters.length * 18).clamp(200, 1400)),
      tween: IntTween(begin: 0, end: letters.length),
      // The rest is there but invisible, so that nothing below jumps.
      builder: (_, count, _) => Text.rich(
        TextSpan(
          children: [
            TextSpan(text: letters.take(count).toString()),
            TextSpan(
              text: letters.skip(count).toString(),
              style: const TextStyle(color: Colors.transparent),
            ),
          ],
        ),
        style: style,
        semanticsLabel: text,
      ),
    );
  }
}

/// One conversation about [activity]. Questions are answered by tapping.
class AssistantActivityPanel extends StatefulWidget {
  const AssistantActivityPanel({
    super.key,
    required this.activity,
    this.request = '',
  });

  final AssistantActivity activity;

  /// What the user typed, when they did not tap.
  final String request;

  @override
  State<AssistantActivityPanel> createState() => _AssistantActivityPanelState();
}

class _AssistantActivityPanelState extends State<AssistantActivityPanel> {
  late String _reply;
  bool _isBusy = false;
  List<Map> _songs = const [];
  bool _isAnswered = false;
  int _rating = 0;
  ListeningSummary? _summary;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_isStarted) return;
    _isStarted = true;
    _start();
  }

  bool _isStarted = false;

  void _start() {
    final l10n = context.l10n!;
    switch (widget.activity) {
      case AssistantActivity.mix:
        _reply = l10n.askMixQuestion;
      case AssistantActivity.playlist:
        _reply = l10n.askPlaylistQuestion;
      case AssistantActivity.podcasts:
        _reply = l10n.askPodcastsQuestion;
        final topic = podcastTopic(widget.request);
        if (topic.isNotEmpty) {
          _load(() => findPodcasts(topic), l10n.askPodcastsFound(topic));
        }
      case AssistantActivity.artists:
        _reply = l10n.askArtistsSearching;
        _load(discoverArtists, l10n.askArtistsFound);
      case AssistantActivity.improve:
        _reply = l10n.askImproveSearching;
        _load(songsToRate, l10n.askImproveQuestion);
      case AssistantActivity.listening:
        _showListening();
      case AssistantActivity.deepDive:
        _showSong();
    }
  }

  void _load(Future<List<Map>> Function() load, String reply) =>
      unawaited(_run(load, (songs) => reply));

  /// Does something that takes a while and says how it went.
  Future<void> _run(
    Future<List<Map>> Function() load,
    String Function(List<Map> songs) reply,
  ) async {
    final l10n = context.l10n!;
    setState(() {
      _isBusy = true;
      _isAnswered = true;
      _songs = const [];
    });
    var songs = const <Map>[];
    var answer = l10n.assistantNothing;
    try {
      songs = await load();
      if (songs.isNotEmpty) answer = reply(songs);
    } catch (e, stackTrace) {
      logger.log('Assistant activity failed', error: e, stackTrace: stackTrace);
      answer = l10n.noConnection;
    }
    if (!mounted) return;
    setState(() {
      _isBusy = false;
      _songs = songs;
      _reply = answer;
    });
  }

  void _playAll(List<Map> songs) => unawaited(
    audioHandler.addPlaylistToQueue(
      songs,
      replace: true,
      startIndex: 0,
      shuffle: false,
      mix: 'mix',
    ),
  );

  void _createMix(Mood? mood) {
    final l10n = context.l10n!;
    unawaited(
      _run(() => songsForPlaylist(mood: mood, count: 25), (songs) {
        _playAll(songs);
        return l10n.assistantMix(songs.length);
      }),
    );
  }

  void _buildPlaylist({Mood? mood, String? artist, required String name}) {
    final l10n = context.l10n!;
    final user = userProfile.value?.firstName ?? '';
    final title = user.isEmpty ? name : l10n.playlistFor(name, user);
    unawaited(
      _run(() => songsForPlaylist(mood: mood, artist: artist, count: 20), (
        songs,
      ) {
        if (!mounted) return '';
        final (_, id) = createCustomPlaylist(
          title,
          songs.first['image']?.toString(),
          context,
        );
        addSongsInCustomPlaylist(context, id, songs);
        return l10n.askPlaylistDone(title, songs.length);
      }),
    );
  }

  void _showListening() {
    final l10n = context.l10n!;
    final month = listeningStatsService.availableMonthKeys.firstOrNull;
    final summary = ListeningSummary.of(
      month == null
          ? const []
          : listeningStatsService.monthTopSongs(month, limit: 50),
    );
    _isAnswered = true;
    if (summary.isEmpty) {
      _reply = l10n.askListeningEmpty;
      return;
    }
    _summary = summary;
    _songs = summary.songs;
    _reply = l10n.askListeningAnswer(
      summary.minutes,
      summary.artists.join(', '),
    );
  }

  void _showSong() {
    final l10n = context.l10n!;
    final item = audioHandler.mediaItem.value;
    final song = item == null
        ? userRecentlyPlayed.value.whereType<Map>().firstOrNull
        : mediaItemToMap(item);
    _isAnswered = true;
    if (song == null) {
      _reply = l10n.assistantNothingPlaying;
      return;
    }
    _reply = l10n.askDeepDiveAnswer(
      '${song['title']}',
      splitArtists(song).join(', '),
    );
    _load(
      () async => (await getSongsRelatedTo(song)).whereType<Map>().toList(),
      _reply,
    );
  }

  void _rate({required bool isLiked}) {
    final l10n = context.l10n!;
    final song = _songs[_rating];
    unawaited(HapticFeedback.lightImpact());
    if (isLiked) {
      unawaited(updateSongLikeStatus(song['ytid'], true, songData: song));
    } else {
      setNotForMe(song, isHidden: true);
    }
    setState(() {
      _rating++;
      if (_rating >= _songs.length) {
        _songs = const [];
        _reply = l10n.askImproveDone;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TypedText(
          _reply,
          style: TextStyle(
            fontFamily: 'Outfit',
            color: colors.onSurface,
            fontSize: 22,
            height: 1.3,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 18),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 350),
          child: _isBusy
              ? const Padding(
                  key: ValueKey('busy'),
                  padding: EdgeInsets.all(24),
                  child: Center(child: CircularProgressIndicator()),
                )
              : Column(
                  key: ValueKey('$_isAnswered$_rating${_songs.length}'),
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: _buildAnswers(context),
                ),
        ),
      ],
    );
  }

  List<Widget> _buildAnswers(BuildContext context) {
    if (!_isAnswered) return [_buildChoices(context)];
    if (_songs.isEmpty) return const [];
    return switch (widget.activity) {
      AssistantActivity.improve => _buildRating(context),
      AssistantActivity.artists => _buildArtists(context),
      AssistantActivity.listening => [if (_summary != null) _songList(_songs)],
      _ => [_songList(_songs)],
    };
  }

  Widget _buildChoices(BuildContext context) {
    final l10n = context.l10n!;
    final artists = rankArtists(loadSongTaste()).take(4);
    final choices = switch (widget.activity) {
      AssistantActivity.podcasts => [
        for (final topic in [
          l10n.topicComedy,
          l10n.topicStories,
          l10n.topicMotivation,
          l10n.topicScience,
          l10n.topicSport,
          l10n.topicNews,
        ])
          (
            null as IconData?,
            topic,
            () => unawaited(
              _run(
                () => findPodcasts(topic),
                (_) => l10n.askPodcastsFound(topic),
              ),
            ),
          ),
      ],
      AssistantActivity.playlist => [
        for (final mood in Mood.values)
          (
            mood.icon,
            mood.label(context),
            () => _buildPlaylist(mood: mood, name: mood.label(context)),
          ),
        for (final artist in artists)
          (
            FluentIcons.person_24_filled,
            artist,
            () => _buildPlaylist(artist: artist, name: artist),
          ),
      ],
      _ => [
        for (final mood in [null, ...Mood.values])
          (mood.icon, mood.label(context), () => _createMix(mood)),
      ],
    };

    return Wrap(
      spacing: 8,
      runSpacing: 4,
      children: [
        for (final (icon, label, onTap) in choices)
          ActionChip(
            avatar: icon == null ? null : Icon(icon, size: 18),
            label: Text(label),
            onPressed: () {
              unawaited(HapticFeedback.selectionClick());
              onTap();
            },
          ),
      ],
    );
  }

  Widget _songList(List<Map> songs) => Column(
    children: [
      for (final (index, song) in songs.take(12).indexed)
        SongBar(
          song,
          true,
          key: ValueKey('ask_${song['ytid']}'),
          showMusicDuration: true,
          backgroundColor: Theme.of(context).colorScheme.surfaceContainerHigh
              .withValues(alpha: 0.75),
          borderRadius: getItemBorderRadius(index, songs.take(12).length),
          onPlay: () => unawaited(audioHandler.playNow(song)),
        ),
    ],
  );

  List<Widget> _buildArtists(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return [
      for (final song in _songs)
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: CircleAvatar(
            radius: 25,
            backgroundColor: colors.primaryContainer,
            foregroundImage: NetworkImage(song['image'].toString()),
            onForegroundImageError: (_, _) {},
            child: const Icon(FluentIcons.person_24_filled),
          ),
          title: Text(
            splitArtists(song).first,
            style: TextStyle(
              color: colors.onSurface,
              fontWeight: FontWeight.w700,
            ),
          ),
          subtitle: Text(
            '${song['title']}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: Icon(
            FluentIcons.play_circle_24_filled,
            color: colors.primary,
            size: 32,
          ),
          onTap: () {
            final artist = splitArtists(song).first;
            unawaited(playMix('songs by $artist'));
            setState(() => _reply = context.l10n!.assistantPlaying(artist));
          },
        ),
    ];
  }

  List<Widget> _buildRating(BuildContext context) {
    final l10n = context.l10n!;
    final song = _songs[_rating];
    return [
      _songList([song]),
      const SizedBox(height: 14),
      Row(
        children: [
          Expanded(
            child: OutlinedButton.icon(
              icon: const Icon(FluentIcons.thumb_dislike_24_regular),
              label: Text(l10n.notForMe),
              onPressed: () => _rate(isLiked: false),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: FilledButton.icon(
              icon: const Icon(FluentIcons.heart_24_filled),
              label: Text(l10n.iLikeIt),
              onPressed: () => _rate(isLiked: true),
            ),
          ),
        ],
      ),
    ];
  }
}
