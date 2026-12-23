import 'package:flutter_test/flutter_test.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/services/youtube/song_engine.dart';

void main() {
  String url(Duration left) =>
      'https://audio.test/videoplayback?expire='
      '${DateTime.now().add(left).millisecondsSinceEpoch ~/ 1000}';

  test('an address is reused until shortly before it expires', () {
    expect(isStreamUrlExpired(url(const Duration(hours: 2))), isFalse);
    expect(isStreamUrlExpired(url(const Duration(minutes: 5))), isTrue);
    expect(isStreamUrlExpired(url(const Duration(hours: -1))), isTrue);
    expect(isStreamUrlExpired('https://audio.test/song'), isFalse);
  });

  test('a refusal keeps the song, a removed song does not', () {
    expect(
      isNetworkError(const SongUnavailableException('id', 'removed')),
      isFalse,
    );
  });

  test('audio is asked for with a range, which YouTube sends fast', () {
    expect(SongEngine().playbackHeaders['Range'], 'bytes=0-');
  });
}
