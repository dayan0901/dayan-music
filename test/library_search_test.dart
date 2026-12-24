import 'package:flutter_test/flutter_test.dart';
import 'package:musify/services/library_search.dart';

void main() {
  Map song(String title, String artist) => {
    'ytid': '$title$artist',
    'title': title,
    'artist': artist,
  };

  final library = [
    song('Tum Hi Ho', 'Arijit Singh'),
    song('Pyaar Hua Iqraar Hua', 'Lata Mangeshkar'),
    song('Channa Mereya', 'Arijit Singh'),
    song('Phir Le Aaya Dil', 'Arijit Singh'),
    song('Someone Like You', 'Adele'),
    song('Déjà vu', 'Olivia Rodrigo'),
    song('تم ہی ہو', 'Atif Aslam'),
    song('Excuses', 'AP Dhillon'),
  ];

  List<String> find(String query) => [
    for (final found in searchLibrary(query, library)) found['title'] as String,
  ];

  test('finds songs while they are typed', () {
    expect(find('tum h'), ['Tum Hi Ho']);
    expect(find('some'), ['Someone Like You']);
    expect(find('arijit chan'), ['Channa Mereya']);
    expect(find('s'), isEmpty);
    expect(find(''), isEmpty);
  });

  test('forgives another spelling', () {
    expect(find('tum hee ho'), ['Tum Hi Ho']);
    expect(find('pyar hua'), ['Pyaar Hua Iqraar Hua']);
    expect(find('chana meraya'), ['Channa Mereya']);
    expect(find('fir le aya dil'), ['Phir Le Aaya Dil']);
    expect(find('deja vu'), ['Déjà vu']);
    expect(find('somone like yu'), ['Someone Like You']);
    expect(find('تم ہی'), ['تم ہی ہو']);
  });

  test('does not guess wildly', () {
    expect(find('shape of you'), isEmpty);
    expect(find('levitating'), isEmpty);
  });

  test('what was played last comes first among equals', () {
    expect(find('arijit').first, 'Tum Hi Ho');
    expect(find('arijit'), hasLength(3));
  });

  test('a big library is searched between two letters', () {
    final many = [
      for (var i = 0; i < 5000; i++) song('Long song title $i', 'Artist $i'),
    ];
    final watch = Stopwatch()..start();
    searchLibrary('long title artst', many);
    expect(watch.elapsedMilliseconds, lessThan(400));
  });
}
