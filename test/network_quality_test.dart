import 'package:flutter_test/flutter_test.dart';
import 'package:musify/services/network_quality.dart';
import 'package:musify/utilities/greetings.dart';

void main() {
  test('quality follows the speed of the connection', () {
    final quality = NetworkQuality();
    expect(quality.current, 'high');
    quality.applyDownlink(150);
    expect(quality.current, 'low');
    quality.applyDownlink(300);
    expect(quality.current, 'medium');
    quality.applyDownlink(null);
    expect(quality.current, 'medium', reason: 'unknown changes nothing');
    quality.applyDownlink(20000);
    expect(quality.current, 'high');
  });

  test('a stall lowers the quality for a while', () {
    var now = DateTime(2026, 12, 24, 20);
    final quality = NetworkQuality(now: () => now)..reportSlow();
    expect(quality.current, 'medium');
    quality
      ..reportSlow()
      ..reportSlow();
    expect(quality.current, 'low');
    now = now.add(const Duration(minutes: 11));
    expect(quality.current, 'high');
  });

  test('greetings are short, varied and fit the time', () {
    for (var hour = 0; hour < 24 * 7; hour++) {
      final time = DateTime(2026, 12, 21).add(Duration(hours: hour));
      final lines = greetingsFor(time);
      expect(lines.length, greaterThanOrEqualTo(3));
      for (final line in lines) {
        expect(line.length, lessThanOrEqualTo(14), reason: line);
        expect(line, isNot(contains('Good evening')));
      }
    }
    expect(greetingsFor(DateTime(2026, 12, 25, 18)), contains('It’s Friyay!'));
    expect(
      greetingsFor(DateTime(2026, 12, 23, 8), name: 'Sara').first,
      'Hey Sara!',
    );
  });
}
