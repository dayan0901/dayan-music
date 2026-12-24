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
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:http_parser/http_parser.dart';
import 'package:musify/services/youtube/engine_settings.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

/// Dayan's own way to YouTube's songs.
///
/// Every answer comes from one small request to the interface YouTube's apps
/// use. Web pages are never read: they are over a megabyte each, change
/// without notice, and are often refused.
SongEngine songEngine = SongEngine();

/// YouTube answered, but this song can not be played.
class SongUnavailableException implements Exception {
  const SongUnavailableException(this.songId, this.reason);

  final String songId;
  final String reason;

  /// Whether trying again later can work.
  bool get isTemporary => false;

  @override
  String toString() => 'Song $songId is unavailable: $reason';
}

/// YouTube asks who is there. That is its decision: it is respected, and the
/// user can try again later.
class _SessionRefusedException extends SongUnavailableException {
  const _SessionRefusedException(super.songId, super.reason);

  @override
  bool get isTemporary => true;
}

/// What YouTube knows about one song.
typedef SongLookup = ({
  List<AudioOnlyStreamInfo> streams,
  Map<String, dynamic> details,
  String? hlsUrl,
});

class SongEngine {
  SongEngine({
    http.Client Function()? createClient,
    this.requestTimeout = const Duration(seconds: 8),
    this.secondTryAfter = const Duration(milliseconds: 2500),
    this.stallTimeout = const Duration(seconds: 12),
    this.pause = const Duration(milliseconds: 400),
  }) : _createClient = createClient ?? _defaultClient;

  /// How to talk to YouTube; replaced by an online repair.
  EngineSettings get settings => _settings;
  EngineSettings _settings = builtInEngineSettings;
  set settings(EngineSettings value) {
    _settings = value;
    _session = null;
  }

  /// Asked for help when YouTube's answers make no sense. Returns whether
  /// [settings] changed, so that trying again is worth it.
  Future<bool> Function()? onTrouble;

  String get userAgent => _settings.userAgent;

  /// Sent with every request for audio.
  ///
  /// The range matters: without one YouTube sends the song at about playing
  /// speed, with one it sends it as fast as the connection allows.
  Map<String, String> get playbackHeaders => {
    'User-Agent': userAgent,
    'Range': 'bytes=0-',
  };

  static const _api = 'https://www.youtube.com/youtubei/v1';

  /// Limits a music search to songs.
  static const _songsOnly = 'EgWKAQIIAWoKEAkQBRAKEAMQBA==';
  static const _sessionLifetime = Duration(hours: 6);

  final Duration requestTimeout;

  /// A request that takes longer than this gets a second one beside it. On
  /// mobile networks a lost packet is often why nothing arrives.
  final Duration secondTryAfter;
  final Duration stallTimeout;
  final Duration pause;

  final http.Client Function() _createClient;
  // Kept open, so later songs skip setting up a connection.
  late final http.Client _client = _createClient();

  String? _session;
  DateTime _sessionAt = DateTime.fromMillisecondsSinceEpoch(0);
  Future<String?>? _sessionRequest;

  final _lookups = <String, Future<SongLookup>>{};

  static http.Client _defaultClient() => IOClient(
    HttpClient()
      ..connectionTimeout = const Duration(seconds: 8)
      ..idleTimeout = const Duration(minutes: 2),
  );

  /// Connects before the first song is chosen.
  Future<void> warmUp() async {
    try {
      await _getSession();
    } catch (_) {
      // The first song tries again.
    }
  }

  Future<String?> _getSession() {
    final isUsable =
        _session != null &&
        DateTime.now().difference(_sessionAt) < _sessionLifetime;
    if (isUsable) return Future.value(_session);
    return _sessionRequest ??= _loadSession().whenComplete(
      () => _sessionRequest = null,
    );
  }

  Future<String?> _loadSession() async {
    final body = await _twice(() async {
      final response = await _client
          .get(
            Uri.parse('https://www.youtube.com/sw.js_data'),
            headers: {'User-Agent': userAgent},
          )
          .timeout(requestTimeout);
      _check(response);
      return response.body;
    });
    try {
      final start = body.indexOf('[');
      final data = jsonDecode(body.substring(start));
      _session = data[0][2][0][0][13] as String;
      _sessionAt = DateTime.now();
    } catch (_) {
      // Many songs also work without a session.
      _session = null;
    }
    return _session;
  }

  void _check(http.Response response) {
    if (response.statusCode == 200) return;
    throw http.ClientException(
      'HTTP ${response.statusCode}',
      response.request?.url,
    );
  }

  /// Runs [request], and once more beside it when it is slow or fails.
  Future<T> _twice<T>(Future<T> Function() request) {
    final result = Completer<T>();
    var running = 0;
    var started = 0;
    Timer? timer;

    late void Function() start;
    start = () {
      if (started >= 2 || result.isCompleted) return;
      started++;
      running++;
      timer?.cancel();
      timer = Timer(secondTryAfter, start);
      request().then(
        (value) {
          if (!result.isCompleted) result.complete(value);
          timer?.cancel();
        },
        onError: (Object error, StackTrace stackTrace) {
          running--;
          if (result.isCompleted) return;
          if (started < 2) {
            start();
          } else if (running == 0) {
            timer?.cancel();
            result.completeError(error, stackTrace);
          }
        },
      );
    };
    start();
    return result.future;
  }

  Future<Map<String, dynamic>> _post(
    String action,
    Map<String, Object> client,
    Map<String, dynamic> body,
    String? session,
  ) => _twice(() async {
    final response = await _client
        .post(
          Uri.parse('$_api/$action?prettyPrint=false'),
          headers: {
            'User-Agent': userAgent,
            'Content-Type': 'application/json',
            'Origin': 'https://www.youtube.com',
            'X-Goog-Visitor-Id': ?session,
          },
          body: jsonEncode({
            'context': {'client': client},
            ...body,
          }),
        )
        .timeout(requestTimeout);
    _check(response);
    return jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
  });

  /// Finds the audio of a song. Requests for the same song are shared.
  Future<SongLookup> lookUp(String songId) =>
      _lookups[songId] ??= _lookUp(songId).whenComplete(
        // A block: returning the removed future would wait for itself.
        () {
          _lookups.remove(songId);
        },
      );

  Future<SongLookup> _lookUp(String songId) async {
    Future<SongLookup> ask() async => _readPlayer(
      songId,
      await _post('player', _settings.player, {
        'videoId': songId,
      }, await _getSession()),
    );

    try {
      return await ask();
    } catch (error) {
      // Without internet a repair can not be fetched either.
      final canBeRepaired =
          error is! SocketException && error is! TimeoutException;
      if (!canBeRepaired || !(await onTrouble?.call() ?? false)) rethrow;
      return ask();
    }
  }

  SongLookup _readPlayer(String songId, Map<String, dynamic> data) {
    final status = data['playabilityStatus'] as Map?;
    final state = status?['status'];
    final reason = status?['reason']?.toString() ?? '$state';
    if (state == 'LOGIN_REQUIRED') {
      throw _SessionRefusedException(songId, reason);
    }
    if (state != 'OK') throw SongUnavailableException(songId, reason);

    final streaming = data['streamingData'] as Map? ?? const {};
    final formats = (streaming['adaptiveFormats'] as List? ?? const [])
        .whereType<Map>()
        .where(_isPlainAudio)
        .toList();
    // Dubbed videos carry several languages. The default is the original.
    final original = formats.where((format) {
      final track = format['audioTrack'];
      return track is! Map || track['audioIsDefault'] == true;
    }).toList();

    final streams = [
      for (final format in original.isEmpty ? formats : original)
        _readStream(songId, format),
    ];
    final hlsUrl = streaming['hlsManifestUrl'] as String?;
    if (streams.isEmpty && hlsUrl == null) {
      throw SongUnavailableException(songId, 'no audio');
    }
    return (
      streams: streams,
      details: (data['videoDetails'] as Map? ?? const {})
          .cast<String, dynamic>(),
      hlsUrl: hlsUrl,
    );
  }

  static bool _isPlainAudio(Map format) =>
      format['mimeType'].toString().startsWith('audio/') &&
      format['url'] is String &&
      format['contentLength'] != null &&
      format['isDrc'] != true &&
      format['drmFamilies'] == null;

  static AudioOnlyStreamInfo _readStream(String songId, Map format) {
    final type = MediaType.parse(format['mimeType'] as String);
    return AudioOnlyStreamInfo(
      VideoId(songId),
      format['itag'] as int,
      Uri.parse(format['url'] as String),
      StreamContainer.parse(type.subtype),
      FileSize(int.parse(format['contentLength'].toString())),
      Bitrate((format['bitrate'] as num).toInt()),
      type.parameters['codecs'] ?? '',
      format['quality']?.toString() ?? '',
      const [],
      type,
      null,
    );
  }

  /// Songs that go well with [songId], best first: YouTube Music's radio.
  Future<List<RelatedSong>> related(String songId) async {
    final data = await _post('next', _settings.music, {
      'videoId': songId,
      'playlistId': 'RDAMVM$songId',
      'isAudioOnly': true,
    }, await _getSession());

    final songs = <RelatedSong>[];
    void visit(Object? node) {
      if (node is List) {
        node.forEach(visit);
      } else if (node is Map) {
        final panel = node['playlistPanelVideoRenderer'];
        if (panel is Map) {
          final song = RelatedSong._read(panel);
          if (song != null && song.id != songId) songs.add(song);
        } else {
          node.values.forEach(visit);
        }
      }
    }

    visit(data['contents']);
    return songs;
  }

  /// Songs that the music catalogue marks as explicit, for a search.
  Future<List<({String id, String title, String artist})>> explicitSongs(
    String query,
  ) async {
    final data = await _post('search', _settings.music, {
      'query': query,
      'params': _songsOnly,
    }, await _getSession());

    String text(Object? node, int column) {
      if (node is! Map) return '';
      final columns = node['flexColumns'];
      if (columns is! List || columns.length <= column) return '';
      final runs =
          columns[column]['musicResponsiveListItemFlexColumnRenderer']?['text']?['runs'];
      return runs is List && runs.isNotEmpty
          ? runs.first['text']?.toString() ?? ''
          : '';
    }

    final songs = <({String id, String title, String artist})>[];
    void visit(Object? node) {
      if (node is List) {
        node.forEach(visit);
      } else if (node is Map) {
        final item = node['musicResponsiveListItemRenderer'];
        if (item is! Map) {
          node.values.forEach(visit);
        } else if (_isExplicit(item['badges'])) {
          songs.add((
            id: item['playlistItemData']?['videoId']?.toString() ?? '',
            title: text(item, 0),
            artist: text(item, 1),
          ));
        }
      }
    }

    visit(data['contents']);
    return songs;
  }

  static bool _isExplicit(Object? badges) =>
      badges is List &&
      badges.any(
        (badge) =>
            badge['musicInlineBadgeRenderer']?['icon']?['iconType'] ==
            'MUSIC_EXPLICIT_BADGE',
      );

  /// Saves [stream] to [file], continuing where it stopped when the
  /// connection drops. [renew] looks the song up again.
  Future<void> download(
    AudioOnlyStreamInfo stream,
    File file, {
    required Future<AudioOnlyStreamInfo?> Function() renew,
  }) async {
    final total = stream.size.totalBytes;
    final sink = file.openWrite();
    var url = stream.url;
    var received = 0;
    var failures = 0;
    try {
      while (received < total) {
        final before = received;
        try {
          final request = http.Request('GET', url)
            ..headers['User-Agent'] = userAgent
            ..headers['Range'] = 'bytes=$received-${total - 1}';
          final response = await _client.send(request).timeout(requestTimeout);
          final isPart =
              response.statusCode == 206 ||
              (response.statusCode == 200 && received == 0);
          if (!isPart) {
            unawaited(response.stream.listen(null).cancel());
            if (response.statusCode == 403 || response.statusCode == 410) {
              final fresh = await renew();
              // Only the same file can be continued.
              if (fresh != null &&
                  fresh.tag == stream.tag &&
                  fresh.size.totalBytes == total) {
                url = fresh.url;
              }
            }
            throw http.ClientException('HTTP ${response.statusCode}', url);
          }
          await for (final chunk in response.stream.timeout(stallTimeout)) {
            sink.add(chunk);
            received += chunk.length;
          }
          // Keeps memory low, and reports a full disk.
          await sink.flush();
          if (received < total) {
            throw http.ClientException('Connection closed early', url);
          }
        } on FileSystemException {
          rethrow;
        } on Exception {
          failures = received > before ? 1 : failures + 1;
          if (failures >= 5) rethrow;
          await Future<void>.delayed(pause * failures);
        }
      }
      await sink.flush();
    } finally {
      await sink.close();
    }
  }
}

/// A song from [SongEngine.related].
class RelatedSong {
  const RelatedSong({
    required this.id,
    required this.title,
    required this.artist,
    this.artistId,
    this.duration,
    this.isExplicit = false,
  });

  static RelatedSong? _read(Map panel) {
    String text(Object? node) => node is Map && node['runs'] is List
        ? (node['runs'] as List).map((run) => run['text']).join()
        : '';

    final id = panel['videoId'];
    final title = text(panel['title']);
    if (id is! String || title.isEmpty) return null;

    // "Artist & Artist • Album • Year"
    final byline = text(panel['longBylineText']);
    final runs = (panel['longBylineText'] as Map?)?['runs'] as List?;
    return RelatedSong(
      id: id,
      title: title,
      artist: byline.split(' • ').first.trim(),
      artistId:
          (runs?.firstOrNull
                  as Map?)?['navigationEndpoint']?['browseEndpoint']?['browseId']
              as String?,
      duration: _parseLength(text(panel['lengthText'])),
      isExplicit: SongEngine._isExplicit(panel['badges']),
    );
  }

  static Duration? _parseLength(String text) {
    if (text.isEmpty) return null;
    var seconds = 0;
    for (final part in text.split(':')) {
      final value = int.tryParse(part);
      if (value == null) return null;
      seconds = seconds * 60 + value;
    }
    return Duration(seconds: seconds);
  }

  final String id;
  final String title;
  final String artist;
  final String? artistId;
  final Duration? duration;
  final bool isExplicit;
}
