import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:musify/services/io_service.dart';
import 'package:musify/services/stored_paths.dart';
import 'package:musify/utilities/audio_length.dart';

void main() {
  late Directory folder;
  setUp(() async => folder = await Directory.systemTemp.createTemp('iphone'));
  tearDown(() => folder.delete(recursive: true));

  List<int> box(String type, List<int> content) => [
    ...(ByteData(4)..setUint32(0, content.length + 8)).buffer.asUint8List(),
    ...type.codeUnits,
    ...content,
  ];

  List<int> numbers(List<int> values) => [
    for (final value in values)
      ...(ByteData(4)..setUint32(0, value)).buffer.asUint8List(),
  ];

  test('the length of a song is read from its index', () async {
    final file = File('${folder.path}/song.m4a');
    await file.writeAsBytes([
      ...box('ftyp', List.filled(16, 0)),
      ...box('moov', List.filled(700, 0)),
      ...box('sidx', [
        ...numbers([0, 1, 44100, 0, 0]),
        0, 0, 0, 2, // Two parts follow.
        ...numbers([5000, 441000, 0x90000000]),
        ...numbers([5000, 220500, 0x90000000]),
      ]),
      ...box('mdat', List.filled(100, 0)),
    ]);
    expect(await readAudioLength(file), const Duration(seconds: 15));
  });

  test('other files are left to the player', () async {
    final file = File('${folder.path}/voice.m4a');
    await file.writeAsBytes([
      ...box('ftyp', List.filled(16, 0)),
      ...box('mdat', List.filled(100, 0)),
    ]);
    expect(await readAudioLength(file), isNull);
    await file.writeAsBytes([1, 2, 3]);
    expect(await readAudioLength(file), isNull);
    expect(await readAudioLength(File('${folder.path}/none')), isNull);
  });

  test('the length of a stream is in its address', () {
    Duration? length(String query) => streamLength(
      Uri.parse('https://a.googlevideo.com/videoplayback$query'),
    );
    expect(length('?dur=212.091'), const Duration(milliseconds: 212091));
    expect(length('?dur=0.000'), isNull);
    expect(length(''), isNull);
  });

  test('downloads are found again in a new folder', () async {
    Hive.init(folder.path);
    await Hive.openBox('settings');
    final user = await Hive.openBox('user');
    final other = await Hive.openBox('userNoBackup');

    applicationDirPath = '/old/Documents/Musify';
    await moveStoredPaths();
    await other.put('offlineSongs', [
      {'ytid': 'a', 'audioPath': '/old/Documents/Musify/tracks/a.m4a'},
      {'ytid': 'b', 'audioPath': '/old/Documents/Musify2/tracks/b.m4a'},
    ]);
    await user.put('name', 'Sara');

    applicationDirPath = '/new/Documents/Musify';
    await moveStoredPaths();
    final songs = other.get('offlineSongs') as List;
    expect(songs[0]['audioPath'], '/new/Documents/Musify/tracks/a.m4a');
    expect(songs[1]['audioPath'], '/old/Documents/Musify2/tracks/b.m4a');
    expect(user.get('name'), 'Sara');
    await Hive.close();
  });
}
