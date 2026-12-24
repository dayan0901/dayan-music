import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/localization/app_localizations.dart';
import 'package:musify/services/appearance_service.dart';
import 'package:musify/services/support_service.dart';
import 'package:musify/theme/app_themes.dart';
import 'package:musify/theme/skins.dart';
import 'package:musify/widgets/home/coffee_sheet.dart';

class _Phone {
  _Phone({this.installed});

  DateTime now = DateTime(2026, 12, 24, 20);
  DateTime? installed;
  int? stored;

  late final reminder = SupportReminder(
    read: () => stored,
    write: (value) async => stored = value,
    installedAt: () async => installed,
    now: () => now,
  );

  void pass(Duration time) => now = now.add(time);
}

void main() {
  group('asks', () {
    test('a week after installing, not earlier', () async {
      final phone = _Phone(installed: DateTime(2026, 12, 24, 19));
      expect(await phone.reminder.isDue(), isFalse);
      phone.pass(const Duration(days: 6, hours: 22));
      expect(await phone.reminder.isDue(), isFalse);
      phone.pass(const Duration(hours: 1));
      expect(await phone.reminder.isDue(), isTrue);
    });

    test('at once when the app is older than a week', () async {
      final phone = _Phone(installed: DateTime(2026, 12, 10));
      expect(await phone.reminder.isDue(), isTrue);
    });

    test('new users only after a week, however old the file is', () async {
      final phone = _Phone(installed: DateTime(2026, 11));
      expect(await phone.reminder.isDue(isNew: true), isFalse);
      phone.pass(const Duration(days: 7));
      expect(await phone.reminder.isDue(), isTrue);
    });

    test('again after 7 days, or never', () async {
      final phone = _Phone(installed: DateTime(2026, 12, 10));
      expect(await phone.reminder.isDue(), isTrue);
      await phone.reminder.askLater();
      expect(await phone.reminder.isDue(), isFalse);
      phone.pass(const Duration(days: 6));
      expect(await phone.reminder.isDue(), isFalse);
      phone.pass(const Duration(days: 1));
      expect(await phone.reminder.isDue(), isTrue);

      await phone.reminder.neverAskAgain();
      phone.pass(const Duration(days: 900));
      expect(await phone.reminder.isDue(), isFalse);
    });

    test('also when the clock was wrong for a while', () async {
      final phone = _Phone(installed: DateTime(2031));
      expect(await phone.reminder.isDue(), isFalse);
      phone.pass(const Duration(days: 7));
      expect(await phone.reminder.isDue(), isTrue);
    });

    test('and works without an install date', () async {
      final phone = _Phone();
      expect(await phone.reminder.isDue(), isFalse);
      phone.pass(const Duration(days: 7));
      expect(await phone.reminder.isDue(), isTrue);
    });
  });

  test('the account numbers are complete', () {
    // Remainder of the bank number's own checksum (ISO 13616).
    const iban = SupportAccounts.meezanIban;
    final digits = (iban.substring(4) + iban.substring(0, 4))
        .split('')
        .map((c) => int.parse(c, radix: 36))
        .join();
    expect(BigInt.parse(digits) % BigInt.from(97), BigInt.one);
    expect(iban, endsWith(SupportAccounts.meezanAccount));
    expect(SupportAccounts.easypaisa, matches(r'^03\d{9}$'));
    expect(SupportAccounts.binanceAddress, matches(r'^0x[0-9a-f]{40}$'));
  });

  group('the page', () {
    late _Phone phone;
    late Directory folder;

    setUpAll(() async {
      folder = await Directory.systemTemp.createTemp('dayan_support');
      Hive.init(folder.path);
      await Hive.openBox('settings');
    });

    tearDownAll(() async {
      await Hive.close();
      await folder.delete(recursive: true);
    });

    Future<void> open(WidgetTester tester, {double textSize = 1}) async {
      phone = _Phone()..stored = 1;
      await tester.pumpWidget(
        MaterialApp(
          theme: getAppTheme(
            paletteOfSkin(appSkin.value).toColorScheme(),
            appSkin.value,
          ),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textSize)),
            child: child!,
          ),
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => showCoffeeSheet(context, phone.reminder),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }

    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 150));
      }
    }

    final inAWeek = DateTime(2026, 12, 31, 20).millisecondsSinceEpoch;

    testWidgets('fits small phones with large letters in every look', (
      tester,
    ) async {
      addTearDown(() => appSkin.value = AppSkin.dayan);
      addTearDown(tester.view.reset);
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(320, 568);
      for (final skin in AppSkin.values) {
        appSkin.value = skin;
        await open(tester, textSize: 1.5);
        for (final way in ['Easypaisa', 'Meezan Bank', 'Binance']) {
          await tester.ensureVisible(find.text(way));
          await tester.pump();
          await tester.tap(find.text(way));
          await settle(tester);
          expect(tester.takeException(), isNull, reason: '${skin.name} $way');
        }
        await tester.tap(find.text('Cancel'));
        await settle(tester);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('copies the numbers exactly', (tester) async {
      final copied = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied.add((call.arguments as Map)['text'] as String);
          }
          return null;
        },
      );
      await open(tester);
      for (final (way, labels) in [
        ('Easypaisa', ['Number']),
        ('Meezan Bank', ['Account number', 'IBAN']),
        ('Binance', ['Address']),
      ]) {
        await tester.ensureVisible(find.text(way));
        await tester.tap(find.text(way));
        await settle(tester);
        for (final label in labels) {
          await tester.ensureVisible(find.byTooltip('Copy $label'));
          await tester.pump();
          await tester.tap(find.byTooltip('Copy $label'));
          await tester.pump();
          expect(find.byTooltip('Copied'), findsOneWidget);
          await tester.pump(const Duration(seconds: 3));
        }
      }
      expect(copied, [
        '03416485939',
        '00300115131711',
        'PK23MEZN0000300115131711',
        '0xafeb4c07191db1e0ad8233db8b20ad6d121f93e4',
      ]);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('Cancel keeps quiet for 7 days', (tester) async {
      await open(tester);
      // Also when the app is closed at this moment.
      expect(phone.stored, inAWeek);
      expect(find.text('I sent it'), findsNothing);
      await tester.tap(find.text('Cancel'));
      await settle(tester);
      expect(find.text('Buy Dayan a coffee'), findsNothing);
      expect(phone.stored, inAWeek);
    });

    testWidgets('without the tick it never comes back', (tester) async {
      await open(tester);
      await tester.tap(find.text('Remind me after 7 days'));
      await tester.pump();
      await tester.tap(find.text('Cancel'));
      await settle(tester);
      expect(await phone.reminder.isDue(), isFalse);
      phone.pass(const Duration(days: 365));
      expect(await phone.reminder.isDue(), isFalse);
    });
  });
}
