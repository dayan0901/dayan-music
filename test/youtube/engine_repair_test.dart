import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:musify/services/youtube/engine_repair.dart';
import 'package:musify/services/youtube/engine_settings.dart';
import 'package:musify/services/youtube/song_engine.dart';

const _id = 'YQHsXMglC9A';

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

  test('a song that fails is repaired and found at once', () async {
    final file = await sign(settings(2), owner);
    var checks = 0;
    var now = DateTime(2027);
    final repair = await repairFrom((_) {
      checks++;
      return http.Response(file, 200);
    }, now: () => now);

    // YouTube no longer accepts any version but the new one.
    songEngine = SongEngine(
      pause: Duration.zero,
      createClient: () => MockClient((request) async {
        if (request.url.path == '/sw.js_data') return http.Response('', 200);
        final client = jsonDecode(request.body)['context']['client'];
        return client['clientVersion'] == '2.0'
            ? http.Response(
                jsonEncode({
                  'playabilityStatus': {'status': 'OK'},
                  'streamingData': {'hlsManifestUrl': 'https://audio.test/a'},
                }),
                200,
              )
            : http.Response('{}', 400);
      }),
    );
    await repair.start();
    expect((await songEngine.lookUp(_id)).hlsUrl, 'https://audio.test/a');
    expect(checks, 1);

    // More trouble right away does not ask again and again.
    expect(await repair.repairAfterTrouble(), isFalse);
    expect(checks, 1);
    now = now.add(const Duration(minutes: 6));
    expect(await repair.repairAfterTrouble(), isFalse);
    expect(checks, 2);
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
  });
}
