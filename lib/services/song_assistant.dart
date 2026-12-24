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

import 'package:musify/main.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/services/content_filter.dart';
import 'package:musify/services/mood_mixes.dart';
import 'package:musify/services/proxy_manager.dart';
import 'package:musify/services/taste_feedback.dart';
import 'package:musify/services/web/web_music.dart';
import 'package:musify/utilities/formatter.dart';
import 'package:musify/utilities/platform_utils.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

enum AssistantAction {
  play,
  queue,
  mix,
  similar,
  surprise,
  pause,
  resume,
  next,
  previous,
  like,
  nameSong,
  faster,
  slower,
  normalSpeed,
  sleepTimer,
}

class AssistantRequest {
  const AssistantRequest(this.action, [this.query = '', this.duration]);

  final AssistantAction action;

  /// What to search for. Only set for [AssistantAction.play],
  /// [AssistantAction.queue] and [AssistantAction.mix].
  final String query;

  /// Only set for [AssistantAction.sleepTimer].
  final Duration? duration;
}

const _controlPhrases = <AssistantAction, Set<String>>{
  AssistantAction.surprise: {
    'surprise me', 'play something', 'play anything', 'play some music',
    'play some songs', 'kuch bhi chalao', 'kuch bhi bajao', 'kuch chalao',
    'kuch sunao', 'कुछ भी चलाओ', 'कुछ सुनाओ', //
  },
  AssistantAction.similar: {
    'more like this', 'songs like this', 'play more like this',
    'play songs like this', 'similar songs', 'play similar songs',
    'aise hi gaane', 'aise aur gaane', 'aise gaane chalao',
    'ऐसे और गाने', 'ऐसे ही गाने', //
  },
  AssistantAction.like: {
    'like', 'like this', 'like this song', 'i like this song',
    'save this song', 'add to liked songs', 'ye gaana pasand hai',
    'यह गाना पसंद है', //
  },
  AssistantAction.nameSong: {
    'what song is this', 'which song is this', 'what is this song',
    'what’s playing', "what's playing", 'whats playing', 'who sings this',
    'kaun sa gaana hai', 'ye kaun sa gaana hai', 'यह कौन सा गाना है', //
  },
  AssistantAction.faster: {
    'faster', 'play faster', 'speed up', 'tez karo', 'तेज़ करो', //
  },
  AssistantAction.slower: {
    'slower', 'play slower', 'slow down', 'dheere karo', 'धीरे करो', //
  },
  AssistantAction.normalSpeed: {'normal speed', 'reset speed'},
  AssistantAction.pause: {
    'pause', 'stop', 'pause the song', 'stop the song', 'pause music',
    'stop music', 'ruko', 'band karo', 'gaana band karo', 'gana band karo',
    'रुको', 'बंद करो', 'गाना बंद करो', //
  },
  AssistantAction.resume: {
    'play', 'resume', 'continue', 'play music', 'chalao', 'चलाओ', //
  },
  AssistantAction.next: {
    'next', 'skip', 'next song', 'skip this song', 'play next song',
    'play the next song', 'agla gaana', 'agla gana', 'अगला गाना', //
  },
  AssistantAction.previous: {
    'previous', 'previous song', 'go back', 'play previous song',
    'play the previous song', 'pichla gaana', 'pichla gana', 'पिछला गाना', //
  },
};

const _politePrefix =
    r'^(?:(?:hey|hi|ok|okay|please|can you|could you|i want you to|i want to|i wanna)\s+)*';

final _queuePatterns = [
  RegExp(
    '$_politePrefix(?:add|put)\\s+(.+?)\\s+(?:to|in|into|on)\\s+(?:my\\s+|the\\s+)?queue\$',
    caseSensitive: false,
  ),
  RegExp('$_politePrefix(?:queue)(?:\\s+up)?\\s+(.+)\$', caseSensitive: false),
  RegExp('$_politePrefix(?:play)\\s+(.+?)\\s+next\$', caseSensitive: false),
  RegExp(
    r'^(.+?)\s+(?:queue (?:me|mein|mai) (?:daalo|dalo|add karo)|क्यू में डालो)$',
    caseSensitive: false,
  ),
];

final _playPatterns = [
  RegExp(
    '$_politePrefix(?:play|find|search(?: for)?|listen to)\\s+(?:me\\s+)?(.+)\$',
    caseSensitive: false,
  ),
  RegExp(
    r'^(.+?)\s+(?:play karo|chalao|bajao|lagao|sunao|चलाओ|बजाओ|लगाओ|सुनाओ)$',
    caseSensitive: false,
  ),
];

const _moods =
    'romantic|love|sad|happy|party|dance|workout|gym|chill|lofi|lo-fi|relaxing|'
    'calm|focus|study|sleep|travel|rain|motivational|devotional|bhakti|sufi|'
    'old|new|latest|trending|top|punjabi|hindi|english|bollywood|rock|pop|rap|'
    'hip hop|90s|80s|70s|2000s|instrumental|classical|ghazal|acoustic|'
    'रोमांटिक|दर्द भरे|उदास|पार्टी|पुराने|नए|हिंदी|पंजाबी|भक्ति';

/// Requests for several songs rather than one. Kept narrow, so that titles
/// such as "Sad Song" or "Sound of Music" are still played as songs.
final _mixPatterns = [
  RegExp(
    '^(?:some |a few |any )?((?:$_moods)(?: (?:$_moods))*)'
    r'\s+(?:songs|music|mix|playlist|vibes|gaane|gane|गाने)$',
    caseSensitive: false,
  ),
  RegExp(
    '^(?:something|kuch|कुछ)\\s+((?:$_moods)(?: (?:$_moods))*)\$',
    caseSensitive: false,
  ),
  RegExp(
    r'^(?:some |a few |the best |best )?songs\s+(?:by|of|from)\s+(.+)$',
    caseSensitive: false,
  ),
  RegExp(r'^(?:a\s+)?mix\s+of\s+(.+)$', caseSensitive: false),
  RegExp(r'^(.+?)\s+(?:ke gaane|ke gane|के गाने)$', caseSensitive: false),
];

final _sleepTimerPattern = RegExp(
  '^(?:please )?(?:(?:stop|turn off|sleep)(?: the)?(?: music| song| playing)?(?: in| after)|(?:set (?:a )?)?sleep timer(?: for| in| to)?)'
  r'\s+(\d{1,3})\s*(min|mins|minute|minutes|hour|hours|hr|hrs)$',
  caseSensitive: false,
);

/// Words around the useful part of a request, e.g. "the song that goes ...".
final _fillerPrefix = RegExp(
  r'^(?:(?:the|that|a)\s+)?song\s+(?:that\s+goes|which\s+goes|that\s+says|where\s+(?:he|she|they)\s+says?|called|named|like)\s+',
  caseSensitive: false,
);

/// Turns what the user said into an action. Anything that is not a command is
/// treated as a song name or remembered lyrics.
AssistantRequest parseAssistantRequest(String input) {
  final text = input
      .trim()
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAll(RegExp(r'[.!?।]+$'), '');

  final lower = text.toLowerCase();
  for (final MapEntry(key: action, value: phrases) in _controlPhrases.entries) {
    if (phrases.contains(lower)) return AssistantRequest(action);
  }

  final timer = _sleepTimerPattern.firstMatch(text);
  if (timer != null) {
    final amount = int.parse(timer.group(1)!);
    final duration = timer.group(2)!.toLowerCase().startsWith('h')
        ? Duration(hours: amount)
        : Duration(minutes: amount);
    if (duration > Duration.zero) {
      return AssistantRequest(AssistantAction.sleepTimer, '', duration);
    }
  }

  for (final pattern in _queuePatterns) {
    final match = pattern.firstMatch(text);
    if (match != null) {
      return AssistantRequest(AssistantAction.queue, _clean(match.group(1)!));
    }
  }
  for (final pattern in _playPatterns) {
    final match = pattern.firstMatch(text);
    if (match != null) {
      return _songOrMix(_clean(match.group(1)!));
    }
  }
  return _songOrMix(_clean(text));
}

AssistantRequest _songOrMix(String query) {
  for (final pattern in _mixPatterns) {
    final match = pattern.firstMatch(query);
    if (match != null) {
      return AssistantRequest(AssistantAction.mix, '${match.group(1)!} songs');
    }
  }
  return AssistantRequest(AssistantAction.play, query);
}

String _clean(String query) =>
    query.trim().replaceFirst(_fillerPrefix, '').trim();

/// Versions people rarely mean unless they ask for them.
final _alternateVersion = RegExp(
  r'\b(?:slowed|reverb|cover|karaoke|instrumental|remix|mashup|reaction|flashmob|dance|tutorial|lesson|8d|sped up|nightcore|jukebox|live)\b',
  caseSensitive: false,
);

/// Whether [song] is a cover, a karaoke track or something of that kind.
bool isAlternateVersion(Map song) =>
    _alternateVersion.hasMatch('${song['title']} ${song['artist']}');

typedef SongCandidate = ({String title, Duration? duration, bool isLive});

/// Orders search hits for [query], best first. Keeps the search engine's own
/// order apart from moving covers, remixes and non-song uploads down.
List<int> rankSongCandidates(String query, List<SongCandidate> candidates) {
  final wanted = query.toLowerCase();

  double penalty(SongCandidate candidate) {
    if (candidate.isLive) return 100;
    var total = 0.0;
    for (final match in _alternateVersion.allMatches(candidate.title)) {
      if (!wanted.contains(match.group(0)!.toLowerCase())) total += 4;
    }
    final seconds = candidate.duration?.inSeconds;
    if (seconds != null && (seconds < 60 || seconds > 600)) total += 8;
    return total;
  }

  final scores = [
    for (var i = 0; i < candidates.length; i++) i + penalty(candidates[i]),
  ];
  return List.generate(candidates.length, (i) => i)..sort((a, b) {
    final byScore = scores[a].compareTo(scores[b]);
    return byScore != 0 ? byScore : a.compareTo(b);
  });
}

Future<List<Video>> _search(String query) async =>
    (await ytClient.search.search(query).timeout(const Duration(seconds: 15)))
        .where((video) => !isFilteredOut({'title': video.title}))
        .toList();

SongCandidate _candidate(Video video) =>
    (title: video.title, duration: video.duration, isLive: video.isLive);

/// Finds songs for a name or a rough lyric line, best match first. Throws when
/// the search itself fails, so callers can tell that from "nothing found".
Future<List<Map<String, dynamic>>> findSongs(
  String query, {
  int limit = 6,
}) async {
  if (isWeb) return (await searchWebSongs(query)).take(limit).toList();
  final videos = await _search(query);
  final order = rankSongCandidates(query, videos.map(_candidate).toList());
  return [
    for (final index in order.take(limit)) returnSongLayout(0, videos[index]),
  ];
}

/// Whether a search hit is one song, rather than a jukebox, a short or a
/// live stream.
bool isSingleSong(SongCandidate candidate) {
  final seconds = candidate.duration?.inSeconds;
  return !candidate.isLive &&
      seconds != null &&
      seconds >= 90 &&
      seconds <= 480;
}

/// Songs for a mood, genre or artist. Two differently worded searches are
/// combined because long compilations take up many of the results.
Future<List<Map<String, dynamic>>> findMix(
  String query, {
  int limit = 25,
}) async {
  if (isWeb) return (await searchWebSongs(query)).take(limit).toList();
  final results = await Future.wait([
    _search(query),
    _search('$query official video'),
  ]);
  final seen = <String>{};
  final songs = [
    for (final video in results.expand((videos) => videos))
      if (isSingleSong(_candidate(video)))
        if (seen.add(video.id.toString())) returnSongLayout(0, video),
  ]..shuffle();
  return songs.take(limit).toList();
}

/// Single songs for [query] in the order YouTube returned them.
Future<List<Map<String, dynamic>>> findSingleSongs(String query) async {
  if (isWeb) return searchWebSongs(query);
  final videos = (await _search(query))
      .where((video) => isSingleSong(_candidate(video)))
      .toList();
  final order = rankSongCandidates(query, videos.map(_candidate).toList());
  return [for (final index in order) returnSongLayout(0, videos[index])];
}

/// Finds a mix for [query] and plays it. A plain mood is built around the
/// user's own taste. Returns how many songs were found.
Future<int> playMix(String query) async {
  final mood = Mood.fromRequest(query);
  final songs = mood == null
      ? await findMix(query)
      : (await loadMood(mood)).without(tasteFeedback.value).all;
  if (songs.isNotEmpty) _startPlaying(songs, mix: mood?.name ?? 'mix');
  return songs.length;
}

/// Plays songs picked from the user's own taste. Returns how many.
Future<int> playSurprise() async {
  final songs = (await loadSurprise()).without(tasteFeedback.value).all;
  if (songs.isNotEmpty) _startPlaying(songs, mix: 'mix');
  return songs.length;
}

/// Queues songs related to the current one. Returns how many, or null when
/// nothing is playing.
Future<int?> queueSimilarSongs() async {
  final id = audioHandler.mediaItem.value?.extras?['ytid']?.toString();
  if (id == null) return null;
  final songs = (await getSongsRelatedTo({'ytid': id})).whereType<Map>();
  for (final song in songs) {
    await audioHandler.queueAfterCurrent(song);
  }
  return songs.length;
}

// Not awaited: the player's future completes only when playback ends.
void _startPlaying(List<Map> songs, {required String mix}) => unawaited(
  audioHandler.addPlaylistToQueue(
    songs,
    replace: true,
    startIndex: 0,
    shuffle: false,
    mix: mix,
  ),
);
