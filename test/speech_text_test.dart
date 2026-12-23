import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/theme/palettes.dart';
import 'package:musify/utilities/fade_utils.dart';
import 'package:musify/utilities/speech_text.dart';

void main() {
  String say(String title, String artist, {String? query}) =>
      songAnnouncement(title: title, artist: artist, query: query).text;

  test('reads song names naturally', () {
    expect(
      say('Perfect (Official Music Video)', 'Ed Sheeran'),
      'Now playing Perfect by Ed Sheeran',
    );
    expect(
      say('Hello 🎵 | Lyrics', 'Adele - Topic'),
      'Now playing Hello by Adele',
    );
    expect(
      say('Kesariya', 'Pritam, Arijit Singh, Amitabh Bhattacharya'),
      'Now playing Kesariya by Pritam and Arijit Singh',
    );
    expect(say("Don't Stop Me Now", ''), "Now playing Don't Stop Me Now");
    expect(say('Video', 'India.Arie'), 'Now playing Video by India.Arie');
  });

  test('does not claim an order for swapped uploads', () {
    expect(
      say('Arijit Singh', 'Jaise Mera Tu', query: 'jaise mera tu'),
      'Now playing Arijit Singh, Jaise Mera Tu',
    );
    expect(
      say('Perfect', 'Ed Sheeran', query: 'perfect ed sheeran'),
      'Now playing Perfect by Ed Sheeran',
    );
  });

  test('uses Hindi for Hindi titles', () {
    final result = songAnnouncement(title: 'तुम ही हो', artist: 'Arijit Singh');
    expect(result.languageTag, 'hi-IN');
    expect(result.text, 'अब चल रहा है, तुम ही हो, Arijit Singh');
  });

  test('songs fade in and out but are never muted', () {
    double at(int seconds) => songEdgeVolume(
      position: Duration(seconds: seconds),
      duration: const Duration(seconds: 200),
      fadeIn: const Duration(seconds: 2),
      fadeOut: const Duration(seconds: 4),
    );
    expect(at(0), 0.05);
    expect(at(1), 0.5);
    expect(at(100), 1);
    expect(at(198), 0.5);
    expect(at(200), 0.05);
  });

  test('text stays readable in every palette', () {
    double contrast(Color a, Color b) {
      final x = a.computeLuminance();
      final y = b.computeLuminance();
      return x > y ? (x + 0.05) / (y + 0.05) : (y + 0.05) / (x + 0.05);
    }

    final palettes = [
      ...appPalettes,
      for (var hue = 0; hue < 360; hue += 20)
        for (final saturation in [0.0, 0.5, 1.0])
          AppPalette.fromColor(
            HSLColor.fromAHSL(1, hue.toDouble(), saturation, 0.5).toColor(),
            id: 'test $hue $saturation',
            name: '',
          ),
    ];
    for (final palette in palettes) {
      final scheme = palette.toColorScheme();
      for (final (name, text, background, minimum) in [
        ('body', scheme.onSurface, scheme.surface, 7.0),
        ('small', scheme.onSurfaceVariant, scheme.surfaceContainerHighest, 4.5),
        ('accent', scheme.primary, scheme.surface, 4.5),
        ('button', scheme.onPrimary, scheme.primary, 4.5),
        ('lyrics', Colors.white, scheme.tertiaryContainer, 4.5),
      ]) {
        expect(
          contrast(text, background),
          greaterThanOrEqualTo(minimum),
          reason: '${palette.id}: $name',
        );
      }
    }
  });
}
