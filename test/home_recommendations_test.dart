import 'package:flutter_test/flutter_test.dart';
import 'package:musify/services/home_recommendations.dart';

void main() {
  test('mixes new artists in after the top favourites', () {
    final names = pickArtistNames(
      ['A', 'B', 'C', 'D', 'E'],
      [
        {'artist': 'a'},
        {'artist': 'New'},
      ],
    );
    expect(names, ['A', 'B', 'C', 'D', 'New', 'E']);
  });
}
