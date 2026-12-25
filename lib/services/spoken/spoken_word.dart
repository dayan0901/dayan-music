/*
 *     Copyright (C) 2026 Valeri Gokadze
 *
 *     Musify is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version.
 *
 *     Musify is distributed in the hope that it will be useful,
 *     but WITHOUT ANY WARRANTY; without even the implied warranty of
 *     MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 *     GNU General Public License for more details.
 *
 *     You should have received a copy of the GNU General Public License
 *     along with this program.  If not, see <https://www.gnu.org/licenses/>.
 *
 *
 *     For more information about Musify, including how to contribute,
 *     please visit: https://github.com/gokadzev/Musify
 */

import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:musify/services/lyrics/lyrics_query.dart';

/// What is spoken rather than sung. It has its own part of the app, its own
/// taste and its own speed, and never mixes with the music.
enum SpokenKind { podcast, book }

/// The kind of a song map or of the extras of a media item. Null for music.
SpokenKind? spokenKindOf(Object? song) =>
    song is Map ? SpokenKind.values.asNameMap()[song['spoken']] : null;

bool isSpoken(Object? song) => spokenKindOf(song) != null;

/// The same for all chapters of one book. An episode stands for itself.
String spokenKey(Map item) =>
    (item['bookId'] ?? item['ytid'])?.toString() ?? '';

/// Who made it: the show of an episode, or the author of a book.
String spokenMaker(Map item) =>
    foldDiacritics(item['artist']?.toString() ?? '').toLowerCase().trim();

/// Words that say nothing about what something is about.
const _emptyWords = {
  'about', 'after', 'audio', 'audiobook', 'book', 'chapter', 'complete',
  'episode', 'from', 'full', 'have', 'hindi', 'podcast', 'part', 'show',
  'story', 'that', 'their', 'this', 'urdu', 'version', 'video', 'what', 'when',
  'which', 'with', 'your', 'latest', 'official', 'interview', 'season', //
};

/// The words of a title that say what it is about.
Set<String> topicWords(Map item) => {
  for (final word in foldDiacritics(
    '${item['bookTitle'] ?? item['title'] ?? ''}',
  ).toLowerCase().split(RegExp(r'[^\p{L}\p{M}\p{N}]+', unicode: true)))
    if (word.length > 3 &&
        !_emptyWords.contains(word) &&
        int.tryParse(word) == null)
      word,
};

/// How far the user got with one episode or book.
@immutable
class SpokenEntry {
  const SpokenEntry({
    required this.item,
    required this.position,
    required this.length,
    required this.at,
    this.heard = Duration.zero,
    this.isFinished = false,
  });

  static SpokenEntry? fromStorage(dynamic stored) {
    if (stored is! Map || stored['item'] is! Map) return null;
    final item = stored['item'] as Map;
    if (spokenKey(item).isEmpty || !isSpoken(item)) return null;
    int number(String key) => stored[key] is int ? stored[key] as int : 0;
    return SpokenEntry(
      item: item,
      position: Duration(seconds: number('at')),
      length: Duration(seconds: number('of')),
      heard: Duration(seconds: number('heard')),
      at: DateTime.fromMillisecondsSinceEpoch(number('time')),
      isFinished: stored['done'] == true,
    );
  }

  /// An episode, or the chapter of a book that was heard last.
  final Map item;
  final Duration position;
  final Duration length;

  /// How long it was listened to altogether.
  final Duration heard;
  final DateTime at;
  final bool isFinished;

  String get key => spokenKey(item);

  /// From 0 to 1; for a book over all its chapters.
  double get share {
    if (isFinished) return 1;
    final part = length == Duration.zero
        ? 0.0
        : (position.inSeconds / length.inSeconds).clamp(0.0, 1.0);
    final (chapter, chapters) = (item['chapter'], item['chapters']);
    return chapter is int && chapters is int && chapters > 0
        ? ((chapter + part) / chapters).clamp(0.0, 1.0)
        : part;
  }

  Map<String, dynamic> toStorage() => {
    'item': item,
    'at': position.inSeconds,
    'of': length.inSeconds,
    'heard': heard.inSeconds,
    'time': at.millisecondsSinceEpoch,
    if (isFinished) 'done': true,
  };
}

/// What the user likes to hear, from 0 to 1 each.
@immutable
class SpokenTaste {
  const SpokenTaste({
    this.makers = const {},
    this.topics = const {},
    this.words = const {},
    this.hiddenMakers = const {},
    this.known = const {},
  });

  /// Learns from [entries] and what was [saved]. Something that was left
  /// after a moment counts against its maker, and what is long ago counts
  /// less.
  factory SpokenTaste.of(
    Iterable<SpokenEntry> entries, {
    Iterable<Map> saved = const [],
    Iterable<Map> hidden = const [],
    required DateTime now,
  }) {
    final makers = <String, double>{};
    final topics = <String, double>{};
    final words = <String, double>{};

    void add(Map item, double weight) {
      void into(Map<String, double> map, String? key, double weight) {
        if (key == null || key.isEmpty) return;
        map[key] = (map[key] ?? 0) + weight;
      }

      into(makers, spokenMaker(item), weight);
      into(topics, item['topic']?.toString(), weight);
      if (weight <= 0) return;
      for (final word in topicWords(item)) {
        into(words, word, weight);
      }
    }

    for (final entry in entries) {
      final days = now.difference(entry.at).inHours / 24;
      final age = pow(0.5, max(0, days) / 30).toDouble();
      final minutes = entry.heard.inSeconds / 60;
      // Ten minutes, or half of something short, show real interest.
      final interest = minutes < 1.5 && entry.share < 0.5
          ? -0.4
          : 0.2 + 0.8 * max(entry.share, min(1, minutes / 25));
      add(entry.item, interest * age);
    }
    for (final item in saved) {
      add(item, 0.8);
    }

    Map<String, double> levelled(Map<String, double> map) {
      final most = map.values.fold(0.0, max);
      return most <= 0
          ? {
              for (final MapEntry(:key, :value) in map.entries)
                if (value < 0) key: -0.5,
            }
          : {
              for (final MapEntry(:key, :value) in map.entries)
                key: (value / most).clamp(-1.0, 1.0),
            };
    }

    final hiddenMakers = <String, int>{};
    for (final item in hidden) {
      final maker = spokenMaker(item);
      hiddenMakers[maker] = (hiddenMakers[maker] ?? 0) + 1;
    }
    return SpokenTaste(
      makers: levelled(makers),
      topics: levelled(topics),
      words: levelled(words),
      hiddenMakers: hiddenMakers,
      known: {
        for (final entry in entries) entry.key,
        for (final item in hidden) spokenKey(item),
      },
    );
  }

  final Map<String, double> makers;
  final Map<String, double> topics;
  final Map<String, double> words;

  /// How often the user turned something by a maker down.
  final Map<String, int> hiddenMakers;

  /// Heard or turned down already, so not to be recommended.
  final Set<String> known;

  bool get isEmpty => makers.isEmpty && topics.isEmpty;

  List<String> _best(Map<String, double> map, int count) =>
      (map.entries.where((entry) => entry.value > 0.05).toList()
            ..sort((a, b) => b.value.compareTo(a.value)))
          .take(count)
          .map((entry) => entry.key)
          .toList();

  List<String> bestMakers(int count) => _best(makers, count);
  List<String> bestTopics(int count) => _best(topics, count);

  /// How well [item] fits, where [rank] from 0 to 1 is its place in the list
  /// it came from.
  double scoreOf(Map item, {double rank = 0}) {
    final maker = spokenMaker(item);
    final shared = topicWords(item)
        .fold(0.0, (sum, word) => sum + (words[word] ?? 0));
    final score =
        1.0 +
        (makers[maker] ?? 0) * 1.6 +
        (topics[item['topic']?.toString()] ?? 0) * 1.1 +
        min(1.5, shared) * 0.9 -
        rank * 0.7;
    return score / (1 + (hiddenMakers[maker] ?? 0) * 1.5);
  }
}

/// The best of [lists] for the user: nothing they know, nothing twice, and
/// not one show after the other.
List<Map<String, dynamic>> rankSpoken(
  Iterable<List<Map<String, dynamic>>> lists,
  SpokenTaste taste, {
  int limit = 20,
  int perMaker = 2,
}) {
  final scores = <String, double>{};
  final items = <String, Map<String, dynamic>>{};
  final titles = <String>{};
  for (final list in lists) {
    for (final (index, item) in list.indexed) {
      final key = spokenKey(item);
      if (key.isEmpty || taste.known.contains(key)) continue;
      final score = taste.scoreOf(item, rank: index / max(1, list.length));
      final title = (topicWords(item).toList()..sort()).join(' ');
      if (!items.containsKey(key) && title.isNotEmpty && !titles.add(title)) {
        continue;
      }
      items.putIfAbsent(key, () => item);
      // In several lists at once is a good sign.
      final before = scores[key];
      scores[key] = before == null ? score : max(before, score) + 0.25;
    }
  }
  final order = items.keys.toList()
    ..sort((a, b) => scores[b]!.compareTo(scores[a]!));
  final perMakerNow = <String, int>{};
  final result = <Map<String, dynamic>>[];
  for (final key in order) {
    final item = items[key]!;
    final maker = spokenMaker(item);
    final count = perMakerNow[maker] = (perMakerNow[maker] ?? 0) + 1;
    if (count > perMaker) continue;
    result.add(item);
    if (result.length >= limit) break;
  }
  return result;
}

/// Remembers episodes and books: where the user stopped, what they saved and
/// what they do not want to see. Everything stays on this phone.
class SpokenLibrary extends ChangeNotifier {
  SpokenLibrary({
    dynamic Function()? read,
    Future<void> Function(Map<String, dynamic> value)? write,
    DateTime Function()? now,
  }) : _read = read ?? _readBox,
       _write = write ?? _writeBox,
       _now = now ?? DateTime.now {
    reload();
  }

  static const _key = 'spokenWord';
  static const _maxEntries = 150;
  static const _maxSaved = 200;
  static const _writeEvery = Duration(seconds: 20);

  static dynamic _readBox() =>
      Hive.isBoxOpen('user') ? Hive.box('user').get(_key) : null;

  static Future<void> _writeBox(Map<String, dynamic> value) async {
    if (Hive.isBoxOpen('user')) await Hive.box('user').put(_key, value);
  }

  final dynamic Function() _read;
  final Future<void> Function(Map<String, dynamic> value) _write;
  final DateTime Function() _now;

  List<SpokenEntry> _entries = const [];
  List<Map> _saved = const [];
  List<Map> _hidden = const [];
  DateTime _writtenAt = DateTime.fromMillisecondsSinceEpoch(0);

  void reload() {
    final stored = _read();
    List<Map> maps(String key) => [
      if (stored is Map && stored[key] is List)
        for (final item in stored[key] as List)
          if (item is Map && isSpoken(item)) item,
    ];
    _entries = [
      if (stored is Map && stored['entries'] is List)
        for (final entry in stored['entries'] as List)
          ?SpokenEntry.fromStorage(entry),
    ];
    _saved = maps('saved');
    _hidden = maps('hidden');
    notifyListeners();
  }

  Future<void> _store() {
    _writtenAt = _now();
    return _write({
      'entries': [for (final entry in _entries) entry.toStorage()],
      'saved': _saved,
      'hidden': _hidden,
    });
  }

  /// Newest first.
  List<SpokenEntry> entriesOf(SpokenKind kind) => [
    for (final entry in _entries)
      if (spokenKindOf(entry.item) == kind) entry,
  ];

  /// What was begun and not finished.
  List<SpokenEntry> toContinue(SpokenKind kind) => [
    for (final entry in entriesOf(kind))
      if (!entry.isFinished && entry.heard >= const Duration(seconds: 30))
        entry,
  ].take(12).toList();

  SpokenEntry? entry(String key) =>
      _entries.where((entry) => entry.key == key).firstOrNull;

  /// Where to go on with [song]. Null when it starts at the beginning.
  Duration? positionOf(Map song) {
    final entry = this.entry(spokenKey(song));
    if (entry == null ||
        entry.item['ytid'] != song['ytid'] ||
        entry.isFinished ||
        entry.position < const Duration(seconds: 10) ||
        (entry.length > Duration.zero &&
            entry.length - entry.position < const Duration(seconds: 15))) {
      return null;
    }
    return entry.position;
  }

  static Map<String, dynamic> _compact(Map song) => {
    for (final MapEntry(:key, :value) in song.entries)
      if (key is String &&
          !const {'queueEntryId', 'audioPath', 'artworkPath'}.contains(key) &&
          (value is String || value is num || value is bool))
        key: value,
  };

  /// Notes that [song] is heard at [position] now.
  void note(
    Map song,
    Duration position,
    Duration length, {
    bool isLast = false,
  }) {
    if (!isSpoken(song) || spokenKey(song).isEmpty) return;
    final now = _now();
    final old = entry(spokenKey(song));
    final isSame = old != null && old.item['ytid'] == song['ytid'];
    // Only what was really heard counts, not a jump with the slider.
    final step = isSame ? position - old.position : Duration.zero;
    final heardNow = step > Duration.zero && step < const Duration(seconds: 40)
        ? step
        : Duration.zero;
    final isOver =
        length > Duration.zero &&
        length - position < Duration(seconds: min(60, length.inSeconds ~/ 20));
    final (chapter, chapters) = (song['chapter'], song['chapters']);
    final isLastChapter =
        chapter is! int || chapters is! int || chapter >= chapters - 1;
    _entries = [
      SpokenEntry(
        item: _compact(song),
        position: position,
        length: length,
        heard: (old?.heard ?? Duration.zero) + heardNow,
        at: now,
        isFinished: isOver && isLastChapter,
      ),
      for (final entry in _entries)
        if (entry.key != spokenKey(song)) entry,
    ].take(_maxEntries).toList();
    if (!isSame) notifyListeners();
    if (!isSame || isLast || now.difference(_writtenAt) >= _writeEvery) {
      unawaited(_store());
    }
  }

  List<Map<String, dynamic>> savedOf(SpokenKind kind) => [
    for (final item in _saved)
      if (spokenKindOf(item) == kind) Map<String, dynamic>.from(item),
  ];

  bool isSaved(Map item) =>
      _saved.any((other) => spokenKey(other) == spokenKey(item));

  Future<void> setSaved(Map item, {required bool isSaved}) {
    final key = spokenKey(item);
    _saved = [
      if (isSaved) _compact(item),
      for (final other in _saved)
        if (spokenKey(other) != key) other,
    ].take(_maxSaved).toList();
    if (isSaved) _removeHidden(key);
    notifyListeners();
    return _store();
  }

  bool isHidden(Map item) =>
      _hidden.any((other) => spokenKey(other) == spokenKey(item));

  void _removeHidden(String key) => _hidden = [
    for (final other in _hidden)
      if (spokenKey(other) != key) other,
  ];

  /// Shows less like [item].
  Future<void> setHidden(Map item, {required bool isHidden}) {
    final key = spokenKey(item);
    _removeHidden(key);
    if (isHidden) {
      _hidden = [_compact(item), ..._hidden].take(_maxSaved).toList();
      _saved = [
        for (final other in _saved)
          if (spokenKey(other) != key) other,
      ];
    }
    notifyListeners();
    return _store();
  }

  /// Takes something out of "Continue listening".
  Future<void> forget(String key) {
    _entries = [
      for (final entry in _entries)
        if (entry.key != key) entry,
    ];
    notifyListeners();
    return _store();
  }

  SpokenTaste tasteFor(SpokenKind kind) => SpokenTaste.of(
    entriesOf(kind),
    saved: savedOf(kind),
    hidden: _hidden.where((item) => spokenKindOf(item) == kind),
    now: _now(),
  );
}

final spokenLibrary = SpokenLibrary();
