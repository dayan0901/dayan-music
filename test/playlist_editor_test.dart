import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/localization/app_localizations.dart';
import 'package:musify/screens/playlist_editor_page.dart';

void main() {
  Map? result;

  // The same song twice: entries must not be mixed up.
  Map<String, dynamic> playlist() => {
    'title': 'Mine',
    'list': [
      for (final id in ['a', 'b', 'c', 'a']) {'ytid': id, 'title': 'song $id'},
    ],
  };

  List<Object?> savedIds() =>
      (result!['list'] as List).map((song) => (song as Map)['ytid']).toList();

  Future<void> open(WidgetTester tester) async {
    result = null;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await Navigator.push<Map>(
              context,
              MaterialPageRoute(
                builder: (_) => PlaylistEditorPage(playlist: playlist()),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Future<void> save(WidgetTester tester) async {
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
  }

  Future<void> dragHandle(WidgetTester tester, int index, double dy) async {
    final handle = find
        .byIcon(FluentIcons.re_order_dots_vertical_24_regular)
        .at(index);
    final gesture = await tester.startGesture(tester.getCenter(handle));
    await tester.pump(const Duration(milliseconds: 100));
    for (var i = 0; i < 10; i++) {
      await gesture.moveBy(Offset(0, dy / 10));
      await tester.pump(const Duration(milliseconds: 30));
    }
    await gesture.up();
    await tester.pumpAndSettle();
  }

  testWidgets('dragging a handle changes the order', (tester) async {
    await open(tester);
    final height = tester.getSize(find.byType(ListTile).at(1)).height;
    await dragHandle(tester, 2, -height * 2.2);
    await save(tester);
    expect(savedIds(), ['c', 'a', 'b', 'a']);
  });

  testWidgets('dragging down lands where it was dropped', (tester) async {
    await open(tester);
    final height = tester.getSize(find.byType(ListTile).at(1)).height;
    await dragHandle(tester, 0, height * 1.2);
    await save(tester);
    expect(savedIds(), ['b', 'a', 'c', 'a']);
  });

  testWidgets('selected songs move and are removed together', (tester) async {
    await open(tester);
    await tester.tap(find.text('song b'));
    await tester.tap(find.text('song a').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(FluentIcons.arrow_upload_24_regular));
    await tester.pumpAndSettle();
    await tester.tap(find.text('song b'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    await save(tester);
    expect(savedIds(), ['b', 'a', 'c']);
  });

  testWidgets('undo brings a swiped song back', (tester) async {
    await open(tester);
    await tester.drag(find.text('song c'), const Offset(-600, 0));
    await tester.pumpAndSettle();
    expect(find.text('song c'), findsNothing);
    await tester.tap(find.byIcon(FluentIcons.arrow_undo_24_regular));
    await tester.pumpAndSettle();
    expect(find.text('song c'), findsOneWidget);
  });

  testWidgets('closing with changes asks first', (tester) async {
    await open(tester);
    await tester.drag(find.text('song c'), const Offset(-600, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(FluentIcons.dismiss_24_regular));
    await tester.pumpAndSettle();
    expect(find.text('Leave without saving your changes?'), findsOneWidget);
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(find.text('open'), findsOneWidget);
    expect(result, isNull);
  });
}
