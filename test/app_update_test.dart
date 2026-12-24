import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:musify/services/app_update.dart';

void main() {
  late Directory folder;
  final app = List.generate(5000, (i) => i % 251);
  Map<String, dynamic> description([Map<String, dynamic> changes = const {}]) =>
      {
        'version': '6.6',
        'build': 9000,
        'file': 'https://dayan0901.github.io/dayan-music/app/Dayan-6.6.apk',
        'size': app.length,
        'sha256': sha256.convert(app).toString(),
        'notes': ['One', '', 'Two'],
        ...changes,
      };

  setUp(() async {
    folder = await Directory.systemTemp.createTemp('update');
    Hive.init(folder.path);
    await Hive.openBox('settings');
  });
  tearDown(() async {
    await Hive.close();
    await folder.delete(recursive: true);
  });

  test('only complete descriptions from the own website count', () {
    expect(AppUpdate.read(description())!.notes, ['One', 'Two']);
    for (final change in [
      {'file': 'https://example.com/dayan-music/app/Dayan.apk'},
      {'file': 'http://dayan0901.github.io/dayan-music/app/Dayan.apk'},
      {'file': 'https://dayan0901.github.io/other/Dayan.apk'},
      {'sha256': 'abc'},
      {'version': '<b>6</b>'},
      {'build': '9000'},
      {'size': 0},
      {'size': 900 * 1024 * 1024},
    ]) {
      expect(AppUpdate.read(description(change)), isNull, reason: '$change');
    }
  });

  test('says it once, stays closed, and comes back for the next one', () async {
    var now = DateTime(2026, 6);
    var answer = description();
    var questions = 0;
    AppUpdater create() => AppUpdater(
      build: 8000,
      now: () => now,
      folder: () async => Directory('${folder.path}/updates'),
      createClient: () => MockClient((_) async {
        questions++;
        return http.Response(jsonEncode(answer), 200);
      }),
    );
    final updater = create();
    expect(updater.isAnnounced, isFalse);
    await updater.check();
    expect(updater.isAnnounced, isTrue);
    await updater.check();
    expect(questions, 1);

    await updater.close();
    expect(updater.isAnnounced, isFalse);
    expect(updater.update, isNotNull, reason: 'Settings still shows it');
    expect(create().isAnnounced, isFalse, reason: 'also after a restart');

    now = now.add(const Duration(hours: 13));
    answer = description({'version': '6.7', 'build': 9001});
    await updater.check();
    expect(updater.isAnnounced, isTrue);
  });

  test('the same or an older version is no news', () async {
    for (final build in [9000, 9500]) {
      final updater = AppUpdater(
        build: build,
        folder: () async => Directory('${folder.path}/updates'),
        now: () => DateTime(2026, 6, build % 28 + 1),
        createClient: () => MockClient(
          (_) async => http.Response(jsonEncode(description()), 200),
        ),
      );
      await updater.check();
      expect(updater.update, isNull);
    }
  });

  test('installs only the exact file', () async {
    final installed = <String>[];
    var body = app;
    AppUpdater create() => AppUpdater(
      build: 8000,
      folder: () async => Directory('${folder.path}/updates'),
      install: (path) async {
        installed.add(path);
        return true;
      },
      createClient: () => MockClient.streaming((request, _) async {
        final bytes = request.url.path.endsWith('.json')
            ? utf8.encode(jsonEncode(description()))
            : body;
        return http.StreamedResponse(Stream.value(bytes), 200);
      }),
    );
    final updater = create();
    await updater.check();
    body = [...app]..[7] ^= 1;
    await updater.start();
    expect(updater.step, UpdateStep.failed);
    expect(installed, isEmpty);

    body = app;
    await updater.start();
    expect(updater.step, UpdateStep.ready);
    expect(await File(installed.single).readAsBytes(), app);
  });
}
