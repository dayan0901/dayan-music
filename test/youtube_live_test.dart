import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/services/youtube/song_engine.dart';

// Live test: asks YouTube for real songs. Audio servers that this computer may
// not reach are reported, not counted as failures.
final _skip = Platform.environment['DAYAN_TEST_YOUTUBE'] == null
    ? 'Set DAYAN_TEST_YOUTUBE to run'
    : null;

const _songs = [
  'YQHsXMglC9A', '2Vv-BfVoq4g', 'Umqb9KENgmk', 'fJ9rUzIMcZQ', //
  '8HfXXnTo3wI', 'BVDqS_UxWz0', 'kJQP7kiw5Fk', 'JGwWNGJdvx8',
  'RgKAFK5djSk', '60ItHLz5WEA', 'cNGjD0VG4R8', 'ORrFJ63nlcA',
];

void main() {
  setUpAll(() async {
    Hive.init(Directory.systemTemp.createTempSync('dayan_live').path);
    for (final box in ['settings', 'cache', 'user', 'userNoBackup']) {
      await Hive.openBox(box);
    }
    useProxy.value = false;
  });

  test(
    'songs, downloads, search and related songs',
    () async {
      var found = 0;
      var saved = 0;
      for (final id in _songs) {
        final watch = Stopwatch()..start();
        final url = await fetchSongStreamUrl(id, false);
        final lookup = watch.elapsedMilliseconds;
        if (url != null) found++;
        var result = 'no address';
        if (url != null) {
          final stream = (await fetchBestAudioStream(id))!;
          final file = File('${Directory.systemTemp.path}/dayan_live_$id');
          watch.reset();
          try {
            await songEngine.download(stream, file, renew: () async => null);
            saved++;
            result =
                '${stream.audioCodec} ${stream.bitrate.kiloBitsPerSecond.round()} '
                'kbps, ${file.lengthSync() ~/ 1024} KB '
                'in ${watch.elapsedMilliseconds} ms';
            expect(file.lengthSync(), stream.size.totalBytes);
          } on Exception catch (error) {
            result = '$error'.split('\n').first;
          }
        }
        // ignore: avoid_print
        print('$id  address in $lookup ms  $result');
      }
      // ignore: avoid_print
      print('found $found of ${_songs.length}, saved $saved');
      expect(found, greaterThanOrEqualTo(_songs.length - 2));

      for (final query in ['perfect ed sheeran', 'arijit singh tum hi ho']) {
        final watch = Stopwatch()..start();
        final results = await fetchSongsList(query);
        // ignore: avoid_print
        print(
          'search "$query" ${watch.elapsedMilliseconds} ms: '
          '${results.take(3).map((s) => '${s['artist']} – ${s['title']} (${s['duration']}s)').join(' | ')}',
        );
        expect(results.length, greaterThan(8));
      }
      final watch = Stopwatch()..start();
      final related = await getSongsRelatedTo({'ytid': '2Vv-BfVoq4g'});
      // ignore: avoid_print
      print(
        'related ${watch.elapsedMilliseconds} ms: '
        '${related.map((s) => '${s['artist']} – ${s['title']}').join(' | ')}',
      );
      expect(related, isNotEmpty);
      expect((await getSongDetails(0, 'YQHsXMglC9A'))['artist'], 'Adele');
    },
    skip: _skip,
    timeout: const Timeout(Duration(minutes: 8)),
  );
}
