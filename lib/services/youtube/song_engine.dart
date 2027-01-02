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
import 'dart:math';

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

/// YouTube answered with an error.
class _ErrorStatusException extends http.ClientException {
  _ErrorStatusException(this.status, [Uri? uri]) : super('HTTP $status', uri);

  final int status;

  /// Asked too often. This passes without a repair.
  bool get isPassing => status == 429;
}

/// Whether [error] says nothing about how YouTube works today.
bool _isPassing(Object error) =>
    error is SocketException ||
    error is TimeoutException ||
    error is TlsException ||
    (error is _ErrorStatusException
        ? error.isPassing
        : error is http.ClientException);

/// What trying out a way to YouTube showed.
enum _Trial { works, broken, refused, unknown }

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
    DateTime Function()? now,
  }) : _createClient = createClient ?? _defaultClient,
       _now = now ?? DateTime.now;

  /// How to talk to YouTube; replaced by [repairIfBroken].
  EngineSettings settings = builtInEngineSettings;

  /// Other settings to try when the current ones stop working, best first.
  Stream<EngineSettings> Function()? otherWays;

  /// Told which of [otherWays] works, after it was put to use.
  void Function(EngineSettings settings)? onNewWay;

  String get userAgent => settings.userAgent;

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

  /// Known to everyone and online for ten years: when even these can not be
  /// found, it is not about the song.
  static const _knownSongs = ['kJQP7kiw5Fk', 'YQHsXMglC9A'];

  /// How long to wait before looking for another way again.
  static const _checkPause = Duration(minutes: 5);
  static const _fruitlessPause = Duration(minutes: 30);

  final Duration requestTimeout;

  /// A request that takes longer than this gets a second one beside it. On
  /// mobile networks a lost packet is often why nothing arrives.
  final Duration secondTryAfter;
  final Duration stallTimeout;
  final Duration pause;

  final http.Client Function() _createClient;
  final DateTime Function() _now;

  // Kept open, so later songs skip setting up a connection.
  http.Client get _client => _openClient ??= _createClient();
  http.Client? _openClient;

  /// The pass YouTube gives to visitors. Without one it declines.
  String? _session;
  DateTime _sessionAt = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _sessionReplacedAt = DateTime.fromMillisecondsSinceEpoch(0);
  Future<String?>? _sessionRequest;

  /// Whether the last song was found.
  bool _isWorking = false;
  DateTime _nextCheckAt = DateTime.fromMillisecondsSinceEpoch(0);
  Future<bool>? _check;

  final _lookups = <String, Future<SongLookup>>{};

  static http.Client _defaultClient() => IOClient(
    HttpClient()
      ..connectionTimeout = const Duration(seconds: 8)
      ..idleTimeout = const Duration(minutes: 2),
  );

  /// Leaves the connections behind, as closing and opening the app would.
  ///
  /// They die unnoticed when the phone sleeps or changes networks: requests
  /// are sent, and answers never come. Downloads that still run go on, and
  /// idle connections close by themselves.
  void startFresh() => _openClient = null;

  /// Clears both the connection pool and the cached visitor session, matching
  /// a fresh app launch after sitting idle for a long time.
  void clearSession() {
    _openClient = null;
    _session = null;
    _sessionAt = DateTime.fromMillisecondsSinceEpoch(0);
    _sessionReplacedAt = DateTime.fromMillisecondsSinceEpoch(0);
  }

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
        _session != null && _now().difference(_sessionAt) < _sessionLifetime;
    if (isUsable) return Future.value(_session);
    return _sessionRequest ??= _loadSession().whenComplete(
      () => _sessionRequest = null,
    );
  }

  Future<String?> _loadSession() async {
    for (final load in [_sessionFromWebsite, _sessionFromApi]) {
      try {
        _session = await load();
        _sessionAt = _now();
        return _session;
      } catch (error) {
        if (error is SocketException || error is TimeoutException) rethrow;
        // Gone or changed: the next place may still have one.
      }
    }
    return _session = null;
  }

  Future<String> _sessionFromWebsite() async {
    final body = await _twice((client) async {
      final response = await client
          .get(
            Uri.parse('https://www.youtube.com/sw.js_data'),
            headers: {'User-Agent': userAgent},
          )
          .timeout(requestTimeout);
      _expectSuccess(response);
      return response.body;
    });
    final data = jsonDecode(body.substring(body.indexOf('[')));
    return data[0][2][0][0][13] as String;
  }

  Future<String> _sessionFromApi() async {
    final data = await _post('visitor_id', settings.player, const {}, null);
    return data['responseContext']['visitorData'] as String;
  }

  /// Some passes are never accepted, and none forever. Kept for hours, a bad
  /// one would stop every song until the app is closed. At most one a minute
  /// is replaced, so a refusal that is meant stays one.
  void _replaceSession(String? refused) {
    if (_session != refused ||
        _now().difference(_sessionReplacedAt) < const Duration(minutes: 1)) {
      return;
    }
    _sessionReplacedAt = _now();
    _session = null;
  }

  void _expectSuccess(http.Response response) {
    if (response.statusCode == 200) return;
    throw _ErrorStatusException(response.statusCode, response.request?.url);
  }

  /// Runs [request], and once more beside it when it is slow or fails. The
  /// second one gets a new connection, as the old one may be dead.
  Future<T> _twice<T>(Future<T> Function(http.Client client) request) {
    final client = _client;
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
      if (started == 2 && identical(client, _openClient)) startFresh();
      request(started == 1 ? client : _client).then(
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
  ) => _twice((connection) async {
    final response = await connection
        .post(
          Uri.parse('$_api/$action?prettyPrint=false'),
          headers: {
            'User-Agent': client['userAgent'] as String? ?? userAgent,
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
    _expectSuccess(response);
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
    try {
      final song = await _ask(songId, settings);
      _isWorking = true;
      return song;
    } catch (error) {
      if (_isPassing(error)) rethrow;
      // Another song was just found, so this is about one song. If the next
      // one fails too, it may not be.
      if (_isWorking && error is SongUnavailableException) {
        _isWorking = false;
        rethrow;
      }
      if (!await repairIfBroken()) rethrow;
      return _ask(songId, settings);
    }
  }

  /// Asks YouTube for a song.
  ///
  /// It now and then declines a request that it accepts a second later, so a
  /// refusal is not taken for an answer at once. The third one is: YouTube
  /// decides, and the user can try again later.
  Future<SongLookup> _ask(
    String songId,
    EngineSettings settings, {
    int tries = 3,
  }) async {
    for (var i = 1; ; i++) {
      final session = await _getSession();
      try {
        return _readPlayer(
          songId,
          await _post('player', settings.player, {'videoId': songId}, session),
        );
      } on _SessionRefusedException {
        if (i == tries) rethrow;
        _replaceSession(session);
        await Future<void>.delayed(pause * i);
      }
    }
  }

  /// Checks whether songs can still be found and played to their end, and
  /// changes to one of [otherWays] when not. Returns whether it changed.
  ///
  /// Without [isWanted] this happens only now and then.
  Future<bool> repairIfBroken({bool isWanted = false}) {
    if (!isWanted && _check == null && _now().isBefore(_nextCheckAt)) {
      return Future.value(false);
    }
    return _check ??= _repairIfBroken().whenComplete(() => _check = null);
  }

  Future<bool> _repairIfBroken() async {
    _nextCheckAt = _now().add(_checkPause);
    final trial = await _tryOut(settings, _knownSongs);
    // Without internet nothing was learned.
    if (trial == _Trial.unknown) _nextCheckAt = _now();
    if (trial == _Trial.unknown || trial == _Trial.works) return false;

    _nextCheckAt = _now().add(_fruitlessPause);
    var refusals = 0;
    await for (final other in otherWays?.call() ?? const Stream.empty()) {
      switch (await _tryOut(other, _knownSongs.take(1))) {
        case _Trial.works:
          settings = other;
          _nextCheckAt = _now().add(_checkPause);
          onNewWay?.call(other);
          return true;
        case _Trial.refused:
          // Refused whichever way: YouTube limits this connection. That is
          // its decision, and no reason to try everything there is.
          if (++refusals == 2) return false;
        case _Trial.broken || _Trial.unknown:
      }
    }
    return false;
  }

  /// Whether whole songs come this way. Some ways give addresses that stop
  /// after the first minute, so the end of the song is asked for.
  Future<_Trial> _tryOut(
    EngineSettings settings,
    Iterable<String> songIds,
  ) async {
    var result = _Trial.broken;
    for (final songId in songIds) {
      try {
        final streams = (await _ask(songId, settings, tries: 2)).streams;
        if (streams.isEmpty) continue;
        final size = streams.first.size.totalBytes;
        final request = http.Request('GET', streams.first.url)
          ..headers['User-Agent'] = settings.userAgent
          ..headers['Range'] = 'bytes=${max(0, size - 1000)}-${size - 1}';
        final response = await _client.send(request).timeout(requestTimeout);
        unawaited(response.stream.listen(null).cancel());
        if (response.statusCode == 206) return _Trial.works;
        if (response.statusCode >= 500) return _Trial.unknown;
      } on _SessionRefusedException {
        result = _Trial.refused;
      } catch (error) {
        if (_isPassing(error)) return _Trial.unknown;
      }
    }
    return result;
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
    final data = await _post('next', settings.music, {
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
    final data = await _post('search', settings.music, {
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
