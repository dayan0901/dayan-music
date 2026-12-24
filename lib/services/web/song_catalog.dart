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

import 'dart:convert';
import 'dart:math';

import 'package:musify/utilities/formatter.dart';

/// The songs, artists, albums and playlists the app knows by itself.
///
/// YouTube answers searches from phones but not from other websites, so the
/// browser version brings its own list and only plays through YouTube.
class SongCatalog {
  SongCatalog._(this._songs, this._artists, this._lists, this._related);

  /// See `tool/web/make_catalog.py`, which writes this.
  factory SongCatalog.fromJson(String text) {
    final data = jsonDecode(text) as Map<String, dynamic>;
    final names = List<String>.from(data['names'] as List);
    final songs = <_Song>[];
    for (final line in const LineSplitter().convert(data['songs'] as String)) {
      final part = line.split('\t');
      if (part.length < 5) continue;
      songs.add(
        _Song(
          id: part[0],
          title: part[1],
          artist: names[int.parse(part[2], radix: 36)],
          seconds: int.parse(part[3], radix: 36),
          popularity: int.parse(part[4][0]),
          isExplicit: part[4].length > 1,
        ),
      );
    }
    List<int> indexes(Object? text) => [
      for (final part in '$text'.split(' '))
        if (part.isNotEmpty) int.parse(part, radix: 36),
    ];
    return SongCatalog._(
      songs,
      [
        for (final artist in data['artists'] as List)
          CatalogArtist(
            id: artist[0] as String,
            name: artist[1] as String,
            image: artist[2] as String,
            related: indexes(artist[3]),
          ),
      ],
      [
        for (final list in data['lists'] as List)
          CatalogList(
            id: list[0] as String,
            kind: list[1] as String,
            title: list[2] as String,
            image: list[3] as String,
            year: list[4] as String,
            artist: list[5] as int,
            songs: indexes(list[6]),
          ),
      ],
      {
        for (final entry in (data['related'] as Map).entries)
          int.parse(entry.key as String, radix: 36): indexes(entry.value),
      },
    );
  }

  final List<_Song> _songs;
  final List<CatalogArtist> _artists;
  final List<CatalogList> _lists;
  final Map<int, List<int>> _related;

  late final Map<String, int> _byId = {
    for (final (index, song) in _songs.indexed) song.id: index,
  };
  late final Map<String, CatalogList> _listsById = {
    for (final list in _lists) list.id: list,
  };

  int get length => _songs.length;

  /// Does the slow part of the first search ahead of time, in small steps so
  /// that nothing on the screen stutters.
  Future<void> warmUp() async {
    for (var i = 0; i < _songs.length; i += 1500) {
      for (final song in _songs.skip(i).take(1500)) {
        song.searchText;
      }
      await Future<void>.delayed(const Duration(milliseconds: 8));
    }
    _artistsByName;
    _byId;
  }

  /// The song as the rest of the app knows it.
  Map<String, dynamic> _layout(int index, {int position = 0, String? image}) {
    final song = _songs[index];
    return {
      ...songLayoutFrom(
        index: position,
        id: song.id,
        videoTitle: song.title,
        author: song.artist,
        duration: song.seconds > 0 ? Duration(seconds: song.seconds) : null,
        playlistImage: image,
      ),
      // The title is clean already, and may hold a dash of its own.
      'title': song.title,
      'artist': song.artist,
      if (song.isExplicit) 'isExplicit': true,
    };
  }

  Map<String, dynamic>? song(String id) {
    final index = _byId[id];
    return index == null ? null : _layout(index);
  }

  // Words that say what is wanted rather than what it is called.
  static const _filler = {
    'song', 'songs', 'music', 'official', 'video', 'audio', 'lyrics', 'lyric',
    'by', 'the', 'full', 'hd', 'mp3', 'play', 'of', 'best', 'top', 'new',
    'latest', 'hits', 'hit', 'album', 'albums', 'playlist', 'mix', 'a', 'and',
    'ka', 'ki', 'ke', 'gana', 'gane', 'gaana', 'gaane', //
  };

  /// Songs for [query], best match first.
  List<Map<String, dynamic>> search(String query, {int limit = 40}) => [
    for (final index in _find(query).take(limit)) _layout(index),
  ];

  List<int> _find(String query) {
    final words = _wordsOf(query);
    if (words.isEmpty) return const [];
    final main = words.where((word) => !_filler.contains(word)).toList();
    final phrase = main.join(' ');
    final matches = _match(words);

    // "sad songs" and "qawwali" ask for a kind of music, unless they are the
    // name of someone or something well known.
    final isName =
        _artistsByName.containsKey(phrase) ||
        matches.take(3).any((index) {
          final song = _songs[index];
          return song.popularity > 4 && song.plainTitle == words.join(' ');
        });
    if (!isName && main.isNotEmpty) {
      final byArtist = _artistInMood(main);
      if (byArtist.isNotEmpty) return byArtist;
      final mixes = _listsFor(words, where: (list) => list.kind == 'q');
      if (mixes.isNotEmpty) {
        return {
          ..._takeTurns([for (final mix in mixes.take(6)) mix.songs]),
          ...matches,
        }.toList();
      }
    }

    final results = <int>{...matches};
    if (main.isNotEmpty && main.length < words.length && results.length < 8) {
      results.addAll(_match(main));
    }
    // "sad hindi songs" is not a title, but a list has that name.
    if (results.length < 8 || main.length < words.length) {
      final lists = _listsFor(words);
      results.addAll(_takeTurns([for (final list in lists) list.songs]));
    }
    if (results.isEmpty) {
      for (final isStrict in const [false, true]) {
        final corrected = [
          for (final word in main) ?_closestWord(word, isStrict: isStrict),
        ];
        if (corrected.isNotEmpty) results.addAll(_match(corrected));
        if (results.isNotEmpty) break;
      }
    }
    // Rather some of the words than nothing at all.
    if (results.isEmpty && main.length > 2) {
      final counted = <int, int>{};
      for (final word in main.where((word) => word.length > 2)) {
        for (final index in _match([word])) {
          counted[index] = (counted[index] ?? 0) + 1;
        }
      }
      final needed = (main.length * 0.6).ceil();
      results.addAll(
        (counted.entries.where((e) => e.value >= needed).toList()
              ..sort((a, b) => b.value.compareTo(a.value)))
            .map((e) => e.key),
      );
    }
    return results.toList();
  }

  /// Songs of an artist that fit the rest of the [words], such as "arijit
  /// singh sad songs", followed by the artist's other songs.
  List<int> _artistInMood(List<String> words) {
    for (var length = words.length - 1; length > 0; length--) {
      for (final (name, rest) in [
        (words.take(length), words.skip(length)),
        (words.skip(words.length - length), words.take(words.length - length)),
      ]) {
        final own = _songsByArtist[name.join(' ')];
        if (own == null || own.length < 4) continue;
        final moods = _listsFor(
          rest.toList(),
          where: (list) => list.kind == 'q',
        );
        if (moods.isEmpty) continue;
        final fitting = {for (final mood in moods) ...mood.songs};
        return {...own.where(fitting.contains), ...own}.toList();
      }
    }
    return const [];
  }

  List<int> _match(List<String> words) {
    final phrase = words.join(' ');
    final scored = <(int, double)>[];
    for (final (index, song) in _songs.indexed) {
      final text = song.searchText;
      var score = 0.0;
      for (final word in words) {
        final at = text.indexOf(' $word');
        if (at < 0) {
          score = -1;
          break;
        }
        final end = at + word.length + 1;
        // Whole words count more than the start of a longer one.
        score += end == text.length || text[end] == ' ' ? 3 : 1;
      }
      if (score < 0) continue;
      final title = song.plainTitle;
      if (title == phrase) {
        score += 12;
      } else if (title.startsWith('$phrase ')) {
        score += 6;
      }
      if (song.plainArtist == phrase) score += 8;
      score += song.popularity * 1.2;
      scored.add((index, score));
    }
    scored.sort((a, b) {
      final byScore = b.$2.compareTo(a.$2);
      return byScore != 0 ? byScore : a.$1.compareTo(b.$1);
    });
    // The same recording is often there as a single and on an album.
    final seen = <String>{};
    return [
      for (final (index, _) in scored)
        if (seen.add(
          '${_songs[index].plainTitle}|${_songs[index].firstArtist}',
        ))
          index,
    ];
  }

  late final Map<String, int> _vocabulary = () {
    final counts = <String, int>{};
    for (final song in _songs) {
      for (final word in song.searchText.split(' ')) {
        if (word.length > 2) counts[word] = (counts[word] ?? 0) + 1;
      }
    }
    return counts;
  }();

  /// A word of the catalogue for one that was mistyped.
  /// With [isStrict] a word that is rare here is taken for a mistake too.
  String? _closestWord(String word, {bool isStrict = false}) {
    final count = _vocabulary[word] ?? 0;
    if (word.length < 4 || count > (isStrict ? 20 : 0)) return word;
    final allowed = word.length > 6 ? 2 : 1;
    String? best;
    var bestScore = 0.0;
    for (final MapEntry(key: known, value: count) in _vocabulary.entries) {
      if (known == word || (known.length - word.length).abs() > allowed) {
        continue;
      }
      final distance = _distance(word, known, allowed);
      if (distance > allowed) continue;
      final score =
          log(count + 1) / (distance * distance) +
          (known.codeUnitAt(0) == word.codeUnitAt(0) ? 1 : 0);
      if (score > bestScore) {
        bestScore = score;
        best = known;
      }
    }
    return best;
  }

  static int _distance(String a, String b, int most) {
    var last = List.generate(b.length + 1, (i) => i);
    for (var i = 1; i <= a.length; i++) {
      final row = List.filled(b.length + 1, i);
      var least = i;
      for (var j = 1; j <= b.length; j++) {
        final isSame = a.codeUnitAt(i - 1) == b.codeUnitAt(j - 1);
        row[j] = min(
          min(row[j - 1], last[j]) + 1,
          last[j - 1] + (isSame ? 0 : 1),
        );
        least = min(least, row[j]);
      }
      if (least > most) return most + 1;
      last = row;
    }
    return last.last;
  }

  /// Lists whose name holds the words that matter, best match first.
  List<CatalogList> _listsFor(
    List<String> words, {
    bool Function(CatalogList)? where,
  }) {
    const empty = {'song', 'songs', 'music', 'the', 'a', 'and', 'of', 'mix'};
    final wanted = words.where((word) => !empty.contains(word)).toSet();
    if (wanted.isEmpty) return const [];
    final scored = <(CatalogList, double)>[];
    for (final list in _lists) {
      if (where != null && !where(list)) continue;
      if (where == null && list.isAlbum) continue;
      final own = list.words;
      final hits = wanted.where(own.contains).length;
      if (hits < wanted.length) continue;
      scored.add((list, hits / max(1, own.length)));
    }
    scored.sort((a, b) => b.$2.compareTo(a.$2));
    return [for (final (list, _) in scored.take(20)) list];
  }

  static List<int> _takeTurns(List<List<int>> lists) {
    final result = <int>{};
    final most = lists.fold(0, (most, list) => max(most, list.length));
    for (var i = 0; i < most; i++) {
      for (final list in lists) {
        if (i < list.length) result.add(list[i]);
      }
    }
    return result.toList();
  }

  /// What the user may be typing.
  List<String> suggest(String text, {int limit = 8}) {
    final words = _wordsOf(text);
    if (words.isEmpty) return const [];
    final phrase = words.join(' ');
    final results = <String>{
      for (final artist in _artists)
        if (artist.plainName.startsWith(phrase) ||
            artist.plainName.contains(' $phrase'))
          artist.name.toLowerCase(),
    };
    for (final index in _find(text).take(24)) {
      final song = _songs[index];
      results.add('${song.title} ${song.firstArtist}'.toLowerCase());
    }
    return results.take(limit).toList();
  }

  /// Songs that go well with [id]. Null when the song is not known here.
  List<Map<String, dynamic>> related(String id, {int limit = 40}) {
    final index = _byId[id];
    if (index == null) return const [];
    final scores = <int, double>{};
    void add(Iterable<int> songs, double weight) {
      for (final (rank, song) in songs.indexed) {
        scores[song] = (scores[song] ?? 0) + weight / (1 + rank * 0.06);
      }
    }

    if (_related[index] case final own?) add(own, 3);
    for (final entry in _related.entries) {
      if (entry.value.contains(index)) add([entry.key, ...entry.value], 0.8);
    }
    for (final list in _lists) {
      if (!list.isAlbum && list.songs.contains(index)) {
        add(list.songs.take(60), 8 / (8 + list.songs.length));
      }
    }
    final own = _songs[index];
    if (scores.length < 12) {
      final byArtist = _byArtist(own.firstArtist);
      add(byArtist.take(25), 0.5);
      final artist = _artistNamed(own.firstArtist);
      for (final other in artist?.related.take(6) ?? const <int>[]) {
        add(_byArtist(_artists[other].plainName).take(6), 0.4);
      }
    }
    scores.remove(index);
    // Another upload of the same song is no recommendation.
    scores.removeWhere((song, _) => _songs[song].isSameAs(own));
    final sorted = scores.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return [for (final entry in sorted.take(limit)) _layout(entry.key)];
  }

  /// Another upload of the same song, for when this one may not be played.
  String? otherVersion(String title, String artist, Set<String> excluded) {
    final plainTitle = plain(title);
    final plainArtist = plain(artist);
    for (final song in _songs) {
      if (!excluded.contains(song.id) &&
          song.plainTitle == plainTitle &&
          (plainArtist.contains(song.firstArtist) ||
              song.plainArtist.contains(plainArtist))) {
        return song.id;
      }
    }
    return null;
  }

  late final Map<String, List<int>> _songsByArtist = () {
    final result = <String, List<int>>{};
    for (final (index, song) in _songs.indexed) {
      for (final name in song.artistNames) {
        (result[name] ??= []).add(index);
      }
    }
    for (final list in result.values) {
      list.sort((a, b) {
        final byFame = _songs[b].popularity.compareTo(_songs[a].popularity);
        return byFame != 0 ? byFame : a.compareTo(b);
      });
    }
    return result;
  }();

  List<int> _byArtist(String name) => _songsByArtist[plain(name)] ?? const [];

  late final Map<String, int> _artistsByName = {
    for (final (index, artist) in _artists.indexed) artist.plainName: index,
  };

  CatalogArtist? _artistNamed(String name) {
    final index = _artistsByName[plain(name)];
    return index == null ? null : _artists[index];
  }

  List<Map<String, dynamic>> searchArtists(String query, {int limit = 5}) {
    var words = _wordsOf(query);
    final main = words.where((word) => !_filler.contains(word)).toList();
    if (main.isNotEmpty) words = main;
    if (words.isEmpty) return const [];

    List<CatalogArtist> match(List<String> words) {
      final phrase = words.join(' ');
      final found =
          [
            for (final artist in _artists)
              if (words.every(
                (word) => ' ${artist.plainName}'.contains(' $word'),
              ))
                artist,
          ]..sort((a, b) {
            int rank(CatalogArtist artist) => artist.plainName == phrase
                ? 0
                : artist.plainName.startsWith(phrase)
                ? 1
                : 2;
            final byRank = rank(a).compareTo(rank(b));
            if (byRank != 0) return byRank;
            return _byArtist(b.name).length.compareTo(_byArtist(a.name).length);
          });
      return found;
    }

    var found = match(words);
    if (found.isEmpty) {
      final phrase = words.join(' ');
      final allowed = phrase.length > 6 ? 2 : 1;
      found = phrase.length < 4
          ? const []
          : [
              for (final artist in _artists)
                if (_distance(
                      phrase,
                      artist.plainName.replaceFirst(RegExp('^the '), ''),
                      allowed,
                    ) <=
                    allowed)
                  artist,
            ];
    }
    // The singer of a song that was searched for.
    if (found.isEmpty) {
      final names = <String>{
        for (final index in _find(query).take(3)) _songs[index].firstArtist,
      };
      found = [for (final name in names) ?_artistNamed(name)];
    }
    return [for (final artist in found.take(limit)) _artistLayout(artist)];
  }

  Map<String, dynamic> _artistLayout(CatalogArtist artist) => {
    'ytid': artist.id,
    'title': artist.name,
    'image': artist.image,
    'source': 'youtube-artist',
    'isArtist': true,
    'isVerifiedArtist': true,
  };

  /// The page of an artist, looked up by id or name.
  Map<String, dynamic>? artistPage(String lookup, {String? name}) {
    CatalogArtist? artist;
    for (final candidate in _artists) {
      if (candidate.id == lookup) artist = candidate;
    }
    artist ??= _artistNamed(name ?? '') ?? _artistNamed(lookup);
    // "Atif Aslam & Shreya Ghoshal" leads to the first of them.
    for (final part in [name, lookup].nonNulls.expand(splitNames)) {
      artist ??= _artistNamed(part);
    }
    if (artist == null) {
      // Someone without a page of their own can still have songs here.
      for (final part in [name, lookup].nonNulls) {
        for (final single in [part, ...splitNames(part)]) {
          final songs = _byArtist(single);
          if (songs.isEmpty) continue;
          return {
            'ytid': 'name:${plain(single)}',
            'title': part,
            'image': _cover(_songs[songs.first].id),
            'source': 'youtube-artist',
            'isArtist': true,
            'isVerifiedArtist': true,
            'topSongs': [
              for (final song in songs.take(20))
                {'song': _layout(song), 'playCount': null},
            ],
            'releases': <Map<String, dynamic>>[],
            'relatedArtists': <Map<String, dynamic>>[],
          };
        }
      }
      return null;
    }
    final index = _artists.indexOf(artist);
    return {
      ..._artistLayout(artist),
      'topSongs': [
        for (final song in _byArtist(artist.name).take(20))
          {'song': _layout(song), 'playCount': null},
      ],
      'releases': [
        for (final list in _lists)
          if (list.isAlbum && list.artist == index) _listLayout(list),
      ],
      'relatedArtists': [
        for (final other in artist.related) _artistLayout(_artists[other]),
      ],
    };
  }

  /// Every known song of an artist whose page was loaded with [artistPage].
  List<Map<String, dynamic>> songsOf(String name) => [
    for (final (position, song) in _byArtist(name).indexed)
      _layout(song, position: position),
  ];

  Map<String, dynamic> _listLayout(CatalogList list) => {
    'ytid': list.id,
    'title': list.title,
    'image': list.image.isNotEmpty
        ? list.image
        : list.songs.isEmpty
        ? null
        : _cover(_songs[list.songs.first].id),
    'source': list.isAlbum ? 'youtube-album' : 'youtube',
    'isAlbum': list.isAlbum,
    if (list.isAlbum) ...{
      'year': int.tryParse(list.year),
      'releaseType': list.songs.length == 1
          ? 'single'
          : list.songs.length < 6
          ? 'ep'
          : 'album',
      if (list.artist >= 0) ...{
        'artist': _artists[list.artist].name,
        'artistId': _artists[list.artist].id,
      },
    },
    'list': <Map<String, dynamic>>[],
  };

  List<Map<String, dynamic>> searchLists(
    String query, {
    required bool albums,
    int limit = 15,
  }) {
    final words = _wordsOf(query);
    final name = words.where((word) => !_filler.contains(word)).join(' ');
    final artist = _artistsByName[name];
    return [
      for (final list in {
        if (albums && artist != null)
          for (final list in _lists)
            if (list.artist == artist && list.songs.length > 1) list,
        ..._listsFor(
          words,
          where: (list) => list.isAlbum == albums && list.songs.length > 1,
        ),
      }.take(limit))
        _listLayout(list),
    ];
  }

  /// A playlist or album with its songs, or null when it is not known.
  Map<String, dynamic>? listWithSongs(String id) {
    final list = _listsById[id];
    if (list == null) return null;
    final image = list.isAlbum && list.image.isNotEmpty ? list.image : null;
    return {
      ..._listLayout(list),
      'list': [
        for (final (position, song) in list.songs.indexed)
          _layout(song, position: position, image: image),
      ],
    };
  }

  static List<String> _wordsOf(String text) =>
      plain(text).split(' ').where((word) => word.isNotEmpty).toList();
}

class CatalogArtist {
  CatalogArtist({
    required this.id,
    required this.name,
    required this.image,
    required this.related,
  });

  final String id;
  final String name;
  final String image;
  final List<int> related;
  late final String plainName = plain(name);
}

class CatalogList {
  CatalogList({
    required this.id,
    required this.kind,
    required this.title,
    required this.image,
    required this.year,
    required this.artist,
    required this.songs,
  });

  final String id;
  final String kind;
  final String title;
  final String image;
  final String year;

  /// Index of the artist an album belongs to, or -1.
  final int artist;
  final List<int> songs;

  bool get isAlbum => kind == 'a';
  late final Set<String> words = plain(title).split(' ').toSet();
}

class _Song {
  _Song({
    required this.id,
    required this.title,
    required this.artist,
    required this.seconds,
    required this.popularity,
    required this.isExplicit,
  });

  final String id;
  final String title;
  final String artist;
  final int seconds;
  final int popularity;
  final bool isExplicit;

  late final String plainTitle = plain(title);
  late final String plainArtist = plain(artist);
  late final String searchText = ' $plainTitle $plainArtist';
  late final List<String> artistNames = [
    plainArtist,
    for (final name in splitNames(artist))
      if (plain(name) case final single when single != plainArtist) single,
  ];
  String get firstArtist =>
      artistNames.length > 1 ? artistNames[1] : plainArtist;

  bool isSameAs(_Song other) =>
      plainTitle == other.plainTitle && firstArtist == other.firstArtist;
}

String _cover(String id) => '${coversOf(id)}/hqdefault.jpg';

final _separator = RegExp(
  r'\s*(?:,|&|\bfeat\.?\b|\bft\.?\b|\bx\b)\s+',
  caseSensitive: false,
);

List<String> splitNames(String artists) =>
    artists.split(_separator).where((name) => name.trim().isNotEmpty).toList();

const _accented = {
  'àáâãäåāăą': 'a', 'çćč': 'c', 'ďđ': 'd', 'èéêëēėęě': 'e', 'ğ': 'g',
  'ìíîïīı': 'i', 'ł': 'l', 'ñńň': 'n', 'òóôõöøō': 'o', 'ř': 'r',
  'śšş': 's', 'ťţ': 't', 'ùúûüūů': 'u', 'ýÿ': 'y', 'žźż': 'z', r'$': 's', //
};
final _plainLetters = {
  for (final MapEntry(key: letters, value: letter) in _accented.entries)
    for (final code in letters.codeUnits) code: letter.codeUnitAt(0),
};
final _anyLetter = RegExp(r'[\p{L}\p{N}\p{M}]', unicode: true);

/// [text] in small letters without accents and signs, words by single spaces.
String plain(String text) {
  final result = StringBuffer();
  var hasSpace = true;
  for (final code in text.toLowerCase().codeUnits) {
    if (code >= 97 && code <= 122 || code >= 48 && code <= 57) {
      result.writeCharCode(code);
      hasSpace = false;
    } else if (_plainLetters[code] case final letter?) {
      result.writeCharCode(letter);
      hasSpace = false;
    } else if (code == 39 || code == 0x2019 || code == 46) {
      // Nothing: "don't" and "a.r." stay one word.
      continue;
    } else if (code > 127 && _anyLetter.hasMatch(String.fromCharCode(code))) {
      result.writeCharCode(code);
      hasSpace = false;
    } else if (!hasSpace) {
      result.write(' ');
      hasSpace = true;
    }
  }
  final value = result.toString();
  return hasSpace && value.isNotEmpty
      ? value.substring(0, value.length - 1)
      : value;
}
