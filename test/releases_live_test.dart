import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:musify/services/artist_service.dart';
import 'package:musify/services/new_releases.dart';

/// Shows what would be new from real artists. Needs the internet:
/// `DAYAN_TEST_YOUTUBE=1 flutter test test/releases_live_test.dart`
void main() {
  test(
    'real artists',
    () async {
      HttpOverrides.global = null;
      Hive.init(Directory.systemTemp.createTempSync('releases').path);
      for (final box in ['user', 'settings', 'cache']) {
        await Hive.openBox(box);
      }
      final artists = <Map>[
        for (final name in ['Arijit Singh', 'Atif Aslam', 'The Weeknd'])
          ...await searchVerifiedArtists(name, limit: 1),
      ];
      expect(artists, hasLength(3));
      final releases = NewReleases(followed: () => artists);
      await releases.check();
      for (final release in releases.releases) {
        final album = await getArtistAlbum(release['ytid'].toString());
        // ignore: avoid_print
        print(
          '${release['artist']}: ${release['title']} (${release['year']}), '
          '${(album?['list'] as List?)?.length} songs',
        );
      }
    },
    skip: Platform.environment['DAYAN_TEST_YOUTUBE'] != '1',
    timeout: const Timeout(Duration(minutes: 1)),
  );
}
