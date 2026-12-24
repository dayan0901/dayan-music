import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:musify/services/youtube/engine_settings.dart';
import 'package:musify/services/youtube/song_engine.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

const _id = 'YQHsXMglC9A';

String _player({
  String status = 'OK',
  int size = 1000,
  List<Map<String, Object?>>? formats,
}) => jsonEncode({
  'playabilityStatus': {'status': status, 'reason': 'because'},
  if (status == 'OK')
    'streamingData': {
      'adaptiveFormats': formats ?? [_format(140, size: size)],
    },
  'videoDetails': {'title': 'Hello', 'author': 'Adele', 'lengthSeconds': '367'},
});

Map<String, Object?> _format(
  int itag, {
  int size = 1000,
  Map<String, Object?> extra = const {},
}) => {
  'itag': itag,
  'url': 'https://audio.test/$itag',
  'mimeType': 'audio/mp4; codecs="mp4a.40.2"',
  'bitrate': 130000,
  'contentLength': '$size',
  ...extra,
};

String _session(String id) {
  final row = List<Object?>.filled(14, null)..[13] = id;
  return ")]}'\n${jsonEncode([
    [
      null,
      null,
      [
        [row],
      ],
    ],
  ])}";
}

SongEngine _engine(FutureOr<http.Response> Function(http.Request) answer) =>
    SongEngine(
      createClient: () => MockClient((request) async => answer(request)),
      requestTimeout: const Duration(milliseconds: 300),
      secondTryAfter: const Duration(milliseconds: 60),
      stallTimeout: const Duration(milliseconds: 150),
      pause: const Duration(milliseconds: 5),
    );

const _oldWay = {'clientVersion': '1', 'hl': 'en'};

/// A real server whose connections can go silent, as they do when a phone
/// sleeps or changes networks: nobody is told, answers just never come.
class _SleepyServer {
  _SleepyServer(this._server) {
    _server.listen((request) async {
      final connection = request.connectionInfo!.remotePort;
      _ports.add(connection);
      await request.drain<void>();
      if (_dead.contains(connection)) return;
      request.response.write(
        request.uri.path == '/sw.js_data' ? _session('s') : _player(),
      );
      await request.response.close();
    });
  }

  static Future<_SleepyServer> start() async =>
      _SleepyServer(await HttpServer.bind(InternetAddress.loopbackIPv4, 0));

  final HttpServer _server;
  final _ports = <int>{};
  final _dead = <int>{};

  void killConnections() => _dead.addAll(_ports);
  Future<void> stop() => _server.close(force: true);

  http.Client client() => _ToServer(_server.port);
}

class _ToServer extends http.BaseClient {
  _ToServer(this.port);
  final int port;
  final _inner = http.Client();

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) => _inner.send(
    http.Request(
        request.method,
        request.url.replace(scheme: 'http', host: '127.0.0.1', port: port),
      )
      ..headers.addAll(request.headers)
      ..bodyBytes = (request as http.Request).bodyBytes,
  );
}

void main() {
  test('finds a song without ever loading a web page', () async {
    final paths = <String>[];
    final engine = _engine((request) {
      paths.add(request.url.path);
      return http.Response(
        request.url.path == '/sw.js_data' ? _session('one') : _player(),
        200,
      );
    });
    final song = await engine.lookUp(_id);
    await engine.lookUp(_id);

    expect(song.streams.single.url.toString(), 'https://audio.test/140');
    expect(song.streams.single.size.totalBytes, 1000);
    expect(song.details['title'], 'Hello');
    expect(paths, [
      '/sw.js_data',
      '/youtubei/v1/player',
      '/youtubei/v1/player',
    ]);
  });

  test('asks again when YouTube declines once', () async {
    var asked = 0;
    final engine = _engine((request) {
      if (request.url.path == '/sw.js_data') {
        return http.Response(_session('s'), 200);
      }
      return http.Response(
        ++asked == 1 ? _player(status: 'LOGIN_REQUIRED') : _player(),
        200,
      );
    });
    expect((await engine.lookUp(_id)).streams, hasLength(1));
    expect(asked, 2);
  });

  test('a pass that is never accepted does not need a restart', () async {
    var passes = 0;
    final engine = _engine((request) {
      if (request.url.path == '/sw.js_data') {
        return http.Response(_session('pass${++passes}'), 200);
      }
      final isBad = request.headers['X-Goog-Visitor-Id'] == 'pass1';
      return http.Response(
        _player(status: isBad ? 'LOGIN_REQUIRED' : 'OK'),
        200,
      );
    });
    // Songs that are prepared at the same time share the new pass.
    await Future.wait([
      for (var i = 0; i < 4; i++) engine.lookUp('YQHsXMglC9$i'),
    ]);
    expect(passes, 2);
  });

  test('accepts a refusal that stands, and says it may pass', () async {
    var asked = 0;
    var passes = 0;
    final engine = _engine((request) {
      if (request.url.path == '/sw.js_data') {
        return http.Response(_session('${++passes}'), 200);
      }
      asked++;
      return http.Response(_player(status: 'LOGIN_REQUIRED'), 200);
    });
    for (var i = 1; i <= 2; i++) {
      await expectLater(
        engine.lookUp(_id),
        throwsA(
          isA<SongUnavailableException>().having(
            (e) => e.isTemporary,
            'temporary',
            true,
          ),
        ),
      );
    }
    // The songs, and once the check whether YouTube changed something.
    expect(asked, lessThanOrEqualTo(3 * 4));
    expect(passes, 2);
  });

  test('gets a pass elsewhere when the first place is gone', () async {
    final passes = <String?>[];
    final engine = _engine((request) {
      switch (request.url.path) {
        case '/sw.js_data':
          return http.Response('gone', 404);
        case '/youtubei/v1/visitor_id':
          return http.Response(
            jsonEncode({
              'responseContext': {'visitorData': 'other'},
            }),
            200,
          );
      }
      passes.add(request.headers['X-Goog-Visitor-Id']);
      return http.Response(_player(), 200);
    });
    await engine.lookUp(_id);
    expect(passes, ['other']);
  });

  test('leaves connections behind that died while the phone slept', () async {
    final server = await _SleepyServer.start();
    addTearDown(server.stop);
    final engine = SongEngine(
      createClient: server.client,
      requestTimeout: const Duration(seconds: 2),
      secondTryAfter: const Duration(milliseconds: 200),
    );
    await Future.wait([
      for (var i = 0; i < 6; i++) engine.lookUp('YQHsXMglC9$i'),
    ]);
    server.killConnections();

    final watch = Stopwatch()..start();
    await engine.lookUp(_id);
    expect(watch.elapsedMilliseconds, lessThan(1000));
    watch.reset();
    await engine.lookUp(_id);
    expect(watch.elapsedMilliseconds, lessThan(150));

    // Coming back to the app does not even wait for the second try.
    server.killConnections();
    engine.startFresh();
    watch.reset();
    await engine.lookUp(_id);
    expect(watch.elapsedMilliseconds, lessThan(150));
  });

  group('when YouTube changes', () {
    const spare = {
      ..._oldWay,
      'clientName': 'SPARE',
      'userAgent': 'Spare agent',
    };
    const other = {
      ..._oldWay,
      'clientName': 'OTHER',
      'userAgent': 'Other agent',
    };
    late DateTime now;
    late List<String> asked;
    late Map<String, String Function()> players;
    late Set<String> stopsEarly;
    late SongEngine engine;

    setUp(() {
      now = DateTime(2027);
      asked = [];
      stopsEarly = {};
      players = {'VISIONOS': _player, 'SPARE': _player, 'OTHER': _player};
      engine =
          SongEngine(
              createClient: () => MockClient((request) async {
                if (request.url.path == '/sw.js_data') {
                  return http.Response(_session('s'), 200);
                }
                if (request.url.host == 'audio.test') {
                  final isEnd = request.headers['Range'] != 'bytes=0-';
                  final way = request.headers['User-Agent'];
                  return http.Response(
                    '',
                    isEnd && stopsEarly.contains(way) ? 403 : 206,
                  );
                }
                final name =
                    jsonDecode(request.body)['context']['client']['clientName']
                        as String;
                asked.add(name);
                final answer = players[name]!();
                return http.Response(answer, answer == '{}' ? 400 : 200);
              }),
              pause: Duration.zero,
              now: () => now,
            )
            ..otherWays = () => Stream.fromIterable([
              for (final player in [spare, other])
                builtInEngineSettings.withPlayer(player),
            ]);
    });

    test('songs are found in another way, and stay with it', () async {
      EngineSettings? told;
      engine.onNewWay = (settings) => told = settings;
      players['VISIONOS'] = () => '{}';
      expect((await engine.lookUp(_id)).streams, hasLength(1));
      expect(engine.userAgent, 'Spare agent');
      expect(told!.player, spare);

      asked.clear();
      await engine.lookUp(_id);
      expect(asked, ['SPARE']);
    });

    test('a way that stops in the middle of songs is not used', () async {
      players['VISIONOS'] = () => _player(formats: []);
      stopsEarly.add('Spare agent');
      await engine.lookUp(_id);
      expect(engine.userAgent, 'Other agent');
    });

    test('addresses that do not play are noticed too', () async {
      expect(await engine.repairIfBroken(), isFalse);
      now = now.add(const Duration(minutes: 6));
      stopsEarly.add(engine.userAgent);
      expect(await engine.repairIfBroken(), isTrue);
      expect(engine.userAgent, 'Spare agent');
    });

    test('a song that is gone changes nothing', () async {
      final gone = isA<SongUnavailableException>();
      players['VISIONOS'] = () =>
          asked.length.isOdd ? _player(status: 'ERROR') : _player();
      await expectLater(engine.lookUp(_id), throwsA(gone));
      expect(engine.settings, builtInEngineSettings);
      expect(asked, isNot(contains('SPARE')));
    });

    test('nothing changes when no way works, and it does not insist', () async {
      for (final way in players.keys.toList()) {
        players[way] = () => '{}';
      }
      await expectLater(engine.lookUp(_id), throwsA(isA<Exception>()));
      expect(engine.settings, builtInEngineSettings);
      asked.clear();
      await expectLater(engine.lookUp(_id), throwsA(isA<Exception>()));
      expect(asked, everyElement('VISIONOS'));
      expect(asked.length, lessThanOrEqualTo(2));
    });

    test('a refusal of this phone is not answered with other ways', () async {
      for (final way in players.keys.toList()) {
        players[way] = () => _player(status: 'LOGIN_REQUIRED');
      }
      await expectLater(engine.lookUp(_id), throwsA(isA<Exception>()));
      expect(engine.settings, builtInEngineSettings);
      expect(asked.where((way) => way != 'VISIONOS').length, lessThan(5));
    });
  });

  test('a removed song fails at once', () async {
    var asked = 0;
    final engine = _engine((request) {
      if (request.url.path == '/sw.js_data') {
        return http.Response(_session('s'), 200);
      }
      if (request.url.host == 'audio.test') return http.Response('', 206);
      final song = jsonDecode(request.body)['videoId'];
      // Other songs still play.
      if (song != _id) return http.Response(_player(), 200);
      asked++;
      return http.Response(_player(status: 'ERROR'), 200);
    });
    await expectLater(
      engine.lookUp(_id),
      throwsA(
        isA<SongUnavailableException>().having(
          (e) => e.isTemporary,
          'temporary',
          false,
        ),
      ),
    );
    expect(asked, 1);
  });

  test('a request that got lost does not hold up the song', () async {
    var asked = 0;
    final engine = _engine((request) {
      if (request.url.path == '/sw.js_data') {
        return http.Response(_session('s'), 200);
      }
      if (++asked == 1) return Completer<http.Response>().future;
      return http.Response(_player(), 200);
    });
    final watch = Stopwatch()..start();
    await engine.lookUp(_id);
    expect(watch.elapsedMilliseconds, lessThan(250));
  });

  test('without internet it fails instead of hanging', () async {
    final engine = _engine((_) => throw const SocketException('offline'));
    await expectLater(engine.lookUp(_id), throwsA(isA<SocketException>()));
    await engine.warmUp();
  });

  test('picks the original language and skips altered audio', () async {
    final engine = _engine(
      (request) => http.Response(
        request.url.path == '/sw.js_data'
            ? _session('s')
            : _player(
                formats: [
                  _format(
                    1,
                    extra: {
                      'audioTrack': {'audioIsDefault': false},
                    },
                  ),
                  _format(
                    2,
                    extra: {
                      'audioTrack': {'audioIsDefault': true},
                    },
                  ),
                  _format(3, extra: {'isDrc': true}),
                  {..._format(4), 'mimeType': 'video/mp4'},
                  {..._format(5), 'url': null},
                ],
              ),
        200,
      ),
    );
    expect((await engine.lookUp(_id)).streams.map((s) => s.tag), [2]);
  });

  group('download', () {
    final bytes = List.generate(5000, (i) => i % 251);
    late File file;
    setUp(
      () => file = File(
        '${Directory.systemTemp.createTempSync('dayan').path}/song.part',
      ),
    );

    http.StreamedResponse part(http.BaseRequest request, int length) {
      final from = int.parse(
        RegExp(r'bytes=(\d+)-').firstMatch(request.headers['Range']!)![1]!,
      );
      final to = (from + length).clamp(0, bytes.length);
      return http.StreamedResponse(Stream.value(bytes.sublist(from, to)), 206);
    }

    Future<void> run(
      http.StreamedResponse Function(http.BaseRequest) answer, {
      String renewed = 'https://audio.test/new',
    }) async {
      final engine = SongEngine(
        createClient: () => MockClient.streaming((request, _) async {
          if (request.url.host != 'audio.test') {
            return http.StreamedResponse(
              Stream.value(
                utf8.encode(
                  request.url.path == '/sw.js_data'
                      ? _session('s')
                      : _player(size: bytes.length),
                ),
              ),
              200,
            );
          }
          return answer(request);
        }),
        pause: const Duration(milliseconds: 5),
      );
      final stream = (await engine.lookUp(_id)).streams.single;
      await engine.download(
        stream,
        file,
        renew: () async => AudioOnlyStreamInfo.fromJson({
          ...jsonDecode(jsonEncode(stream)) as Map<String, dynamic>,
          'url': renewed,
        }),
      );
    }

    test('continues after the connection drops', () async {
      final ranges = <String?>[];
      await run((request) {
        ranges.add(request.headers['Range']);
        return part(request, 2000);
      });
      expect(file.readAsBytesSync(), bytes);
      expect(ranges, ['bytes=0-4999', 'bytes=2000-4999', 'bytes=4000-4999']);
    });

    test('gets a new address when the old one expired', () async {
      await run(
        (request) => request.url.path == '/new'
            ? part(request, 9999)
            : http.StreamedResponse(const Stream.empty(), 403),
      );
      expect(file.readAsBytesSync(), bytes);
    });

    test('reports a download that never works', () async {
      await expectLater(
        run((_) => http.StreamedResponse(const Stream.empty(), 500)),
        throwsA(isA<http.ClientException>()),
      );
    });
  });

  test('reads related songs', () async {
    Map<String, Object?> runs(List<String> texts) => {
      'runs': [
        for (final text in texts) {'text': text},
      ],
    };
    final engine = _engine(
      (request) => http.Response(
        request.url.path == '/sw.js_data'
            ? _session('s')
            : jsonEncode({
                'contents': [
                  for (final id in [_id, '2Vv-BfVoq4g'])
                    {
                      'playlistPanelVideoRenderer': {
                        'videoId': id,
                        'title': runs(['Perfect']),
                        'longBylineText': runs(['Ed Sheeran', ' • ', 'Divide']),
                        'lengthText': runs(['4:24']),
                      },
                    },
                ],
              }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      ),
    );
    final song = (await engine.related(_id)).single;
    expect(song.id, '2Vv-BfVoq4g');
    expect(song.artist, 'Ed Sheeran');
    expect(song.duration, const Duration(minutes: 4, seconds: 24));
  });
}
