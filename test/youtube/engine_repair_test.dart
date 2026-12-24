import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:musify/services/youtube/community_ways.dart';
import 'package:musify/services/youtube/engine_repair.dart';
import 'package:musify/services/youtube/engine_settings.dart';
import 'package:musify/services/youtube/song_engine.dart';

const _id = 'YQHsXMglC9A';

/// In the form that yt-dlp uses.
const _communityList = '''
class Policy:
    required = False

INNERTUBE_CLIENTS = {
    'web': {
        'INNERTUBE_CONTEXT': {
            'client': {
                'clientName': 'WEB',
                'clientVersion': '2.2030',
            },
        },
        'INNERTUBE_CONTEXT_CLIENT_NAME': 1,
        **WEB_PO_TOKEN_POLICIES,
    },
    'web_music': {
        'INNERTUBE_CONTEXT': {
            'client': {
                'clientName': 'WEB_REMIX',
                'clientVersion': '1.2030',
            },
        },
    },
    'token': {
        'INNERTUBE_CONTEXT': {
            'client': {
                'clientName': 'TOKEN',
                'clientVersion': '1',
                'userAgent': 'Token/1',
            },
        },
        'REQUIRE_JS_PLAYER': False,
        'GVS_PO_TOKEN_POLICY': {
            StreamingProtocol.HTTPS: GvsPoTokenPolicy(
                required=True,
            ),
        },
    },
    # A remark
    'login': {
        'INNERTUBE_CONTEXT': {
            'client': {
                'clientName': 'LOGIN',
                'clientVersion': '1',
                'userAgent': 'Login/1',
            },
        },
        'REQUIRE_JS_PLAYER': False,
        'REQUIRE_AUTH': True,
    },
    'odd': {
        'INNERTUBE_CONTEXT': {
            'client': {
                'clientName': 'ODD',
                'clientVersion': '1',
                'userAgent': 'Odd\\r\\nCookie: x',
            },
        },
        'REQUIRE_JS_PLAYER': False,
    },
    'tomorrow': {
        'INNERTUBE_CONTEXT': {
            'client': {
                'clientName': 'TOMORROW',
                'clientVersion': '9.1',
                'androidSdkVersion': 40,
                # See: https://example.com
                'userAgent': 'Tomorrow/9.1 (x; y)',
            },
        },
        'INNERTUBE_CONTEXT_CLIENT_NAME': 101,
        'REQUIRE_JS_PLAYER': False,
    },
}


def build_innertube_clients():
    pass
''';

void main() {
  late SimpleKeyPair owner;
  late SimpleKeyPair stranger;

  Map<String, Object?> settings(int revision, {String version = '2.0'}) => {
    'revision': revision,
    'player': {
      ...builtInEngineSettings.player,
      'clientVersion': version,
      'userAgent': 'New agent',
    },
    'music': builtInEngineSettings.music,
    'webVersion': '3.0',
  };

  Future<String> sign(Object content, SimpleKeyPair key) async {
    final payload = jsonEncode(content);
    final signature = await Ed25519().sign(utf8.encode(payload), keyPair: key);
    return jsonEncode({
      'settings': payload,
      'signature': base64Encode(signature.bytes),
    });
  }

  Future<EngineRepair> repairFrom(
    http.Response Function(http.Request) answer, {
    DateTime Function()? now,
  }) async => EngineRepair(
    client: MockClient((request) async => answer(request)),
    addresses: const ['https://first.test/r', 'https://second.test/r'],
    publicKey: base64Encode((await owner.extractPublicKey()).bytes),
    now: now,
  );

  setUpAll(() async {
    Hive.init(Directory.systemTemp.createTempSync('dayan_repair').path);
    await Hive.openBox('settings');
    owner = await Ed25519().newKeyPair();
    stranger = await Ed25519().newKeyPair();
  });
  setUp(() async {
    await Hive.box('settings').clear();
    songEngine = SongEngine();
  });

  test('a signed repair is used, and again after a restart', () async {
    final file = await sign(settings(2), owner);
    final repair = await repairFrom((_) => http.Response(file, 200));
    expect(await repair.check(), RepairResult.repaired);
    expect(songEngine.userAgent, 'New agent');
    expect(songEngine.playbackHeaders['User-Agent'], 'New agent');
    expect(await repair.check(), RepairResult.upToDate);

    songEngine = SongEngine();
    await (await repairFrom((_) => http.Response('', 500))).start();
    expect(songEngine.settings.revision, 2);
  });

  test('a file from anybody else is ignored', () async {
    final forged = await sign(settings(9), stranger);
    final changed = (await sign(
      settings(9),
      owner,
    )).replaceFirst('New agent', 'Bad agent');
    for (final file in [forged, changed, 'nonsense', '{}', '[]']) {
      final repair = await repairFrom((_) => http.Response(file, 200));
      expect(await repair.check(), RepairResult.unreachable, reason: file);
    }
    expect(songEngine.settings, builtInEngineSettings);
  });

  test('an old repair never replaces a newer one', () async {
    final newer = await sign(settings(5), owner);
    await (await repairFrom((_) => http.Response(newer, 200))).check();
    final older = await sign(settings(4, version: 'old'), owner);
    final repair = await repairFrom((_) => http.Response(older, 200));
    expect(await repair.check(), RepairResult.upToDate);
    expect(songEngine.settings.revision, 5);
  });

  test('signed mistakes are not used', () async {
    final mistakes = [
      {...settings(3), 'player': <String, Object>{}},
      {...settings(3), 'webVersion': 'a\nb'},
      {
        ...settings(3),
        'player': {...builtInEngineSettings.player, 'userAgent': 'a\r\nX: y'},
      },
      {...settings(3), 'revision': '3'},
    ];
    for (final mistake in mistakes) {
      final file = await sign(mistake, owner);
      final repair = await repairFrom((_) => http.Response(file, 200));
      expect(await repair.check(), RepairResult.unreachable);
    }
    expect(songEngine.settings, builtInEngineSettings);
  });

  test('the second address helps when the first is blocked', () async {
    final file = await sign(settings(2), owner);
    final repair = await repairFrom(
      (request) => request.url.host == 'first.test'
          ? throw const SocketException('blocked')
          : http.Response(file, 200),
    );
    expect(await repair.check(), RepairResult.repaired);
  });

  group('when YouTube stops accepting the app', () {
    late DateTime now;

    /// The versions that YouTube still accepts.
    late Set<String> accepted;
    late List<String> visited;

    /// What the two sources of help answer.
    late String signedFile;
    late String communityList;

    SongEngine engine() => SongEngine(
      pause: Duration.zero,
      now: () => now,
      createClient: () => MockClient((request) async {
        if (request.url.path == '/sw.js_data') return http.Response('', 200);
        if (request.url.host == 'audio.test') return http.Response('', 206);
        final client = jsonDecode(request.body)['context']['client'];
        return accepted.contains('${client['clientName']}')
            ? http.Response(
                jsonEncode({
                  'playabilityStatus': {'status': 'OK'},
                  'streamingData': {
                    'adaptiveFormats': [
                      {
                        'itag': 140,
                        'url': 'https://audio.test/a',
                        'mimeType': 'audio/mp4; codecs="mp4a.40.2"',
                        'bitrate': 130000,
                        'contentLength': '4000',
                      },
                    ],
                  },
                }),
                200,
              )
            : http.Response('{}', 400);
      }),
    );

    Future<EngineRepair> openApp() async {
      songEngine = engine();
      final repair = await repairFrom((request) {
        visited.add(request.url.host);
        final file = request.url.host.endsWith('.test')
            ? signedFile
            : communityList;
        return http.Response(file, file.isEmpty ? 404 : 200);
      }, now: () => now);
      await repair.start();
      return repair;
    }

    String inUse() => '${songEngine.settings.player['clientName']}';

    setUp(() {
      now = DateTime(2027);
      accepted = {};
      visited = [];
      signedFile = communityList = '';
    });

    test('a spare way is used at once, also after a restart', () async {
      accepted = {'IOS_PRODUCER'};
      await openApp();
      expect((await songEngine.lookUp(_id)).streams, hasLength(1));
      expect(inUse(), 'IOS_PRODUCER');
      expect(visited, isEmpty);

      await openApp();
      expect(inUse(), 'IOS_PRODUCER');

      // The usual way gets another chance later.
      now = now.add(const Duration(days: 8));
      await openApp();
      expect(inUse(), 'VISIONOS');
    });

    test('the usual way returns when the spare one stops', () async {
      accepted = {'IOS_PRODUCER'};
      await openApp();
      await songEngine.lookUp(_id);
      accepted = {'VISIONOS'};
      now = now.add(const Duration(minutes: 6));
      await songEngine.lookUp(_id);
      expect(inUse(), 'VISIONOS');
      await openApp();
      expect(inUse(), 'VISIONOS');
    });

    test(
      'a repair by the owner is used, and replaces what was found',
      () async {
        accepted = {'IOS_PRODUCER'};
        await openApp();
        await songEngine.lookUp(_id);

        accepted = {'OWNER'};
        final repair = settings(2);
        (repair['player']! as Map)['clientName'] = 'OWNER';
        signedFile = await sign(repair, owner);
        final app = await openApp();
        expect(inUse(), 'IOS_PRODUCER');
        await app.checkRegularly();
        expect(inUse(), 'OWNER');
        await songEngine.lookUp(_id);
        await openApp();
        expect(inUse(), 'OWNER');
      },
    );

    test('without the owner the community list helps', () async {
      accepted = {'TOMORROW'};
      communityList = _communityList;
      await openApp();
      expect((await songEngine.lookUp(_id)).streams, hasLength(1));
      expect(songEngine.userAgent, 'Tomorrow/9.1 (x; y)');
      expect(songEngine.settings.webVersion, '2.2030');
      expect(songEngine.settings.music['clientVersion'], '1.2030');
      await openApp();
      expect(inUse(), 'TOMORROW');
    });

    test(
      'when nothing works nothing changes, and it does not insist',
      () async {
        communityList = _communityList;
        await openApp();
        await expectLater(songEngine.lookUp(_id), throwsA(isA<Exception>()));
        expect(inUse(), 'VISIONOS');
        visited.clear();
        await expectLater(songEngine.lookUp(_id), throwsA(isA<Exception>()));
        expect(visited, isEmpty);
      },
    );

    test('the button in the settings checks right away', () async {
      final app = await openApp();
      await expectLater(songEngine.lookUp(_id), throwsA(isA<Exception>()));
      accepted = {'IOS_PRODUCER'};
      expect(await app.repairNow(), RepairResult.repaired);
      expect(inUse(), 'IOS_PRODUCER');
    });
  });

  test('reads only what it knows from the community list', () {
    final ways = readCommunityWays(_communityList, builtInEngineSettings);
    // The one that needs a token comes last. Logins and website parts, and
    // values that could do harm, are left out.
    expect(ways.map((way) => way.player['clientName']), ['TOMORROW', 'TOKEN']);
    expect(ways.first.player, {
      'hl': 'en',
      'timeZone': 'UTC',
      'utcOffsetMinutes': 0,
      'clientName': 'TOMORROW',
      'clientVersion': '9.1',
      'androidSdkVersion': 40,
      'userAgent': 'Tomorrow/9.1 (x; y)',
    });
    expect(ways.first.revision, builtInEngineSettings.revision);
    for (final other in ['', 'INNERTUBE_CLIENTS = load()', '<html></html>']) {
      expect(readCommunityWays(other, builtInEngineSettings), isEmpty);
    }
  });

  test('the file in the project fits the key in the app', () async {
    final read = await EngineRepair().read(
      File('repair/repair.json').readAsStringSync(),
    );
    expect(read, isNotNull);
    expect(read!.player, builtInEngineSettings.player);
    expect(read.music, builtInEngineSettings.music);
    expect(read.webVersion, builtInEngineSettings.webVersion);
    expect(read.revision, builtInEngineSettings.revision);
    expect(read.spares, builtInEngineSettings.spares);
  });
}
