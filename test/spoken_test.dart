import 'package:flutter_test/flutter_test.dart';
import 'package:musify/services/friends/friend_models.dart';
import 'package:musify/services/last_session.dart';
import 'package:musify/services/spoken/archive_books.dart';
import 'package:musify/services/spoken/spoken_word.dart';
import 'package:musify/utilities/mediaitem.dart';

final now = DateTime(2026, 12, 25, 12);

Map<String, dynamic> episode(
  String id,
  String title, {
  String by = 'Show',
  String? topic,
}) => {
  'ytid': id,
  'title': title,
  'artist': by,
  'duration': 1800,
  'spoken': 'podcast',
  'topic': ?topic,
};

const book = {
  'bookId': 'sherlock_64kb',
  'title': 'Sherlock Holmes',
  'artist': 'Conan Doyle',
  'duration': 9000,
  'spoken': 'book',
  'topic': 'mystery',
};

OpenBook sherlock() => readBook(book, {
  'metadata': {'description': 'A <b>detective</b> &amp; friend<br/>Read by X'},
  'files': [
    {'name': 'cover.jpg', 'format': 'JPEG'},
    {
      'name': 'part_02.mp3',
      'format': '64Kbps MP3',
      'title': '02 - The Red-Headed League',
      'length': '55:10',
    },
    {
      'name': 'part_01.mp3',
      'format': '64Kbps MP3',
      'title': '01 - A Scandal in Bohemia',
      'length': '3906.74',
    },
    {'name': 'part_01.ogg', 'format': 'Ogg Vorbis'},
    {'name': '../evil.mp3', 'format': '64Kbps MP3'},
  ],
});

void main() {
  group('the last session', () {
    final queue = [
      for (var i = 0; i < 200; i++)
        {
          'ytid': 'id$i',
          'title': 'Song $i',
          'queueEntryId': 'entry$i',
          'extra': {'not': 'kept'},
        },
    ];

    test('keeps the song, its place and what is close to it', () {
      final session = LastSession.of(
        queue,
        index: 50,
        position: const Duration(seconds: 70),
        length: const Duration(minutes: 3),
        mix: 'mix',
      );
      final read = LastSession.fromStorage(session.toStorage())!;
      expect(read.songs[read.index]['ytid'], 'id50');
      expect(read.songs.length, lessThan(100));
      expect(read.songs.first.containsKey('queueEntryId'), isFalse);
      expect(read.songs.first.containsKey('extra'), isFalse);
      expect(read.startAt, const Duration(seconds: 70));
      expect(read.mix, 'mix');
    });

    test('takes the newer place only for the same song', () {
      final stored = LastSession.of(
        queue,
        index: 3,
        position: const Duration(seconds: 5),
      ).toStorage();
      expect(
        LastSession.fromStorage(stored, position: ['id3', 42000])!.position,
        const Duration(seconds: 42),
      );
      expect(
        LastSession.fromStorage(stored, position: ['id9', 42000])!.position,
        const Duration(seconds: 5),
      );
    });

    test('starts a song again that was nearly over', () {
      final session = LastSession.of(
        queue,
        index: 0,
        position: const Duration(seconds: 178),
        length: const Duration(minutes: 3),
      );
      expect(session.startAt, Duration.zero);
    });

    test('ignores what is broken', () {
      for (final stored in [
        null,
        'x',
        {'songs': <Map>[], 'index': 0, 'ms': 0},
        {
          'songs': [
            {'ytid': ''},
          ],
          'index': 0,
          'ms': 0,
        },
        {
          'songs': [
            {'ytid': 'a'},
          ],
          'index': 4,
          'ms': 0,
        },
      ]) {
        expect(LastSession.fromStorage(stored), isNull);
      }
    });
  });

  group('books', () {
    test('are read from what the archive answers', () {
      final result = bookFrom({
        'identifier': 'emma_solo',
        'title': 'Emma (version 2)',
        'creator': ['Jane Austen', 'Other'],
        'runtime': '10:17:59',
      }, genre: BookGenre.romance)!;
      expect(result['title'], 'Emma');
      expect(result['artist'], 'Jane Austen');
      expect(result['duration'], 10 * 3600 + 17 * 60 + 59);
      expect(result['topic'], 'romance');
      expect(bookFrom({'identifier': 'a b', 'title': 'x'}), isNull);
      expect(bookFrom('nothing'), isNull);
    });

    test('have their chapters in order, each with an address', () {
      final open = sherlock();
      expect(open.chapters.map((chapter) => chapter['title']), [
        'A Scandal in Bohemia',
        'The Red-Headed League',
      ]);
      expect(open.chapters.first['duration'], 3907);
      expect(open.chapters.first['chapters'], 2);
      expect(open.description, contains('A detective & friend\nRead by X'));
      final id = '${open.chapters.first['ytid']}';
      expect(
        chapterAddress(id),
        'https://archive.org/download/sherlock_64kb/part_01.mp3',
      );
      expect(chapterAddress('dQw4w9WgXcQ'), isNull);
      expect(isBookChapter('archive-x/../../y.mp3'), isFalse);
      expect(bookOfChapter(open.chapters.first)['title'], 'Sherlock Holmes');
    });

    test('keep what they are on the way through the player and to friends', () {
      final chapter = sherlock().chapters[1];
      final back = mediaItemToMap(mapToMediaItem(chapter));
      for (final key in ['spoken', 'bookId', 'bookTitle', 'chapter']) {
        expect(back[key], chapter[key], reason: key);
      }
      final shared = expandSong(compactSong(chapter))!;
      expect(shared['ytid'], chapter['ytid']);
      expect(isSpoken(shared), isTrue);
      expect(expandSong({'y': 'archive-x/../../y.mp3'}), isNull);
    });
  });

  group('the library', () {
    late dynamic stored;
    SpokenLibrary library() => SpokenLibrary(
      read: () => stored,
      write: (value) async => stored = value,
      now: () => now,
    );
    setUp(() => stored = null);

    test('goes on where an episode was left, also after a restart', () {
      final talk = episode('a', 'Talk');
      const length = Duration(minutes: 30);
      library()
        ..note(talk, Duration.zero, length)
        ..note(talk, const Duration(seconds: 30), length)
        ..note(talk, const Duration(minutes: 12), length, isLast: true);
      final again = library();
      expect(again.positionOf(talk), const Duration(minutes: 12));
      expect(again.toContinue(SpokenKind.podcast).single.key, 'a');
      expect(again.toContinue(SpokenKind.book), isEmpty);
      // The jump forward was not listened to.
      expect(
        again.entriesOf(SpokenKind.podcast).single.heard,
        const Duration(seconds: 30),
      );
    });

    test('knows the chapter of a book and when it is over', () {
      final [first, last] = sherlock().chapters;
      const length = Duration(minutes: 55);
      final books = library()
        ..note(first, const Duration(minutes: 54, seconds: 20), length)
        ..note(first, const Duration(minutes: 54, seconds: 55), length);
      expect(books.toContinue(SpokenKind.book), hasLength(1));
      books.note(last, const Duration(minutes: 20), length);
      final entry = books.toContinue(SpokenKind.book).single;
      expect(entry.key, 'sherlock_64kb');
      expect(entry.item['chapter'], 1);
      expect(entry.share, closeTo(0.68, 0.01));
      books.note(last, const Duration(minutes: 54, seconds: 50), length);
      expect(books.toContinue(SpokenKind.book), isEmpty);
    });

    test('songs are none of its business', () {
      final empty = library()
        ..note({'ytid': 'x', 'title': 'Song'}, Duration.zero, Duration.zero);
      expect(empty.entriesOf(SpokenKind.podcast), isEmpty);
    });

    test('something is either saved or not wanted', () async {
      final talk = episode('a', 'Talk');
      final list = library();
      await list.setSaved(talk, isSaved: true);
      expect(list.isSaved(talk), isTrue);
      await list.setHidden(talk, isHidden: true);
      expect(list.isSaved(talk), isFalse);
      expect(list.isHidden(talk), isTrue);
      await list.setSaved(talk, isSaved: true);
      expect(list.isHidden(talk), isFalse);
    });
  });

  group('recommendations', () {
    SpokenEntry heard(Map<String, dynamic> item, int minutes) => SpokenEntry(
      item: item,
      position: Duration(minutes: minutes),
      length: const Duration(minutes: 30),
      heard: Duration(minutes: minutes),
      at: now.subtract(const Duration(days: 1)),
    );

    test('prefer what was really listened to', () {
      final taste = SpokenTaste.of([
        heard(
          episode('1', 'Black holes', by: 'Space Talk', topic: 'science'),
          28,
        ),
        heard(episode('2', 'Bank shares', by: 'Money', topic: 'business'), 1),
      ], now: now);
      final ranked = rankSpoken([
        [
          episode('3', 'Tax advice', by: 'Money', topic: 'business'),
          episode('4', 'Cooking rice', by: 'Kitchen'),
          episode('5', 'Mars rovers', by: 'Space Talk', topic: 'science'),
          episode('1', 'Black holes', by: 'Space Talk', topic: 'science'),
        ],
      ], taste);
      expect(ranked.first['ytid'], '5');
      expect(ranked.last['ytid'], '3');
      expect(ranked.map((item) => item['ytid']), isNot(contains('1')));
    });

    test('show less of what was turned down', () {
      final taste = SpokenTaste.of(
        const [],
        hidden: [episode('1', 'One', by: 'Loud')],
        now: now,
      );
      final ranked = rankSpoken([
        [
          episode('2', 'Two words', by: 'Loud'),
          episode('3', 'Three things', by: 'Quiet'),
        ],
      ], taste);
      expect(ranked.first['ytid'], '3');
    });

    test('mix shows and never repeat an episode', () {
      final ranked = rankSpoken([
        [
          for (var i = 0; i < 6; i++)
            episode('a$i', 'Part number$i', by: 'Same'),
          episode('b', 'Other', by: 'Another'),
        ],
        [episode('b', 'Other', by: 'Another')],
      ], const SpokenTaste());
      expect(ranked.where((item) => item['artist'] == 'Same'), hasLength(2));
      expect(ranked.where((item) => item['ytid'] == 'b'), hasLength(1));
    });
  });
}
