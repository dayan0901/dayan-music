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
import 'package:musify/services/content_filter.dart';
import 'package:musify/services/spoken/spoken_word.dart';
import 'package:musify/utilities/formatter.dart';
import 'package:musify/utilities/platform_utils.dart';

/// Audiobooks from LibriVox, read by volunteers and kept by the Internet
/// Archive. The books are so old that they belong to everyone, so they are
/// free to listen to for good.
enum BookGenre {
  adventure('subject:adventure'),
  mystery('subject:(mystery OR detective)'),
  children('subject:(children OR "fairy tales")'),
  scienceFiction('subject:"science fiction"'),
  romance('subject:romance'),
  horror('subject:(horror OR ghost)'),
  wisdom('subject:(philosophy OR "self help" OR religion)'),
  history('subject:(history OR biography)'),
  humor('subject:humor'),
  poetry('subject:poetry');

  const BookGenre(this.query);

  final String query;
}

/// How the archive writes the languages of the app. Languages with only a
/// handful of books are left out.
const bookLanguages = {
  'en': '(eng OR English)',
  'de': '(ger OR deu OR German)',
  'es': '(spa OR Spanish)',
  'fr': '(fre OR fra OR French)',
  'it': '(ita OR Italian)',
  'nl': '(dut OR nld OR Dutch)',
  'pl': '(pol OR Polish)',
  'pt': '(por OR Portuguese)',
  'ru': '(rus OR Russian)',
  'zh': '(chi OR zho OR Chinese)',
  'ja': '(jpn OR Japanese)',
};

const _host = 'archive.org';
const _prefix = 'archive-';

/// The id of a chapter: the book and the file in it.
final _chapterId = RegExp(
  r'^archive-([A-Za-z0-9._-]{1,120})/([^/\x00-\x1f]{1,200}\.mp3)$',
);

bool isBookChapter(Object? id) => _chapterId.hasMatch('$id');

/// Where the audio of a chapter is. Null for anything else.
String? chapterAddress(String id) {
  final match = _chapterId.firstMatch(id);
  return match == null
      ? null
      : Uri.https(_host, '/download/${match[1]}/${match[2]}').toString();
}

/// The cover of a book, also from the id of one of its chapters.
String bookCover(String id) {
  final book = _chapterId.firstMatch(id)?.group(1) ?? id;
  // Browsers may read a picture of another website only from the downloads.
  return Uri.https(
    _host,
    isWeb ? '/download/$book/__ia_thumb.jpg' : '/services/img/$book',
  ).toString();
}

/// Reads "10:17:59", "65:06" and "3906.74".
int? readRuntime(Object? value) {
  final text = value?.toString().trim() ?? '';
  final parts = text.split(':');
  if (text.isEmpty || parts.length > 3) return null;
  var seconds = 0.0;
  for (final part in parts) {
    final number = double.tryParse(part);
    if (number == null || number < 0) return null;
    seconds = seconds * 60 + number;
  }
  return seconds.round();
}

String _text(Object? value) =>
    (value is List ? value.firstOrNull : value)?.toString().trim() ?? '';

/// Versions of the same book differ in who reads them.
final _version = RegExp(
  r'\s*[\[(](?:version|dramatic|librivox|abridged)[^\])]*[\])]\s*$',
  caseSensitive: false,
);

/// A book of the archive the way the app keeps things that are played.
/// Null for collections of covers and the like.
Map<String, dynamic>? bookFrom(Object? entry, {BookGenre? genre}) {
  if (entry is! Map) return null;
  final id = _text(entry['identifier']);
  final author = _text(entry['creator']);
  final title = _text(entry['title'])
      .replaceFirst(_version, '')
      .replaceFirst(RegExp(',? by ${RegExp.escape(author)}\$'), '');
  final seconds = readRuntime(entry['runtime']);
  if (!RegExp(r'^[A-Za-z0-9._-]{1,120}$').hasMatch(id) ||
      title.isEmpty ||
      author.isEmpty ||
      seconds == null ||
      seconds < 300 ||
      author.toLowerCase().contains('cover')) {
    return null;
  }
  final cover = bookCover(id);
  return {
    'bookId': id,
    'title': title,
    'artist': author,
    'image': cover,
    'lowResImage': cover,
    'highResImage': cover,
    'duration': seconds,
    'spoken': SpokenKind.book.name,
    if (genre != null) 'topic': genre.name,
  };
}

Future<dynamic> _get(Uri address) async {
  final response = await http.get(address).timeout(const Duration(seconds: 20));
  if (response.statusCode != 200) {
    throw http.ClientException('Archive: ${response.statusCode}', address);
  }
  return jsonDecode(utf8.decode(response.bodyBytes, allowMalformed: true));
}

Future<List<Map<String, dynamic>>> _find(
  String query, {
  String language = 'en',
  BookGenre? genre,
  int limit = 24,
}) async {
  final data = await _get(
    Uri.https(_host, '/advancedsearch.php', {
      'q':
          'collection:librivoxaudio AND $query AND '
          'language:${bookLanguages[language] ?? bookLanguages['en']}',
      'fl[]': 'identifier,title,creator,runtime',
      'sort[]': 'downloads desc',
      'rows': '${limit * 2}',
      'output': 'json',
    }),
  );
  final entries = data is Map && data['response'] is Map
      ? (data['response'] as Map)['docs']
      : null;
  // The most popular reading of each book is enough.
  final titles = <String>{};
  return [
    for (final entry in entries is List ? entries : const [])
      if (bookFrom(entry, genre: genre) case final book?)
        if (!isFilteredOut(book) &&
            titles.add('${book['title']}'.toLowerCase()))
          book,
  ].take(limit).toList();
}

Future<List<Map<String, dynamic>>> popularBooks({
  BookGenre? genre,
  String language = 'en',
}) =>
    _find(genre?.query ?? 'mediatype:audio', genre: genre, language: language);

/// Words without the signs that mean something to the archive.
String _plainWords(String text) =>
    text.replaceAll(RegExp(r'[^\p{L}\p{M}\p{N} ]', unicode: true), ' ').trim();

Future<List<Map<String, dynamic>>> booksBy(String author) async {
  final name = _plainWords(author);
  return name.isEmpty ? const [] : _find('creator:($name)');
}

Future<List<Map<String, dynamic>>> searchBooks(String words) async {
  final plain = _plainWords(words);
  if (plain.isEmpty) return const [];
  final data = await _get(
    Uri.https(_host, '/advancedsearch.php', {
      'q':
          'collection:librivoxaudio AND '
          '(title:($plain) OR creator:($plain) OR subject:($plain))',
      'fl[]': 'identifier,title,creator,runtime',
      'sort[]': 'downloads desc',
      'rows': '50',
      'output': 'json',
    }),
  );
  final entries = data is Map && data['response'] is Map
      ? (data['response'] as Map)['docs']
      : null;
  return [
    for (final entry in entries is List ? entries : const [])
      if (bookFrom(entry) case final book?)
        if (!isFilteredOut(book)) book,
  ].take(40).toList();
}

/// A book with everything that is needed to listen to it.
typedef OpenBook = ({
  List<Map<String, dynamic>> chapters,
  String description,
  String cover,
});

/// The chapters of [book], in order.
Future<OpenBook> openBook(Map book) async {
  final id = '${book['bookId']}';
  return readBook(book, await _get(Uri.https(_host, '/metadata/$id')));
}

/// [openBook] without the network.
OpenBook readBook(Map book, Object? data) {
  final id = '${book['bookId']}';
  final files = [
    if (data is Map && data['files'] is List)
      for (final file in data['files'] as List)
        if (file is Map) file,
  ];
  List<Map> ofFormat(String format) => [
    for (final file in files)
      if (file['format'] == format &&
          '${file['name']}'.toLowerCase().endsWith('.mp3'))
        file,
  ]..sort((a, b) => '${a['name']}'.compareTo('${b['name']}'));

  // The small files are made for speech and need little data.
  var parts = ofFormat('64Kbps MP3');
  if (parts.isEmpty) parts = ofFormat('128Kbps MP3');
  if (parts.isEmpty) parts = ofFormat('VBR MP3');
  parts = [
    for (final part in parts)
      if (isBookChapter('$_prefix$id/${part['name']}')) part,
  ];

  final picture = files
      .where((file) => file['format'] == 'JPEG')
      .map((file) => '${file['name']}')
      .firstOrNull;
  final cover = picture == null
      ? bookCover(id)
      : Uri.https(_host, '/download/$id/$picture').toString();
  final description = data is Map && data['metadata'] is Map
      ? _plainDescription(_text((data['metadata'] as Map)['description']))
      : '';

  return (
    cover: cover,
    description: description,
    chapters: [
      for (final (index, part) in parts.indexed)
        {
          'id': index,
          'ytid': '$_prefix$id/${part['name']}',
          'title': _chapterTitle(part, index),
          'artist': '${book['artist']}',
          'album': '${book['title']}',
          'image': cover,
          'lowResImage': bookCover(id),
          'highResImage': cover,
          'duration': readRuntime(part['length']),
          'isLive': false,
          'spoken': SpokenKind.book.name,
          'bookId': id,
          'bookTitle': '${book['title']}',
          'chapter': index,
          'chapters': parts.length,
          'bookSeconds': ?book['duration'],
          'topic': ?book['topic'],
        },
    ],
  );
}

String _chapterTitle(Map file, int index) {
  final title = _text(file['title'])
      // "01 - A Scandal in Bohemia"
      .replaceFirst(RegExp(r'^\d+\s*[-–.:]\s*'), '')
      .trim();
  return title.isEmpty ? '${index + 1}' : title;
}

/// Descriptions come with links and other marks of web pages.
String _plainDescription(String html) => html
    .replaceAll(RegExp(r'<br\s*/?>|</p>', caseSensitive: false), '\n')
    .replaceAll(RegExp('<[^>]*>'), '')
    .replaceAll('&amp;', '&')
    .replaceAll('&quot;', '"')
    .replaceAll('&#39;', "'")
    .replaceAll('&nbsp;', ' ')
    .replaceAll(RegExp(r'\n{3,}'), '\n\n')
    .trim();

/// The book a chapter belongs to, for the page of the book.
Map<String, dynamic> bookOfChapter(Map chapter) => {
  'bookId': chapter['bookId'],
  'title': chapter['bookTitle'],
  'artist': chapter['artist'],
  'image': chapter['image'] ?? bookCover('${chapter['bookId']}'),
  'lowResImage': bookCover('${chapter['bookId']}'),
  'highResImage': chapter['highResImage'] ?? bookCover('${chapter['bookId']}'),
  if (chapter['bookSeconds'] is int) 'duration': chapter['bookSeconds'],
  'spoken': SpokenKind.book.name,
  'topic': ?chapter['topic'],
};

/// How long something takes, in a form for cards: "10 h 17 min".
String spokenLength(int? seconds) {
  if (seconds == null || seconds <= 0) return '';
  if (seconds < 60) return formatDuration(seconds);
  final minutes = (seconds / 60).round();
  final hours = minutes ~/ 60;
  return hours == 0
      ? '$minutes min'
      : minutes % 60 == 0
      ? '$hours h'
      : '$hours h ${minutes % 60} min';
}
