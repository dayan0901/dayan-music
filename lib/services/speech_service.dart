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

import 'package:audio_service/audio_service.dart';
import 'package:musify/main.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/services/listening_stats_service.dart';
import 'package:musify/services/native_bridge.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/utilities/dj_lines.dart';
import 'package:musify/utilities/platform_utils.dart';
import 'package:musify/utilities/speech_text.dart';

StreamSubscription<MediaItem?>? _subscription;

/// The last song that was announced, so that it is not announced twice when it
/// was asked for and every song is announced.
String? _announcedSongId;
int _speechId = 0;

/// Songs the DJ lets pass without a word.
const _djPause = 2;
int _songsUntilDj = 0;
bool _hasDjSpoken = false;
String? _currentArtist;

/// Introduces songs as they start, when the user chose that.
void startSongAnnouncements() {
  if (!isMobilePlatform && !isWeb) return;
  _subscription ??= audioHandler.mediaItem.listen((item) {
    final id = item?.extras?['ytid']?.toString();
    if (item == null || id == null || id == _announcedSongId) return;
    final previousArtist = _currentArtist;
    _currentArtist = item.artist;
    _announcedSongId = id;
    if (item.extras?['isLive'] == true) return;

    switch (spokenAnnouncements.value) {
      case SpokenAnnouncements.everySong:
        unawaited(_announce(title: item.title, artist: item.artist ?? ''));
      case SpokenAnnouncements.dj:
        // Talking before every song would soon be too much.
        if (_songsUntilDj-- > 0) return;
        _songsUntilDj = _djPause;
        unawaited(_introduce(item, id, previousArtist));
      case SpokenAnnouncements.off:
      case SpokenAnnouncements.requests:
        break;
    }
  });
}

Future<void> _introduce(MediaItem item, String id, String? previousArtist) {
  final announcement = songAnnouncement(
    title: item.title,
    artist: item.artist ?? '',
  );
  if (announcement.languageTag != 'en-IN') {
    return _speak(announcement.text, announcement.languageTag);
  }

  // The current play is already counted, so earlier ones are one less.
  final known = userRecentlyPlayed.value
      .whereType<Map>()
      .where((song) => song['ytid'] == id)
      .firstOrNull;
  final stats = listeningStatsService
      .yearTopSongs()
      .where((song) => song['ytid'] == id)
      .firstOrNull;
  final plays = stats?['playCount'] ?? known?['listeningCount'] ?? 0;
  final isFirst = !_hasDjSpoken;
  _hasDjSpoken = true;
  return _speak(
    djLine(
      DjFacts(
        name: announcement.name,
        now: DateTime.now(),
        playCount: plays is int ? plays : 0,
        isLiked: isSongAlreadyLiked(id),
        lastPlayed: DateTime.tryParse(stats?['lastPlayed']?.toString() ?? ''),
        artist: item.artist,
        previousArtist: previousArtist,
        isFirst: isFirst,
      ),
    ),
    announcement.languageTag,
  );
}

/// Says the name of a song the user just searched for.
void announceRequestedSong(
  Map song, {
  String? query,
  bool preferHindi = false,
}) {
  if (spokenAnnouncements.value == SpokenAnnouncements.off) return;
  _announcedSongId = song['ytid']?.toString();
  unawaited(
    _announce(
      title: song['title']?.toString() ?? '',
      artist: song['artist']?.toString() ?? '',
      query: query,
      preferHindi: preferHindi,
    ),
  );
}

Future<void> _announce({
  required String title,
  required String artist,
  String? query,
  bool preferHindi = false,
}) {
  final announcement = songAnnouncement(
    title: title,
    artist: artist,
    query: query,
    preferHindi: preferHindi,
  );
  return _speak(announcement.text, announcement.languageTag);
}

/// Answers the user out loud, e.g. "Playing a mix of 20 songs".
void speakReply(String text, {bool isHindi = false}) {
  if (spokenAnnouncements.value == SpokenAnnouncements.off) return;
  unawaited(_speak(text, isHindi ? 'hi-IN' : 'en-IN'));
}

Future<void> _speak(String text, String languageTag) async {
  if (!isMobilePlatform && !isWeb || text.trim().isEmpty) return;
  final id = ++_speechId;
  try {
    await audioHandler.setDucked(true);
    await NativeBridge.speak(
      text,
      languageTag: languageTag,
    ).timeout(const Duration(seconds: 15));
  } catch (e, stackTrace) {
    logger.log('Speaking failed', error: e, stackTrace: stackTrace);
  } finally {
    // A newer announcement keeps the music low until it is done itself.
    if (id == _speechId) await audioHandler.setDucked(false);
  }
}
