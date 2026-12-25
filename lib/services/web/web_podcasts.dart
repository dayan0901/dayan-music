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
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:musify/services/spoken/podcasts.dart';
import 'package:musify/services/spoken/spoken_word.dart';
import 'package:musify/services/lyrics/lyrics_query.dart';

/// The podcasts of the browser version, which cannot search YouTube.
///
/// See `tool/web/make_podcasts.py`, which writes the list.
class WebPodcasts {
  WebPodcasts(this.episodes);

  factory WebPodcasts.fromJson(String text) {
    final data = jsonDecode(text) as Map<String, dynamic>;
    return WebPodcasts([
      for (final line in const LineSplitter().convert('${data['episodes']}'))
        if (line.split('\t') case [
          final id,
          final title,
          final show,
          final seconds,
          final topic,
        ])
          episodeFrom(
            id: id,
            title: title,
            show: show,
            seconds: int.tryParse(seconds, radix: 36),
            topic: topic == _bookTopic ? 'urduHindi' : topic,
            kind: topic == _bookTopic ? SpokenKind.book : SpokenKind.podcast,
          ),
    ]);
  }

  static const _bookTopic = 'urduBooks';

  final List<Map<String, dynamic>> episodes;

  /// Everything on [topic]. The start moves on every day, as the list itself
  /// only changes with the app.
  List<Map<String, dynamic>> about(
    String? topic, {
    required SpokenKind kind,
    required DateTime now,
  }) {
    final all = [
      for (final episode in episodes)
        if (spokenKindOf(episode) == kind && episode['topic'] == topic) episode,
    ];
    if (all.isEmpty) return all;
    final start = now.difference(DateTime(2026)).inDays * 7 % all.length;
    return [...all.skip(start), ...all.take(start)];
  }

  static Set<String> _words(String text) => {
    for (final word in foldDiacritics(
      text,
    ).toLowerCase().split(RegExp(r'[^\p{L}\p{M}\p{N}]+', unicode: true)))
      if (word.length > 1 && !const {'podcast', 'audiobook'}.contains(word))
        word,
  };

  /// Episodes with the words in the title or the name of the show, those with
  /// most of them first.
  List<Map<String, dynamic>> search(String words, {required SpokenKind kind}) {
    final wanted = _words(words);
    if (wanted.isEmpty) return const [];
    final found = <(int, Map<String, dynamic>)>[];
    for (final episode in episodes) {
      if (spokenKindOf(episode) != kind) continue;
      final has = _words('${episode['title']} ${episode['artist']}');
      final hits = wanted.where(has.contains).length;
      if (hits * 2 >= wanted.length && hits > 0) found.add((hits, episode));
    }
    // Sorting would mix up equal ones.
    return [
      for (var hits = wanted.length; hits > 0; hits--)
        for (final (count, episode) in found)
          if (count == hits) episode,
    ];
  }
}

Future<WebPodcasts>? _podcasts;

Future<WebPodcasts> get webPodcasts async {
  try {
    return await (_podcasts ??= _load());
  } catch (_) {
    // The next request tries again.
    _podcasts = null;
    rethrow;
  }
}

Future<WebPodcasts> _load() async {
  final response = await http
      .get(Uri.base.resolve('data/podcasts.json'))
      .timeout(const Duration(seconds: 30));
  if (response.statusCode != 200) {
    throw http.ClientException('Podcasts: ${response.statusCode}');
  }
  return WebPodcasts.fromJson(utf8.decode(response.bodyBytes));
}
