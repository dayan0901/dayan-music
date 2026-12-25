import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:musify/services/spoken/podcasts.dart';
import 'package:musify/services/spoken/spoken_word.dart';
import 'package:musify/services/web/web_podcasts.dart';

void main() {
  final podcasts = WebPodcasts.fromJson(
    File('web/data/podcasts.json').readAsStringSync(),
  );
  final now = DateTime(2026, 12, 25);

  test('every topic of the browser version is filled', () {
    for (final topic in PodcastTopic.values) {
      final list = podcasts.about(
        topic.name,
        kind: SpokenKind.podcast,
        now: now,
      );
      expect(list.length, greaterThan(20), reason: topic.name);
      expect(
        list.every((episode) => episode['duration'] as int >= 480),
        isTrue,
      );
    }
    final books = podcasts.about('urduHindi', kind: SpokenKind.book, now: now);
    expect(books.length, greaterThan(20));
  });

  test('another day starts with other episodes', () {
    List<Object?> ids(DateTime day) => [
      for (final episode in podcasts.about(
        'science',
        kind: SpokenKind.podcast,
        now: day,
      ))
        episode['ytid'],
    ];
    final today = ids(now);
    final tomorrow = ids(now.add(const Duration(days: 1)));
    expect(today.first, isNot(tomorrow.first));
    expect(today.toSet(), tomorrow.toSet());
  });

  test('a search finds shows by name', () {
    final found = podcasts.search(
      'Mel Robbins podcast',
      kind: SpokenKind.podcast,
    );
    expect(found, isNotEmpty);
    expect(
      '${found.first['title']} ${found.first['artist']}'.toLowerCase(),
      contains('robbins'),
    );
    expect(podcasts.search('zzzz', kind: SpokenKind.podcast), isEmpty);
    expect(podcasts.search('podcast', kind: SpokenKind.podcast), isEmpty);
  });
}
