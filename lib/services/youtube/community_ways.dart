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

import 'package:musify/services/youtube/engine_settings.dart';

/// The list of YouTube clients of yt-dlp, a public domain project with many
/// contributors: github.com/yt-dlp/yt-dlp. The second address is a public copy.
const communityAddresses = [
  'https://raw.githubusercontent.com/yt-dlp/yt-dlp/HEAD/yt_dlp/extractor/youtube/_base.py',
  'https://cdn.jsdelivr.net/gh/yt-dlp/yt-dlp/yt_dlp/extractor/youtube/_base.py',
];

/// The ways to YouTube in [source] that this app can use, most promising
/// first. Empty when the list looks different than expected.
///
/// Only names and versions are read from it, never code. Whether they work is
/// for the engine to find out.
List<EngineSettings> readCommunityWays(String source, EngineSettings base) {
  final start = source.indexOf(
    RegExp(r'^INNERTUBE_CLIENTS\b', multiLine: true),
  );
  if (start < 0) return const [];
  final end = source.indexOf(RegExp(r'^\}', multiLine: true), start);
  final list = source.substring(start, end < 0 ? null : end);

  final clients = <String, ({Map<String, Object> values, String text})>{};
  // Each client is indented by four spaces, and so is its closing bracket.
  final entries = RegExp(
    r'''^ {4}['"](\w+)['"]: \{\n(.*?)^ {4}\}''',
    multiLine: true,
    dotAll: true,
  );
  for (final entry in entries.allMatches(list)) {
    final text = entry[2]!;
    final client = RegExp(
      r'''['"]client['"]: \{(.*?)\n\s*\}''',
      dotAll: true,
    ).firstMatch(text);
    if (client != null) {
      clients[entry[1]!] = (values: _readValues(client[1]!), text: text);
    }
  }

  final website = clients['web']?.values['clientVersion'];
  final music = clients['web_music']?.values;
  EngineSettings? way(Map<String, Object> player) => EngineSettings.tryRead({
    ...base.toJson(),
    'player': {'hl': 'en', 'timeZone': 'UTC', 'utcOffsetMinutes': 0, ...player},
    if (music != null) 'music': {'hl': 'en', ...music},
    'webVersion': ?website,
  });

  final promising = <EngineSettings>[];
  final others = <EngineSettings>[];
  for (final (:values, :text) in clients.values) {
    // The rest need a login, or parts of YouTube's website to run.
    if (!text.contains(RegExp('''REQUIRE_JS_PLAYER['"]: False''')) ||
        text.contains(RegExp('''REQUIRE_AUTH['"]: True'''))) {
      continue;
    }
    final settings = way(values);
    if (settings == null) continue;
    (text.contains('required=True') ? others : promising).add(settings);
  }
  return [...promising, ...others].take(8).toList();
}

Map<String, Object> _readValues(String text) {
  final line = RegExp(
    r'''^\s*['"](\w+)['"]: (?:'([^'\\]*)'|"([^"\\]*)"|(\d+)|(True|False)),''',
    multiLine: true,
  );
  return {
    for (final match in line.allMatches(text))
      match[1]!:
          match[2] ??
          match[3] ??
          (match[4] != null ? int.parse(match[4]!) : match[5] == 'True'),
  };
}
