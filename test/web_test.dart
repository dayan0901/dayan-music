import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:musify/services/data_manager.dart';
import 'package:musify/services/friends/friend_crypto.dart';
import 'package:musify/services/web/song_catalog.dart';
import 'package:musify/services/web/web_music.dart';

/// A small catalogue in the format `tool/web/make_catalog.py` writes.
SongCatalog _catalog() => SongCatalog.fromJson(
  jsonEncode({
    'names': [
      'Atif Aslam',
      'Atif Aslam & Shreya Ghoshal',
      'Adele',
      'BTS',
      'Beyoncé',
    ],
    'songs': [
      'aaaaaaaaaaa\tTajdar-e-Haram\t0\tgo\t9',
      'bbbbbbbbbbb\tTera Hone Laga Hoon\t1\t8c\t7',
      'ccccccccccc\tHello\t2\t8c\t9',
      'ddddddddddd\tHello Goodbye\t0\t8c\t2',
      'eeeeeeeeeee\tDynamite\t3\t5j\t8e',
      'fffffffffff\tHalo\t4\t7a\t6',
      'ggggggggggg\tHello\t2\t8c\t1',
      'hhhhhhhhhhh\tAadat\t0\t8c\t3',
    ].join('\n'),
    'artists': [
      ['UCatif', 'Atif Aslam', 'https://x/a.jpg', '1'],
      ['UCadele', 'Adele', 'https://x/b.jpg', '0'],
    ],
    'lists': [
      ['PL1', 'p', 'Hindi Romance', '', '', -1, '0 1'],
      ['mix-sad', 'q', 'Sad songs', '', '', -1, '2 7'],
      ['MPREx', 'a', 'Jal Pari', 'https://x/c.jpg', '2004', 0, '7 3'],
    ],
    'related': {'2': '5 0 6'},
  }),
);

List<String> _ids(List<Map<String, dynamic>> songs) => [
  for (final song in songs) song['ytid'] as String,
];

void main() {
  group('song catalogue', () {
    final catalog = _catalog();

    test('finds songs by title, artist and both', () {
      expect(_ids(catalog.search('hello')).first, 'ccccccccccc');
      expect(_ids(catalog.search('tera hone laga')), ['bbbbbbbbbbb']);
      expect(_ids(catalog.search('atif aslam aadat')).first, 'hhhhhhhhhhh');
      expect(_ids(catalog.search('hello adele song')).first, 'ccccccccccc');
    });

    test('does not mind accents, signs and mistakes', () {
      expect(_ids(catalog.search('beyonce halo')), ['fffffffffff']);
      expect(_ids(catalog.search('tajdar e haram')).first, 'aaaaaaaaaaa');
      expect(_ids(catalog.search('dynamyte')), ['eeeeeeeeeee']);
      expect(catalog.search('   '), isEmpty);
      expect(catalog.search('zzzzqqqq'), isEmpty);
    });

    test('shows the same recording once', () {
      expect(_ids(catalog.search('hello')), isNot(contains('ggggggggggg')));
    });

    test('knows songs for a mood', () {
      expect(
        _ids(catalog.search('sad songs')),
        containsAll(['ccccccccccc', 'hhhhhhhhhhh']),
      );
    });

    test('songs have what the app needs', () {
      final song = catalog.search('dynamite').single;
      expect(song['title'], 'Dynamite');
      expect(song['artist'], 'BTS');
      expect(song['duration'], 199);
      expect(song['isExplicit'], true);
      expect(song['image'], contains('eeeeeeeeeee'));
    });

    test('related songs leave out the song itself and its other uploads', () {
      final related = _ids(catalog.related('ccccccccccc'));
      expect(related.take(3), contains('fffffffffff'));
      expect(related, isNot(contains('ccccccccccc')));
      expect(related, isNot(contains('ggggggggggg')));
      expect(catalog.related('unknown'), isEmpty);
    });

    test('another upload replaces one that may not be played', () {
      expect(
        catalog.otherVersion('Hello', 'Adele', {'ccccccccccc'}),
        'ggggggggggg',
      );
      expect(catalog.otherVersion('Halo', 'Beyoncé', {'fffffffffff'}), isNull);
    });

    test('artist pages open by id, name and a song of two singers', () {
      for (final (id, name) in [
        ('UCatif', null),
        ('Atif Aslam', null),
        ('UCother', 'Atif Aslam & Shreya Ghoshal'),
      ]) {
        final page = catalog.artistPage(id, name: name)!;
        expect(page['title'], 'Atif Aslam');
        expect(page['topSongs'], isNotEmpty);
        expect((page['releases'] as List).single['title'], 'Jal Pari');
        expect((page['relatedArtists'] as List).single['title'], 'Adele');
      }
      // No page of their own, but a song.
      expect(catalog.artistPage('BTS')!['topSongs'], hasLength(1));
      expect(catalog.artistPage('nobody at all'), isNull);
      expect(_ids(catalog.songsOf('Atif Aslam')), hasLength(4));
    });

    test('albums and playlists open with their songs', () {
      final album = catalog.listWithSongs('MPREx')!;
      expect(album['isAlbum'], true);
      expect((album['list'] as List).first['image'], 'https://x/c.jpg');
      expect(catalog.searchLists('jal pari', albums: true), hasLength(1));
      expect(catalog.searchLists('jal pari', albums: false), isEmpty);
      expect(catalog.listWithSongs('PL1')!['list'], hasLength(2));
      expect(catalog.listWithSongs('nothing'), isNull);
    });

    test('suggests while typing', () {
      expect(catalog.suggest('atif').first, 'atif aslam');
      expect(catalog.suggest('dyna'), contains('dynamite bts'));
    });
  });

  test('songs from Audius', () {
    final track = {
      'id': 'x1',
      'title': ' Night Drive ',
      'duration': 180,
      'is_streamable': true,
      'user': {'name': 'Someone'},
      'artwork': {'150x150': 's', '480x480': 'm'},
    };
    final song = audiusSong(track)!;
    expect(song['title'], 'Night Drive');
    expect(isAudiusSong(song['ytid']), true);
    expect(
      audiusAddress('${song['ytid']}'),
      'https://api.audius.co/v1/tracks/x1/stream?app_name=Dayan',
    );
    expect(audiusSong({...track, 'is_stream_gated': true}), isNull);
    expect(audiusSong({...track, 'duration': 5}), isNull);
  });

  test('a backup can move between phone and browser', () {
    final content = {
      'likedSongs': [
        {'ytid': 'aaaaaaaaaaa', 'title': 'Tajdar', 'duration': 600},
      ],
      'name': 'ü',
      3: 1.5,
    };
    final bytes = writeHiveBackup(content);
    expect(readHiveBackup('user', bytes), content);
    expect(
      () => readHiveBackup(
        'user',
        Uint8List.sublistView(bytes, 0, bytes.length - 3),
      ),
      throwsA(anything),
    );
    expect(() => readHiveBackup('user', Uint8List(0)), throwsFormatException);
  });

  test('messages are packed the way older versions of the app read', () async {
    final channel = await SecureChannel.fromInvite(
      'DAYAN-AAAAA-BBBBB-CCCCC-DDDDD',
    );
    final message = {'text': 'سلام 🎵 ' * 40};
    expect(await channel.open(await channel.seal(message)), message);
    expect(GZipCodec().decode(packText('hello')), utf8.encode('hello'));
  });
}
