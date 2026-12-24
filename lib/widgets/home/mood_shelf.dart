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
import 'package:musify/extensions/l10n.dart';
import 'package:musify/main.dart';
import 'package:musify/screens/now_playing_page.dart';
import 'package:musify/services/mood_guide.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/utilities/tv.dart';
import 'package:musify/widgets/artist_shelf.dart';

/// Songs for this moment: like those of the last hour, or like what the user
/// usually plays at this time of the day.
class MoodShelf extends StatefulWidget {
  const MoodShelf({super.key});

  @override
  State<MoodShelf> createState() => _MoodShelfState();
}

class _MoodShelfState extends State<MoodShelf> {
  SongsForNow? _now;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    moodGuide.changes.addListener(_schedule);
    externalRecommendations.addListener(_schedule);
    // Leaves the network to what the user does right after opening the app.
    _timer = Timer(const Duration(milliseconds: 900), _load);
  }

  @override
  void dispose() {
    moodGuide.changes.removeListener(_schedule);
    externalRecommendations.removeListener(_schedule);
    _timer?.cancel();
    super.dispose();
  }

  /// A few songs skipped one after the other count as one change.
  void _schedule() {
    _timer?.cancel();
    _timer = Timer(const Duration(seconds: 3), _load);
  }

  Future<void> _load() async {
    SongsForNow? now;
    if (canLearnMood && !offlineMode.value) {
      try {
        now = await moodGuide.songsForNow();
      } catch (e, stackTrace) {
        logger.log('Mood row failed', error: e, stackTrace: stackTrace);
        return;
      }
    }
    if (mounted) setState(() => _now = now);
  }

  String _title(BuildContext context, SongsForNow now) {
    final l10n = context.l10n!;
    if (!now.isFromHabit) return l10n.nowForYourMood;
    return switch (DateTime.now().hour) {
      >= 5 && < 12 => l10n.nowMorning,
      >= 12 && < 17 => l10n.nowAfternoon,
      >= 17 && < 22 => l10n.nowEvening,
      _ => l10n.nowNight,
    };
  }

  @override
  Widget build(BuildContext context) {
    final now = _now;
    return AnimatedSize(
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: now == null
          ? const SizedBox(width: double.infinity)
          : AnimatedSwitcher(
              duration: const Duration(milliseconds: 260),
              child: ArtistShelf(
                key: ValueKey(now.songs.first['ytid']),
                title: _title(context, now),
                icon: FluentIcons.heart_pulse_24_filled,
                items: [
                  for (final song in now.songs) Map<String, dynamic>.from(song),
                ],
                subtitleOf: (song) => song['artist']?.toString().trim() ?? '',
                onTap: (song) => _play(context, now, song),
              ),
            ),
    );
  }

  void _play(BuildContext context, SongsForNow now, Map song) {
    final index = now.songs.indexWhere((s) => s['ytid'] == song['ytid']);
    unawaited(
      audioHandler.playPlaylistSong(
        playlist: {'title': _title(context, now), 'list': now.songs},
        songIndex: index < 0 ? 0 : index,
        shuffle: false,
        mix: 'now',
      ),
    );
    if (isTv) unawaited(openPlayer(context));
  }
}
