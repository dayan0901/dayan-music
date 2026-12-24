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
import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:http/http.dart' as http;
import 'package:musify/services/settings_manager.dart';
import 'package:musify/services/youtube/community_ways.dart';
import 'package:musify/services/youtube/engine_settings.dart';
import 'package:musify/services/youtube/song_engine.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

/// Where the repair file is kept. The second address is a public copy of the
/// first, for networks that block it.
const repairAddresses = [
  'https://raw.githubusercontent.com/dayan0901/dayan-online-repair/HEAD/repair.json',
  'https://cdn.jsdelivr.net/gh/dayan0901/dayan-online-repair/repair.json',
];

/// Only files signed with the owner's repair key are accepted.
const repairPublicKey = 'rk5XV91gkrmN7P1iB2/5Jwot/ceOVHVXI6wpw9jYJH0=';

final engineRepair = EngineRepair();

enum RepairResult { repaired, upToDate, unreachable }

/// Brings song playback back to life after a change at YouTube, without a new
/// version of the app and without anybody doing anything.
///
/// When songs can not be found any more, [otherWays] offers in this order:
/// spare ways that are built in, a small file signed by the owner, and what
/// the open yt-dlp project uses, which is usually up to date within days.
/// The engine only takes one that brings whole songs.
///
/// All of these can only change how the app introduces itself to YouTube.
/// Where requests go is fixed in the app.
class EngineRepair {
  EngineRepair({
    http.Client? client,
    this.addresses = repairAddresses,
    this.publicKey = repairPublicKey,
    DateTime Function()? now,
  }) : _client = client ?? http.Client(),
       _now = now ?? DateTime.now;

  static const _storageKey = 'engineRepair';
  static const _foundWayKey = 'engineFoundWay';
  static const _maxBytes = 32 * 1024;
  static const _regularly = Duration(hours: 12);

  /// How long a way that was found is used before the usual one gets another
  /// chance.
  static const _foundWayLifetime = Duration(days: 7);

  final http.Client _client;
  final List<String> addresses;
  final String publicKey;
  final DateTime Function() _now;

  DateTime? _checkedAt;
  Future<RepairResult>? _running;

  /// The newest settings by the owner: built in, or from a repair file.
  EngineSettings _official = builtInEngineSettings;

  /// Uses the last repair again.
  Future<void> start() async {
    _official = songEngine.settings;
    songEngine
      ..otherWays = otherWays
      ..onNewWay = _keepWay;
    final box = Hive.box('settings');
    final stored = box.get(_storageKey);
    if (stored is String) _apply(await read(stored));
    _useKeptWay(box.get(_foundWayKey));
  }

  /// Looks for a newer repair now and then.
  Future<void> checkRegularly() async {
    if (!offlineMode.value && _isDue(_regularly)) await check();
  }

  /// For the user who asks for a repair: looks for one, then tries whether
  /// songs play, and finds another way if they do not.
  Future<RepairResult> repairNow() async {
    songEngine.startFresh();
    final result = await check();
    final hasChanged = await songEngine.repairIfBroken(isWanted: true);
    return hasChanged ? RepairResult.repaired : result;
  }

  /// Settings to try when songs can not be found, best first.
  Stream<EngineSettings> otherWays() async* {
    final tried = [songEngine.settings];
    bool isNew(EngineSettings way) {
      if (tried.any(way.isSameWay)) return false;
      tried.add(way);
      return true;
    }

    Iterable<EngineSettings> official() => [
      _official,
      for (final spare in _official.spares) _official.withPlayer(spare),
    ].where(isNew);

    if (offlineMode.value) return;
    yield* Stream.fromIterable(official());
    if (await check() == RepairResult.repaired) {
      yield* Stream.fromIterable(official());
    }
    final list = await _loadCommunityList();
    if (list == null) return;
    yield* Stream.fromIterable(readCommunityWays(list, _official).where(isNew));
  }

  Future<String?> _loadCommunityList() async {
    for (final address in communityAddresses) {
      try {
        final response = await _client
            .get(Uri.parse(address))
            .timeout(const Duration(seconds: 10));
        if (response.statusCode == 200) return response.body;
      } catch (_) {
        continue;
      }
    }
    return null;
  }

  /// Remembers a way that works, for when the app is opened again.
  void _keepWay(EngineSettings way) {
    _use(way);
    final box = Hive.box('settings');
    if (way.isSameWay(_official)) {
      unawaited(box.delete(_foundWayKey));
      return;
    }
    unawaited(
      box.put(
        _foundWayKey,
        jsonEncode({
          'until': _now().add(_foundWayLifetime).millisecondsSinceEpoch,
          'way': way.toJson(),
        }),
      ),
    );
  }

  void _useKeptWay(Object? stored) {
    if (stored is! String) return;
    try {
      final data = jsonDecode(stored) as Map;
      final way = EngineSettings.tryRead(data['way']);
      final isCurrent =
          _now().millisecondsSinceEpoch < (data['until'] as int) &&
          // Newer settings by the owner are better.
          way?.revision == _official.revision;
      if (way != null && isCurrent) _use(way);
    } catch (_) {
      // Damaged: the usual way is used.
    }
  }

  void _use(EngineSettings settings) {
    songEngine.settings = settings;
    YoutubeHttpClient.webClientVersion = settings.webVersion;
  }

  bool _isDue(Duration interval) {
    final checkedAt = _checkedAt;
    return checkedAt == null || _now().difference(checkedAt) >= interval;
  }

  Future<RepairResult> check() =>
      _running ??= _check().whenComplete(() => _running = null);

  Future<RepairResult> _check() async {
    _checkedAt = _now();
    for (final address in addresses) {
      try {
        final response = await _client
            .get(Uri.parse(address))
            .timeout(const Duration(seconds: 6));
        if (response.statusCode != 200 ||
            response.bodyBytes.length > _maxBytes) {
          continue;
        }
        final settings = await read(response.body);
        if (settings == null) continue;
        if (_apply(settings)) {
          await Hive.box('settings').put(_storageKey, response.body);
          return RepairResult.repaired;
        }
        // Up to date here means up to date everywhere: the copy is older.
        return RepairResult.upToDate;
      } catch (_) {
        continue;
      }
    }
    return RepairResult.unreachable;
  }

  bool _apply(EngineSettings? settings) {
    if (settings == null ||
        settings.revision <= _official.revision ||
        settings.revision <= songEngine.settings.revision) {
      return false;
    }
    _official = settings;
    _use(settings);
    return true;
  }

  /// The settings in a repair file, or null when it was not signed by the
  /// owner or makes no sense.
  Future<EngineSettings?> read(String file) async {
    try {
      final data = jsonDecode(file) as Map;
      final payload = data['settings'] as String;
      final isGenuine = await Ed25519().verify(
        utf8.encode(payload),
        signature: Signature(
          base64Decode(data['signature'] as String),
          publicKey: SimplePublicKey(
            base64Decode(publicKey),
            type: KeyPairType.ed25519,
          ),
        ),
      );
      return isGenuine ? EngineSettings.tryRead(jsonDecode(payload)) : null;
    } catch (_) {
      return null;
    }
  }
}
