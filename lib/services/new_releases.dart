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

import 'package:flutter/foundation.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:musify/main.dart';
import 'package:musify/services/artist_service.dart';
import 'package:musify/services/data_manager.dart';
import 'package:musify/services/playlists_manager.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/utilities/platform_utils.dart';

const _storedKey = 'followedReleases';

/// Notices what the artists the user follows bring out. YouTube Music only
/// tells the year of a release, so the app remembers what an artist had and
/// calls the rest new.
class NewReleases extends ChangeNotifier {
  NewReleases({
    List<Map> Function()? followed,
    Future<Map<String, dynamic>?> Function(Map artist)? loadProfile,
    DateTime Function()? now,
    this.pause = const Duration(milliseconds: 400),
  }) : _followed = followed ?? getLikedArtistItems,
       _loadProfile = loadProfile ?? _freshProfile,
       _now = now ?? DateTime.now;

  final List<Map> Function() _followed;
  final Future<Map<String, dynamic>?> Function(Map artist) _loadProfile;
  final DateTime Function() _now;

  /// Between two artists, so that a long list does not get in the way.
  final Duration pause;

  static const _checkEvery = Duration(hours: 12);
  static const _isNewFor = Duration(days: 30);
  static const _maxArtists = 60;
  static const _shown = 20;

  bool _isChecking = false;

  static Future<Map<String, dynamic>?> _freshProfile(Map artist) =>
      getArtistProfile(
        artist['ytid'].toString(),
        forceRefresh: true,
        preferredName: artist['title']?.toString(),
        preferredImage: artist['image']?.toString(),
        preferredVerified: true,
      );

  /// What is known of each artist: the ids of all releases, the new ones and
  /// when that was looked up.
  Map<String, Map> _read() {
    final stored = Hive.box('user').get(_storedKey);
    return {
      if (stored is Map)
        for (final MapEntry(:key, :value) in stored.entries)
          if (value is Map) '$key': value,
    };
  }

  bool _isRecent(dynamic time, Duration limit) {
    if (time is! int) return false;
    final age = _now().difference(DateTime.fromMillisecondsSinceEpoch(time));
    return age < limit && !age.isNegative;
  }

  /// The new releases of everyone the user still follows, newest first.
  List<Map<String, dynamic>> get releases {
    final ids = {for (final artist in _followed()) '${artist['ytid']}'};
    final all = [
      for (final MapEntry(:key, :value) in _read().entries)
        if (ids.contains(key) && value['new'] is List)
          for (final release in value['new'] as List)
            if (release is Map && _isRecent(release['foundAt'], _isNewFor))
              Map<String, dynamic>.from(release),
    ]..sort((a, b) => (b['foundAt'] as int).compareTo(a['foundAt'] as int));
    return all.take(_shown).toList();
  }

  /// Looks at the artists that were not looked at for some hours.
  Future<void> check() async {
    if (_isChecking || isWeb || offlineMode.value) return;
    _isChecking = true;
    try {
      final artists = _followed().take(_maxArtists).toList();
      final known = _read();
      for (final artist in artists) {
        final id = '${artist['ytid']}';
        final before = known[id];
        if (_isRecent(before?['at'], _checkEvery)) continue;
        try {
          final profile = await _loadProfile(artist);
          final releases = profile?['releases'];
          if (releases is List && releases.isNotEmpty) {
            await _remember(id, before, releases.whereType<Map>().toList());
          }
        } catch (e, stackTrace) {
          logger.log('Releases not read', error: e, stackTrace: stackTrace);
        }
        await Future<void>.delayed(pause);
      }
      await _forgetOthers({for (final artist in _followed()) artist['ytid']});
    } finally {
      _isChecking = false;
    }
  }

  Future<void> _remember(String id, Map? before, List<Map> releases) async {
    final now = _now().millisecondsSinceEpoch;
    final knownIds = before?['ids'];
    final List<Map> found;
    if (knownIds is List) {
      found = [
        for (final release in releases)
          if (!knownIds.contains(release['ytid']) && _isOfThisTime(release))
            {...release, 'foundAt': now},
      ];
    } else {
      // Just followed: the newest one, so that there is something to hear.
      found = [
        // Songs of their own rather than a collection.
        for (final release in [
          ...releases.where(isSingleOrEpRelease),
          ...releases,
        ].where(_isOfThisTime).take(1))
          {...release, 'foundAt': now},
      ];
    }
    final entry = {
      'at': now,
      // A page may leave some out one day, which are not new the next.
      'ids': {
        if (knownIds is List) ...knownIds,
        for (final release in releases) release['ytid'],
      }.toList(),
      'new': [
        ...found.take(5),
        if (before?['new'] case final List earlier)
          for (final release in earlier)
            if (release is Map && _isRecent(release['foundAt'], _isNewFor))
              release,
      ].take(8).toList(),
    };
    await addOrUpdateData<Map>('user', _storedKey, {..._read(), id: entry});
    if (found.isNotEmpty) notifyListeners();
  }

  /// Old albums are sometimes added again. In January the last year is still
  /// recent.
  bool _isOfThisTime(Map release) {
    final year = int.tryParse('${release['year'] ?? ''}');
    if (year == null) return false;
    final now = _now();
    return year >= now.subtract(const Duration(days: 45)).year;
  }

  Future<void> _forgetOthers(Set<dynamic> followed) async {
    final known = _read();
    final kept = {
      for (final MapEntry(:key, :value) in known.entries)
        if (followed.contains(key)) key: value,
    };
    if (kept.length < known.length) {
      await addOrUpdateData<Map>('user', _storedKey, kept);
    }
  }
}

final newReleases = NewReleases();
