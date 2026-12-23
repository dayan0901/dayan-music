import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/widgets/now_playing/cover_hero.dart';

void main() {
  testWidgets('one cover grows from the mini player into the player', (
    tester,
  ) async {
    const small = Key('small');
    const large = Key('large');
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Align(
            alignment: Alignment.bottomLeft,
            child: GestureDetector(
              onTap: () => Navigator.push(
                context,
                PageRouteBuilder<void>(
                  transitionDuration: const Duration(milliseconds: 400),
                  pageBuilder: (_, _, _) => const Align(
                    alignment: Alignment.topCenter,
                    child: CoverHero(
                      isLarge: true,
                      child: SizedBox(key: large, width: 300, height: 300),
                    ),
                  ),
                ),
              ),
              child: const CoverHero(
                isLarge: false,
                child: ColoredBox(
                  color: Colors.red,
                  child: SizedBox(key: small, width: 50, height: 50),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(small));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 130));

    // Mid-flight there is a single cover, drawn from the large artwork.
    expect(find.byKey(large), findsOneWidget);
    expect(find.byKey(small), findsNothing);
    final width = tester.getRect(find.byKey(large)).width;
    expect(width, inExclusiveRange(55, 295));

    await tester.pumpAndSettle();
    expect(tester.getSize(find.byKey(large)), const Size(300, 300));
  });
}
