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

import 'package:flutter/foundation.dart';

/// How the app introduces itself to YouTube. This is what YouTube changes most
/// often, so it can be replaced from outside; see `engine_repair.dart`.
class EngineSettings {
  const EngineSettings({
    required this.revision,
    required this.player,
    required this.music,
    required this.webVersion,
    this.spares = const [],
  });

  /// Reads settings from a repair file. Returns null unless every part is
  /// something the engine can work with.
  static EngineSettings? tryRead(Object? data) {
    if (data is! Map) return null;
    final revision = data['revision'];
    final player = _readClient(data['player']);
    final music = _readClient(data['music']);
    final webVersion = data['webVersion'];
    if (revision is! int ||
        revision < 1 ||
        player == null ||
        player['userAgent'] is! String ||
        music == null ||
        webVersion is! String ||
        !_isPlain(webVersion)) {
      return null;
    }
    final spares = data['spares'];
    return EngineSettings(
      revision: revision,
      player: player,
      music: music,
      webVersion: webVersion,
      spares: [
        if (spares is List)
          for (final spare in spares.take(10).map(_readClient))
            if (spare != null && spare['userAgent'] is String) spare,
      ],
    );
  }

  Map<String, Object> toJson() => {
    'revision': revision,
    'player': player,
    'music': music,
    'webVersion': webVersion,
    'spares': spares,
  };

  EngineSettings withPlayer(Map<String, Object> player) => EngineSettings(
    revision: revision,
    player: player,
    music: music,
    webVersion: webVersion,
    spares: spares,
  );

  /// Whether both ask YouTube for songs in the same way.
  bool isSameWay(EngineSettings other) => mapEquals(player, other.player);

  static Map<String, Object>? _readClient(Object? data) {
    if (data is! Map || data.length > 30) return null;
    final client = <String, Object>{};
    for (final MapEntry(:key, :value) in data.entries) {
      if (key is! String) return null;
      if (value is String
          ? !_isPlain(value)
          : value is! num && value is! bool) {
        return null;
      }
      client[key] = value as Object;
    }
    final isComplete =
        client['clientName'] is String && client['clientVersion'] is String;
    return isComplete ? client : null;
  }

  /// Values end up in request headers, where line breaks would do harm.
  static bool _isPlain(String value) =>
      value.isNotEmpty && RegExp(r'^[\x20-\x7E]{1,400}$').hasMatch(value);

  /// Counts up with every repair. An app never goes back to a lower one.
  final int revision;

  /// The client that songs are asked for with.
  final Map<String, Object> player;

  /// Clients to ask with when [player] stops working, best first.
  final List<Map<String, Object>> spares;

  /// The client that related songs are asked for with.
  final Map<String, Object> music;

  /// Version of the website, used for searching.
  final String webVersion;

  String get userAgent => player['userAgent']! as String;
}

const _userAgent =
    'Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 '
    '(KHTML, like Gecko) Version/26.0 Safari/605.1.15';

/// What this version of the app was built and tested with. When these change,
/// raise the revision above that of the last repair file.
const builtInEngineSettings = EngineSettings(
  revision: 1,
  player: {
    'clientName': 'VISIONOS',
    'clientVersion': '1.02',
    'deviceMake': 'Apple',
    'deviceModel': 'RealityDevice17,1',
    'userAgent': _userAgent,
    'osName': 'visionOS',
    'osVersion': '26.5.23O471',
    'hl': 'en',
    'timeZone': 'UTC',
    'utcOffsetMinutes': 0,
  },
  music: {
    'clientName': 'WEB_REMIX',
    'clientVersion': '1.20260707.12.00',
    'hl': 'en',
  },
  webVersion: '2.20260708.00.00',
  // Whole songs, tested in December 2026.
  spares: [
    {
      'clientName': 'IOS_PRODUCER',
      'clientVersion': '0.147.945',
      'deviceMake': 'Apple',
      'deviceModel': 'iPhone16,2',
      'userAgent':
          'com.google.ios.youtubeproducer/0.147.945 '
          '(iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)',
      'osName': 'iPhone',
      'osVersion': '18.3.2.22D82',
      'hl': 'en',
      'timeZone': 'UTC',
      'utcOffsetMinutes': 0,
    },
  ],
);
