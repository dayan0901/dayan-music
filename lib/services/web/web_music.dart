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

import 'package:http/http.dart' as http;
import 'package:musify/main.dart';
import 'package:musify/services/content_filter.dart';
import 'package:musify/services/web/song_catalog.dart';
import 'package:musify/utilities/formatter.dart';

/// The songs of the browser version. Loaded once, and asked for as often as
/// needed.
Future<SongCatalog> get webCatalog async {
  try {
    return await (_catalog ??= _loadCatalog());
  } catch (_) {
    // The next request tries again.
    _catalog = null;
    rethrow;
  }
}

Future<SongCatalog>? _catalog;

Future<SongCatalog> _loadCatalog() async {
  for (var attempt = 0; ; attempt++) {
    try {
      final response = await http
          .get(Uri.base.resolve('data/catalog.json'))
          .timeout(const Duration(seconds: 60));
      if (response.statusCode != 200) {
        throw http.ClientException('Catalogue: ${response.statusCode}');
      }
      return SongCatalog.fromJson(utf8.decode(response.bodyBytes));
    } catch (e, stackTrace) {
      logger.log('Catalogue not loaded', error: e, stackTrace: stackTrace);
      if (attempt >= 2) rethrow;
      await Future<void>.delayed(Duration(seconds: 1 + attempt * 2));
    }
  }
}

/// Songs for what was typed: a YouTube link, or words.
Future<List<Map<String, dynamic>>> searchWebSongs(String query) async {
  final id = getSongId(query.trim());
  if (id != null && query.contains(RegExp('youtu|^[A-Za-z0-9_-]{11}\$'))) {
    final song = await _songFromLink(id);
    if (song != null) return [song];
  }
  final songs = (await webCatalog).search(query);
  return songs.where((song) => !isFilteredOut(song)).toList();
}

/// YouTube tells every website what a link is called.
Future<Map<String, dynamic>?> _songFromLink(String id) async {
  final known = (await webCatalog).song(id);
  if (known != null) return known;
  final response = await http
      .get(
        Uri.https('www.youtube.com', '/oembed', {
          'format': 'json',
          'url': 'https://www.youtube.com/watch?v=$id',
        }),
      )
      .timeout(const Duration(seconds: 12));
  if (response.statusCode != 200) return null;
  final data = jsonDecode(utf8.decode(response.bodyBytes)) as Map;
  return songLayoutFrom(
    id: id,
    videoTitle: '${data['title']}',
    author: '${data['author_name']}'.replaceFirst(RegExp(r' - Topic$'), ''),
  );
}

/// Songs related to one song, also for one from a link.
Future<List<Map<String, dynamic>>> relatedWebSongs(Map song) async {
  final catalog = await webCatalog;
  final related = catalog.related('${song['ytid']}');
  if (related.isNotEmpty) return related;
  final artist = '${song['artist'] ?? ''}';
  return [
    for (final other in catalog.search(artist))
      if (other['ytid'] != song['ytid']) other,
  ];
}

const _audiusPrefix = 'audius-';

bool isAudiusSong(Object? id) => '$id'.startsWith(_audiusPrefix);

/// Where the audio of a song from Audius is.
String audiusAddress(String id) => Uri.https(
  'api.audius.co',
  '/v1/tracks/${id.substring(_audiusPrefix.length)}/stream',
  {'app_name': 'Dayan'},
).toString();

/// Songs musicians offer on Audius for free. They are plain audio, so they go
/// on when the phone is locked.
Future<List<Map<String, dynamic>>> searchAudius(String query) async {
  final trimmed = query.trim();
  final response = await http
      .get(
        trimmed.isEmpty
            ? Uri.https('api.audius.co', '/v1/tracks/trending', {
                'app_name': 'Dayan',
              })
            : Uri.https('api.audius.co', '/v1/tracks/search', {
                'query': trimmed,
                'app_name': 'Dayan',
              }),
      )
      .timeout(const Duration(seconds: 12));
  if (response.statusCode != 200) return const [];
  final data = jsonDecode(utf8.decode(response.bodyBytes)) as Map;
  return [
    for (final track in data['data'] as List? ?? const [])
      if (track is Map) ?audiusSong(track),
  ].where((song) => !isFilteredOut(song)).take(20).toList();
}

/// A track of Audius as the app knows songs. Null when it is not free to play.
Map<String, dynamic>? audiusSong(Map track) {
  final seconds = track['duration'];
  if (track['id'] == null ||
      track['is_streamable'] == false ||
      track['is_stream_gated'] == true ||
      seconds is! int ||
      seconds < 30) {
    return null;
  }
  final artwork = track['artwork'];
  final small = artwork is Map ? '${artwork['150x150'] ?? ''}' : '';
  final large = artwork is Map
      ? '${artwork['1000x1000'] ?? artwork['480x480'] ?? ''}'
      : '';
  return {
    'id': 0,
    'ytid': '$_audiusPrefix${track['id']}',
    'title': '${track['title']}'.trim(),
    'artist': '${(track['user'] as Map?)?['name'] ?? 'Audius'}'.trim(),
    'artistId': null,
    'videoAuthor': 'Audius',
    'image': large.isEmpty ? small : large,
    'lowResImage': small,
    'highResImage': large.isEmpty ? small : large,
    'duration': seconds,
    'isLive': false,
    if (track['parental_warning_type'] == 'Explicit') 'isExplicit': true,
  };
}
