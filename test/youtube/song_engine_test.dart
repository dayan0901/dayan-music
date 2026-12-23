import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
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

  test('accepts a refusal, and says it may pass', () async {
    var asked = 0;
    final engine = _engine((request) {
      if (request.url.path == '/sw.js_data') {
        return http.Response(_session('s'), 200);
      }
      asked++;
      return http.Response(_player(status: 'LOGIN_REQUIRED'), 200);
    });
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
    expect(asked, 1);
  });

  test('a removed song fails at once', () async {
    var asked = 0;
    final engine = _engine((request) {
      if (request.url.path == '/sw.js_data') return http.Response('?', 200);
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
