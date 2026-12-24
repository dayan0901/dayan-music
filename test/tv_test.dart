import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/utilities/tv.dart';
import 'package:musify/widgets/tv/remote_control.dart';
import 'package:musify/widgets/tv/remote_tap.dart';
import 'package:musify/widgets/tv/tv_player.dart';

void main() {
  Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyEvent(key);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  Widget app(Widget body) => MaterialApp(
    builder: (context, child) => RemoteControl(child: child!),
    home: Scaffold(body: body),
  );

  testWidgets('arrows and OK reach everything that can be tapped', (
    tester,
  ) async {
    final tapped = <int>[];
    await tester.pumpWidget(
      app(
        Row(
          children: [
            for (var i = 0; i < 3; i++)
              RemoteTap(
                // The middle one has nothing to do and is skipped.
                onTap: i == 1 ? null : () => tapped.add(i),
                child: const SizedBox(width: 100, height: 100),
              ),
          ],
        ),
      ),
    );
    // The first one is selected without any key.
    await tester.pump(const Duration(milliseconds: 500));
    await press(tester, LogicalKeyboardKey.select);
    await press(tester, LogicalKeyboardKey.arrowRight);
    await press(tester, LogicalKeyboardKey.select);
    expect(tapped, [0, 2]);
  });

  testWidgets('lists inside lists bring the selection into view', (
    tester,
  ) async {
    final tapped = <String>[];
    final page = ScrollController();
    await tester.pumpWidget(
      app(
        SingleChildScrollView(
          controller: page,
          child: Column(
            children: [
              for (var row = 0; row < 8; row++)
                SizedBox(
                  height: 220,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      for (var i = 0; i < 12; i++)
                        RemoteTap(
                          onTap: () => tapped.add('$row-$i'),
                          child: SizedBox(width: 180, child: Text('$row-$i')),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));
    for (var i = 0; i < 5; i++) {
      await press(tester, LogicalKeyboardKey.arrowDown);
    }
    for (var i = 0; i < 6; i++) {
      await press(tester, LogicalKeyboardKey.arrowRight);
    }
    await press(tester, LogicalKeyboardKey.select);
    expect(tapped, ['5-6']);
    expect(page.offset, greaterThan(600));
    expect(tester.getCenter(find.text('5-6')).dx, inInclusiveRange(200, 600));
    expect(tester.getCenter(find.text('5-6')).dy, inInclusiveRange(150, 450));
  });

  testWidgets('a text field does not catch the remote', (tester) async {
    final below = FocusNode();
    addTearDown(below.dispose);
    await tester.pumpWidget(
      app(
        Column(
          children: [
            const TextField(autofocus: true),
            TextButton(
              focusNode: below,
              onPressed: () {},
              child: const Text('Below'),
            ),
          ],
        ),
      ),
    );
    await tester.pump();
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(below.hasPrimaryFocus, isTrue);
  });

  test('seeking stays inside the song', () {
    const length = Duration(minutes: 3);
    Duration seek(int from, {bool isForward = true, int repeats = 0}) =>
        tvSeekTarget(
          Duration(seconds: from),
          length,
          isForward: isForward,
          repeats: repeats,
        );
    expect(seek(60).inSeconds, 70);
    expect(seek(60, isForward: false).inSeconds, 50);
    expect(seek(60, repeats: 20).inSeconds, 80);
    expect(seek(4, isForward: false), Duration.zero);
    expect(seek(178).inSeconds, 177);
  });

  testWidgets('quick presses cause one request', (tester) async {
    final values = <int>[];
    final settled = Settled<int>(values.add);
    for (var i = 0; i < 5; i++) {
      settled.add(i);
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(settled.pending, 4);
    await tester.pump(const Duration(milliseconds: 400));
    expect(values, [4]);
    expect(settled.pending, isNull);
  });
}
