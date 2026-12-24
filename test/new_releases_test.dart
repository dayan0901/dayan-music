import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:musify/services/new_releases.dart';

void main() {
  late Directory folder;
  setUp(() async {
    folder = await Directory.systemTemp.createTemp('releases');
    Hive.init(folder.path);
    await Hive.openBox('user');
    await Hive.openBox('settings');
  });
  tearDown(() async {
    await Hive.close();
    await folder.delete(recursive: true);
  });

  Map release(String id, String year) => {
    'ytid': id,
    'title': id,
    'year': year,
  };

  test('only what came out since is new, for a month', () async {
    var now = DateTime(2026, 6, 1, 12);
    var page = [release('b', '2026'), release('a', '2019')];
    var followed = <Map>[
      {'ytid': 'UC1', 'title': 'Artist'},
    ];
    var loads = 0;
    final releases = NewReleases(
      followed: () => followed,
      loadProfile: (_) async {
        loads++;
        return {'releases': page};
      },
      now: () => now,
      pause: Duration.zero,
    );
    List<String> ids() => [
      for (final release in releases.releases) release['ytid'] as String,
    ];

    await releases.check();
    expect(ids(), ['b'], reason: 'the newest one of an artist just followed');
    await releases.check();
    expect(loads, 1, reason: 'not asked again so soon');

    now = now.add(const Duration(hours: 13));
    // One came out, an old one was added again.
    page = [release('c', '2026'), release('old', '2003'), ...page];
    await releases.check();
    expect(ids(), ['c', 'b']);

    // A page that leaves one out does not make it new later.
    now = now.add(const Duration(days: 1));
    final whole = page;
    page = [release('a', '2019')];
    await releases.check();
    now = now.add(const Duration(days: 1));
    page = whole;
    await releases.check();
    expect(ids(), ['c', 'b']);

    now = now.add(const Duration(days: 31));
    expect(ids(), isEmpty);
    followed = [];
    await releases.check();
    expect(Hive.box('user').get('followedReleases'), isEmpty);
  });

  test(
    'last year still counts in January, and failures harm nothing',
    () async {
      final releases = NewReleases(
        followed: () => [
          {'ytid': 'broken'},
          {'ytid': 'fine'},
        ],
        loadProfile: (artist) async => artist['ytid'] == 'broken'
            ? throw const SocketException('offline')
            : {
                'releases': [release('december', '2026')],
              },
        now: () => DateTime(2027, 1, 10),
        pause: Duration.zero,
      );
      await releases.check();
      expect(releases.releases.single['ytid'], 'december');
    },
  );
}
