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
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/screens/playlist_page.dart';
import 'package:musify/screens/user_songs_page.dart';
import 'package:musify/utilities/language_utils.dart';

// Preferences

final shouldWeCheckUpdates = ValueNotifier<bool?>(
  Hive.box('settings').get('shouldWeCheckUpdates', defaultValue: null),
);

final playNextSongAutomatically = ValueNotifier<bool>(
  Hive.box('settings').get('playNextSongAutomatically', defaultValue: true),
);

/// Cuts silent parts out of songs. Android only.
final skipSilence = ValueNotifier<bool>(
  Hive.box('settings').get('skipSilence', defaultValue: false),
);

/// Evens out loud and quiet songs. Android only.
final volumeLevelling = ValueNotifier<bool>(
  Hive.box('settings').get('volumeLevelling', defaultValue: false),
);

/// Fades each song out at its end and the next one in.
final smoothFade = ValueNotifier<bool>(
  Hive.box('settings').get('smoothFade', defaultValue: false),
);

/// Downloads liked songs by itself on Wi-Fi.
final autoDownloadLiked = ValueNotifier<bool>(
  Hive.box('settings').get('autoDownloadLiked', defaultValue: false),
);

/// When songs are announced by voice.
enum SpokenAnnouncements { off, requests, everySong, dj }

final spokenAnnouncements = ValueNotifier<SpokenAnnouncements>(
  _readSpokenAnnouncements(),
);

SpokenAnnouncements _readSpokenAnnouncements() {
  final name = Hive.box('settings').get('spokenAnnouncements');
  return SpokenAnnouncements.values.firstWhere(
    (value) => value.name == name,
    orElse: () => SpokenAnnouncements.requests,
  );
}

/// Whether new messages of friends are announced while the app is closed.
final messageAlerts = ValueNotifier<bool>(
  Hive.box('settings').get('messageAlerts', defaultValue: true),
);

final offlineMode = ValueNotifier<bool>(
  Hive.box('settings').get('offlineMode', defaultValue: false),
);

final wrappedEnabled = ValueNotifier<bool>(
  Hive.box('settings').get('wrappedEnabled', defaultValue: true),
);

final sponsorBlockSupport = ValueNotifier<bool>(
  Hive.box('settings').get('sponsorBlockSupport', defaultValue: false),
);

final externalRecommendations = ValueNotifier<bool>(
  Hive.box('settings').get('externalRecommendations', defaultValue: true),
);

final useProxy = ValueNotifier<bool>(
  Hive.box('settings').get('useProxy', defaultValue: false),
);

final audioQualitySetting = ValueNotifier<String>(
  Hive.box('settings').get('audioQuality', defaultValue: 'auto'),
);

final showAudioQualityBadge = ValueNotifier<bool>(
  Hive.box('settings').get('showAudioQualityBadge', defaultValue: false),
);

final syncedLyricsEnabled = ValueNotifier<bool>(
  Hive.box('settings').get('syncedLyricsEnabled', defaultValue: true),
);

/// The range the player supports. External controls such as MPRIS may use all
/// of it, while the in-app slider offers a narrower one.
const minPlaybackSpeed = 0.25;
const maxPlaybackSpeed = 3.0;

/// Clamps to the supported range. Anything unreadable means normal speed.
double normalizePlaybackSpeed(dynamic value) {
  if (value is! num || !value.isFinite) return 1;
  return value.clamp(minPlaybackSpeed, maxPlaybackSpeed).toDouble();
}

final playbackSpeed = ValueNotifier<double>(
  normalizePlaybackSpeed(Hive.box('settings').get('playbackSpeed')),
);

List<double> _readEqualizerGains() {
  final raw = Hive.box('settings')
      .get('equalizerBandGains', defaultValue: const <dynamic>[]);

  if (raw is List) {
    return raw.map((value) => value is num ? value.toDouble() : 0.0).toList();
  }

  return <double>[];
}

final equalizerEnabled = ValueNotifier<bool>(
  Hive.box('settings').get('equalizerEnabled', defaultValue: false),
);

final equalizerBandGains = ValueNotifier<List<double>>(_readEqualizerGains());

Locale languageSetting = getLocaleFromLanguageCode(
  Hive.box('settings').get('languageCode', defaultValue: 'en') as String,
);

String playlistSortSetting = Hive.box('settings')
    .get('playlistSortType', defaultValue: PlaylistSortType.default_.name);

String offlineSortSetting = Hive.box('settings')
    .get('offlineSortType', defaultValue: OfflineSortType.default_.name);

final shuffleNotifier = ValueNotifier<bool>(
  Hive.box('settings').get('shuffleEnabled', defaultValue: false),
);

final repeatNotifier = ValueNotifier<AudioServiceRepeatMode>(
  AudioServiceRepeatMode.values[Hive.box('settings')
      .get('repeatMode', defaultValue: 0)],
);

final localSyncEnabled = ValueNotifier<bool>(
  Hive.box('settings').get('localSyncEnabled', defaultValue: false),
);

final localSyncAutomatic = ValueNotifier<bool>(
  Hive.box('settings').get('localSyncAutomatic', defaultValue: true),
);

final localSyncLastSyncedAt = ValueNotifier<DateTime?>(
  _readDateTimeSetting('localSyncLastSyncedAt'),
);

// Non-storage notifiers

var sleepTimerNotifier = ValueNotifier<Duration?>(null);

// Server-Notifiers

final announcementURL = ValueNotifier<String?>(null);

DateTime? _readDateTimeSetting(String key) =>
    DateTime.tryParse(Hive.box('settings').get(key)?.toString() ?? '');

void reloadSettingsFromStorage() {
  final settings = Hive.box('settings');

  shouldWeCheckUpdates.value = settings.get(
    'shouldWeCheckUpdates',
    defaultValue: null,
  );
  playNextSongAutomatically.value = settings.get(
    'playNextSongAutomatically',
    defaultValue: false,
  );
  offlineMode.value = settings.get('offlineMode', defaultValue: false);
  wrappedEnabled.value = settings.get('wrappedEnabled', defaultValue: true);
  sponsorBlockSupport.value = settings.get(
    'sponsorBlockSupport',
    defaultValue: false,
  );
  externalRecommendations.value = settings.get(
    'externalRecommendations',
    defaultValue: true,
  );
  useProxy.value = settings.get('useProxy', defaultValue: false);
  audioQualitySetting.value = settings.get(
    'audioQuality',
    defaultValue: 'auto',
  );
  showAudioQualityBadge.value = settings.get(
    'showAudioQualityBadge',
    defaultValue: false,
  );
  syncedLyricsEnabled.value = settings.get(
    'syncedLyricsEnabled',
    defaultValue: true,
  );
  equalizerEnabled.value = settings.get(
    'equalizerEnabled',
    defaultValue: false,
  );
  skipSilence.value = settings.get('skipSilence', defaultValue: false);
  volumeLevelling.value = settings.get('volumeLevelling', defaultValue: false);
  smoothFade.value = settings.get('smoothFade', defaultValue: false);
  autoDownloadLiked.value = settings.get(
    'autoDownloadLiked',
    defaultValue: false,
  );
  spokenAnnouncements.value = _readSpokenAnnouncements();
  equalizerBandGains.value = _readEqualizerGains();
  playbackSpeed.value = normalizePlaybackSpeed(settings.get('playbackSpeed'));

  final restoredLanguageCode = settings.get('languageCode', defaultValue: 'en');
  if (restoredLanguageCode is String) {
    languageSetting = getLocaleFromLanguageCode(restoredLanguageCode);
  }

  final restoredPlaylistSort = settings.get(
    'playlistSortType',
    defaultValue: PlaylistSortType.default_.name,
  );
  if (restoredPlaylistSort is String) {
    playlistSortSetting = restoredPlaylistSort;
  }

  final restoredOfflineSort = settings.get(
    'offlineSortType',
    defaultValue: OfflineSortType.default_.name,
  );
  if (restoredOfflineSort is String) {
    offlineSortSetting = restoredOfflineSort;
  }

  shuffleNotifier.value = settings.get('shuffleEnabled', defaultValue: false);
  final restoredRepeatIndex = settings.get('repeatMode', defaultValue: 0);
  if (restoredRepeatIndex is int &&
      restoredRepeatIndex >= 0 &&
      restoredRepeatIndex < AudioServiceRepeatMode.values.length) {
    repeatNotifier.value = AudioServiceRepeatMode.values[restoredRepeatIndex];
  }

  localSyncEnabled.value = settings.get(
    'localSyncEnabled',
    defaultValue: false,
  );
  localSyncAutomatic.value = settings.get(
    'localSyncAutomatic',
    defaultValue: true,
  );

  localSyncLastSyncedAt.value = _readDateTimeSetting('localSyncLastSyncedAt');
}
