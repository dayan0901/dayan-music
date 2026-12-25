import 'package:flutter_test/flutter_test.dart';
import 'package:musify/services/assistant_activities.dart';
import 'package:musify/services/content_filter.dart';
import 'package:musify/services/profile_service.dart';
import 'package:musify/services/taste_feedback.dart';
import 'package:musify/theme/palettes.dart';
import 'package:musify/theme/skins.dart';

Map<String, dynamic> song(String id, String title, [String artist = 'A']) => {
  'ytid': id,
  'title': title,
  'artist': artist,
};

void main() {
  tearDown(() => hideExplicit.value = false);

  test('an age makes someone a minor or not', () {
    final now = DateTime(2026, 12, 24);
    expect(const Profile(birthYear: 2010).isMinor(now), isTrue);
    expect(const Profile(birthYear: 2006).isMinor(now), isFalse);
    expect(const Profile().isMinor(now), isFalse);
    const profile = Profile(
      name: 'Sara Khan',
      birthYear: 2010,
      gender: Gender.girl,
    );
    final copy = Profile.fromMap(profile.toMap())!;
    expect(copy.gender, Gender.girl);
    expect(copy.firstName, 'Sara');
    expect(Profile.fromMap(null), isNull);
  });

  test('titles for adults are noticed, ordinary ones are not', () {
    for (final title in [
      'Song (Explicit)', 'Track [Uncensored]', 'Sexy Back', '18+ Mix',
      'F**k You', //
    ]) {
      expect(isExplicitSong(song('1', title)), isTrue, reason: title);
    }
    for (final title in [
      'Hello', 'Perfect', 'Essex Road', 'Classic Assembly', 'Tum Hi Ho',
      'Bad Song (Explicit) [Clean Version]', 'Dil Se', //
    ]) {
      expect(isExplicitSong(song('1', title)), isFalse, reason: title);
    }
    expect(isExplicitSong({...song('1', 'Quiet'), 'isExplicit': true}), isTrue);
  });

  test('the filter works only when it is on', () {
    final explicit = song('1', 'Song (Explicit)');
    const feedback = TasteFeedback();
    expect(feedback.isHidden(explicit), isFalse);
    hideExplicit.value = true;
    expect(feedback.isHidden(explicit), isTrue);
    expect(feedback.isHidden(song('2', 'Hello')), isFalse);
  });

  test('songs the catalogue marks are left out, clean versions stay', () {
    final songs = [
      song('a', 'Loud Night (Official Video)', 'Rapper'),
      song('b', 'Loud Night (Clean Version)', 'Rapper'),
      song('c', 'Loud Night', 'Somebody Else'),
      song('d', 'Morning', 'Rapper'),
      song('e', 'Another name', 'X'),
    ];
    final kept = withoutExplicit(songs, [
      (id: 'z', title: 'Loud Night', artist: 'Rapper'),
      (id: 'e', title: 'Other', artist: 'Y'),
    ]);
    expect(kept.map((s) => s['ytid']), ['b', 'c', 'd']);
  });

  test('search moves favourites up only a little', () {
    final results = [
      for (var i = 0; i < 8; i++)
        song('$i', 'Song $i', i == 3 ? 'Arijit Singh' : 'Other $i'),
    ];
    final ranked = rankForUser(
      results,
      favouriteArtists: ['arijit singh'],
      likedIds: {'7'},
    );
    final order = ranked.map((s) => s['ytid']).toList();
    expect(order.first, '0', reason: 'the best match stays first');
    expect(order.indexOf('3'), 1);
    expect(order.indexOf('7'), greaterThan(2));
    expect(order.toSet(), hasLength(8));
  });

  test('requests open the right activity', () {
    for (final (request, activity) in [
      ('make me a party playlist', AssistantActivity.playlist),
      ('find a podcast about space', AssistantActivity.podcasts),
      ('show my listening', AssistantActivity.listening),
      ('discover artists', AssistantActivity.artists),
      ('tell me about this song', AssistantActivity.deepDive),
      ('tum hi ho', null),
      ('perfect ed sheeran', null),
      ('play some party songs', null),
    ]) {
      expect(AssistantActivity.fromRequest(request), activity, reason: request);
    }
    expect(podcastTopic('find me a podcast about space'), 'space');
    expect(podcastTopic('podcasts'), '');
  });

  test('new artists are new, and each is shown once', () {
    final artists = newArtists(
      [
        song('1', 'a', 'Known'),
        song('2', 'b', 'New One'),
        song('3', 'c', 'New One'),
        song('4', 'd', 'Second feat. Known'),
      ],
      ['known'],
    );
    expect(artists.map((s) => s['ytid']), ['2', '4']);
  });

  test('listening is summed up by artist', () {
    final summary = ListeningSummary.of([
      {...song('1', 'a', 'X'), 'seconds': 600},
      {...song('2', 'b', 'Y'), 'seconds': 300},
      {...song('3', 'c', 'Y'), 'seconds': 500},
    ]);
    expect(summary.minutes, 23);
    expect(summary.artists, ['Y', 'X']);
    expect(ListeningSummary.of(const []).isEmpty, isTrue);
  });

  test('every look has colours of its own', () {
    for (final skin in AppSkin.values) {
      if (skin.paletteId == albumPaletteId) continue;
      expect(findPalette(skin.paletteId), isNotNull, reason: skin.name);
    }
    expect(AppSkin.values, hasLength(13));
  });
}
