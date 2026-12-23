import 'package:flutter_test/flutter_test.dart';
import 'package:musify/services/song_assistant.dart';

void main() {
  void expectRequest(
    String input,
    AssistantAction action, [
    String query = '',
  ]) {
    final request = parseAssistantRequest(input);
    expect(request.action, action, reason: input);
    expect(request.query, query, reason: input);
  }

  test('treats remembered lyrics as a song to play', () {
    const play = AssistantAction.play;
    expectRequest(
      'jaise mera tu jaise tera mai',
      play,
      'jaise mera tu jaise tera mai',
    );
    expectRequest('i want to hold your hand', play, 'i want to hold your hand');
    expectRequest('don’t stop me now', play, 'don’t stop me now');
    expectRequest('the next episode', play, 'the next episode');
  });

  test('strips the command around a song', () {
    const play = AssistantAction.play;
    expectRequest('Play Hello by Adele.', play, 'Hello by Adele');
    expectRequest('hey can you play Tum Hi Ho', play, 'Tum Hi Ho');
    expectRequest('Tum Hi Ho chalao', play, 'Tum Hi Ho');
    expectRequest('तुम ही हो बजाओ', play, 'तुम ही हो');
    expectRequest(
      'play the song that goes hello from the other side',
      play,
      'hello from the other side',
    );
  });

  test('recognises queue requests', () {
    const queue = AssistantAction.queue;
    expectRequest('add Hello by Adele to my queue', queue, 'Hello by Adele');
    expectRequest('queue Kesariya', queue, 'Kesariya');
    expectRequest('play Kesariya next', queue, 'Kesariya');
  });

  test('recognises playback controls', () {
    expectRequest('Pause', AssistantAction.pause);
    expectRequest('गाना बंद करो।', AssistantAction.pause);
    expectRequest('play', AssistantAction.resume);
    expectRequest('next song', AssistantAction.next);
    expectRequest('play next song', AssistantAction.next);
    expectRequest('previous', AssistantAction.previous);
  });

  test('recognises mixes without mistaking song titles for them', () {
    const mix = AssistantAction.mix;
    expectRequest('play some romantic songs', mix, 'romantic songs');
    expectRequest('sad hindi songs', mix, 'sad hindi songs');
    expectRequest('songs by Arijit Singh', mix, 'Arijit Singh songs');
    expectRequest('play something chill', mix, 'chill songs');
    expectRequest('Arijit Singh ke gaane chalao', mix, 'Arijit Singh songs');
    expectRequest('sad song', AssistantAction.play, 'sad song');
    expectRequest(
      'the sound of music',
      AssistantAction.play,
      'the sound of music',
    );
    expectRequest(
      'something just like this',
      AssistantAction.play,
      'something just like this',
    );
  });

  test('recognises the smart commands', () {
    expectRequest('Surprise me!', AssistantAction.surprise);
    expectRequest('more like this', AssistantAction.similar);
    expectRequest('What song is this?', AssistantAction.nameSong);
    expectRequest('slow down', AssistantAction.slower);
    expectRequest('like this song', AssistantAction.like);
  });

  test('reads sleep timer lengths', () {
    Duration? timer(String input) {
      final request = parseAssistantRequest(input);
      return request.action == AssistantAction.sleepTimer
          ? request.duration
          : null;
    }

    expect(timer('stop in 20 minutes'), const Duration(minutes: 20));
    expect(timer('set a sleep timer for 1 hour'), const Duration(hours: 1));
    expect(timer('sleep timer 30 minutes'), const Duration(minutes: 30));
    expect(timer('stop in 0 minutes'), isNull);
    expect(timer('stop in the name of love'), isNull);
  });

  test('a mix only takes single songs', () {
    bool single(int? seconds, {bool isLive = false}) => isSingleSong((
      title: 'x',
      duration: seconds == null ? null : Duration(seconds: seconds),
      isLive: isLive,
    ));
    expect(single(200), isTrue);
    expect(single(3600), isFalse);
    expect(single(30), isFalse);
    expect(single(null), isFalse);
    expect(single(200, isLive: true), isFalse);
  });

  group('rankSongCandidates', () {
    SongCandidate song(String title, [int? seconds = 200]) => (
      title: title,
      duration: seconds == null ? null : Duration(seconds: seconds),
      isLive: false,
    );

    test('moves unrequested versions below the original', () {
      final order = rankSongCandidates('kaun tujhe', [
        song('Kaun Tujhe (Slowed + Reverb)'),
        song('Kaun Tujhe Lyrical'),
        song('Kaun Tujhe Jukebox', 3600),
      ]);
      expect(order.first, 1);
      expect(order.last, 2);
    });

    test('keeps a version the user asked for', () {
      final order = rankSongCandidates('kaun tujhe slowed reverb', [
        song('Kaun Tujhe (Slowed + Reverb)'),
        song('Kaun Tujhe'),
      ]);
      expect(order.first, 0);
    });

    test('keeps search order for equal hits and unknown durations', () {
      expect(rankSongCandidates('a', [song('x', null), song('y')]), [0, 1]);
      expect(rankSongCandidates('a', []), isEmpty);
    });
  });
}
