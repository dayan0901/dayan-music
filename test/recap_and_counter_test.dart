import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:musify/services/monthly_recap.dart';
import 'package:musify/services/usage_counter.dart';

List<Map<String, dynamic>> songs(List<(String, int)> list) => [
  for (final (index, (artist, seconds)) in list.indexed)
    {
      'ytid': 'id$index',
      'title': 'Song $index',
      'artist': artist,
      'seconds': seconds,
      'playCount': 9 - index,
    },
];

void main() {
  group('the recap', () {
    test('asks questions that have one right answer', () {
      for (var seed = 0; seed < 40; seed++) {
        final recap = MonthlyRecap.of(
          '2026-11',
          minutes: 300,
          songs: songs([('A', 900), ('B', 950), ('C', 300), ('B', 200)]),
          random: Random(seed),
        )!;
        final song = recap.songQuestion!;
        expect(song.options[song.answer]['ytid'], 'id0');
        final artist = recap.artistQuestion!;
        expect(artist.options[artist.answer], 'B');
        final minutes = recap.minutesQuestion!;
        expect(minutes.options[minutes.answer], 300);
        expect(minutes.options.toSet(), hasLength(3));
      }
    });

    test('is not made from next to nothing', () {
      expect(
        MonthlyRecap.of('2026-11', minutes: 90, songs: songs([('A', 9)])),
        isNull,
      );
      expect(
        MonthlyRecap.of(
          '2026-11',
          minutes: 2,
          songs: songs([('A', 9), ('B', 9), ('C', 9)]),
        ),
        isNull,
      );
    });

    test('knows what kind of listener it was', () {
      ListenerKind kind(List<(String, int)> list) =>
          MonthlyRecap.of('2026-01', minutes: 60, songs: songs(list))!.kind;
      expect(kind([('A', 900), ('B', 90), ('C', 90)]), ListenerKind.repeater);
      expect(
        kind([('A', 300), ('A', 300), ('A', 300), ('B', 100)]),
        ListenerKind.loyal,
      );
      expect(
        kind([for (var i = 0; i < 8; i++) ('Artist $i', 100)]),
        ListenerKind.explorer,
      );
    });

    test('has the right month', () {
      final recap = MonthlyRecap.of(
        '2026-01',
        minutes: 60,
        songs: songs([('A', 9), ('B', 9), ('C', 9)]),
      )!;
      expect(recap.month, DateTime(2026));
    });
  });

  group('the counter', () {
    late Map<String, dynamic> stored;
    late List<http.Request> requests;
    late DateTime now;
    late int answer;

    UsageCounter counter() => UsageCounter(
      read: (key) => stored[key],
      write: (key, value) async => stored[key] = value,
      now: () => now,
      client: MockClient((request) async {
        requests.add(request);
        return http.Response('', answer);
      }),
    );
    List<String?> paths() => [
      for (final request in requests) request.url.queryParameters['p'],
    ];

    setUp(() {
      stored = {};
      requests = [];
      now = DateTime.utc(2026, 12, 25, 9, 10);
      answer = 200;
    });

    test('counts a new phone once, then once a day and an hour', () async {
      final usage = counter();
      await usage.count();
      await usage.count();
      expect(paths(), ['/app/new', '/app/today', '/app/now']);
      requests.clear();
      now = now.add(const Duration(hours: 1));
      await usage.count();
      expect(paths(), ['/app/now']);
      requests.clear();
      now = now.add(const Duration(days: 1));
      await usage.count();
      expect(paths(), ['/app/today', '/app/now']);
    });

    test('sends nothing that stays the same for one person', () async {
      final usage = counter();
      await usage.count();
      final agents = {
        for (final request in requests) request.headers['User-Agent'],
      };
      expect(agents, hasLength(3));
      for (final request in requests) {
        expect(request.url.queryParameters.keys, ['p', 't', 'q', 'rnd']);
        expect(request.body, isEmpty);
      }
    });

    test('tries again later when the counter is away', () async {
      final usage = counter();
      answer = 503;
      await usage.count();
      expect(requests, hasLength(1));
      answer = 200;
      await usage.count();
      expect(paths().skip(1), ['/app/new', '/app/today', '/app/now']);
    });

    test('is silent when it is turned off', () async {
      final usage = counter();
      await usage.setOn(isOn: false);
      await usage.count();
      usage.start();
      expect(requests, isEmpty);
    });
  });
}
