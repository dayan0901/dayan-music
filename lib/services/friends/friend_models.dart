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

import 'package:flutter/foundation.dart';
import 'package:musify/services/friends/friend_files.dart';
import 'package:musify/services/spoken/archive_books.dart';
import 'package:musify/utilities/formatter.dart';

enum MessageKind { text, song, playlist, photo, voice }

/// One entry of a chat.
@immutable
class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.isMine,
    required this.kind,
    required this.sentAt,
    this.text = '',
    this.songs = const [],
    this.file,
    this.isDelivered = false,
    this.lastTry,
  });

  static ChatMessage? fromMap(dynamic map) {
    if (map is! Map) return null;
    final kind = MessageKind.values.asNameMap()[map['kind']];
    final sentAt = map['sentAt'];
    if (kind == null || map['id'] is! String || sentAt is! int) return null;
    final songs = map['songs'];
    final file = FriendFile.fromMap(map['file']);
    final isFile = kind == MessageKind.photo || kind == MessageKind.voice;
    if (isFile &&
        (file == null || !FriendFileStore.isSafe(map['id'] as String))) {
      return null;
    }
    return ChatMessage(
      id: map['id'] as String,
      isMine: map['isMine'] == true,
      kind: kind,
      sentAt: DateTime.fromMillisecondsSinceEpoch(sentAt),
      text: map['text']?.toString() ?? '',
      songs: songs is List
          ? songs.whereType<Map>().map(expandSong).nonNulls.toList()
          : const [],
      file: isFile ? file : null,
      isDelivered: map['isDelivered'] == true,
      lastTry: map['lastTry'] is int
          ? DateTime.fromMillisecondsSinceEpoch(map['lastTry'] as int)
          : null,
    );
  }

  final String id;
  final bool isMine;
  final MessageKind kind;
  final DateTime sentAt;

  /// The message, or the name of a playlist.
  final String text;
  final List<Map> songs;

  /// Set for photos and voice messages.
  final FriendFile? file;

  bool get isPhoto => kind == MessageKind.photo;

  /// Whether the friend's phone confirmed it.
  final bool isDelivered;
  final DateTime? lastTry;

  ChatMessage copyWith({
    bool? isDelivered,
    DateTime? lastTry,
    FriendFile? file,
  }) => ChatMessage(
    id: id,
    isMine: isMine,
    kind: kind,
    sentAt: sentAt,
    text: text,
    songs: songs,
    file: file ?? this.file,
    isDelivered: isDelivered ?? this.isDelivered,
    lastTry: lastTry ?? this.lastTry,
  );

  Map<String, dynamic> toMap() => {
    'id': id,
    'isMine': isMine,
    'kind': kind.name,
    'sentAt': sentAt.millisecondsSinceEpoch,
    'text': text,
    'songs': songs.map(compactSong).toList(),
    'file': file?.toMap(),
    'isDelivered': isDelivered,
    'lastTry': lastTry?.millisecondsSinceEpoch,
  };
}

/// Only what is needed to find a song again. Files and play counts stay here.
Map<String, dynamic> compactSong(Map song) => {
  'y': song['ytid'],
  't': song['title'],
  'a': song['artist'],
  if (song['duration'] is int) 'd': song['duration'],
  if (song['spoken'] is String) 's': song['spoken'],
};

final _videoId = RegExp(r'^[\w-]{11}$');

/// Rebuilds a song from [compactSong]. Returns null for anything that is not
/// a YouTube song, as this comes from outside.
Map<String, dynamic>? expandSong(Map compact) {
  final id = compact['y']?.toString() ?? '';
  final isChapter = isBookChapter(id);
  if (!isChapter && !_videoId.hasMatch(id)) return null;
  String text(String key) {
    final value = compact[key]?.toString() ?? '';
    return value.length > 200 ? value.substring(0, 200) : value;
  }

  if (isChapter) {
    final cover = bookCover(id);
    return {
      'id': 0,
      'ytid': id,
      'title': text('t'),
      'artist': text('a'),
      'image': cover,
      'lowResImage': cover,
      'highResImage': cover,
      if (compact['d'] is int) 'duration': compact['d'],
      'isLive': false,
      'spoken': 'book',
    };
  }
  final images = coversOf(id);
  return {
    'id': 0,
    'ytid': id,
    'title': text('t'),
    'artist': text('a'),
    'image': '$images/sddefault.jpg',
    'lowResImage': '$images/default.jpg',
    'highResImage': '$images/maxresdefault.jpg',
    if (compact['d'] is int) 'duration': compact['d'],
    'isLive': false,
    if (compact['s'] == 'podcast' || compact['s'] == 'book')
      'spoken': compact['s'],
  };
}

/// Someone the user chats with.
@immutable
class Friend {
  const Friend({
    required this.id,
    required this.name,
    required this.secret,
    this.messages = const [],
    this.unread = 0,
    this.picture,
    this.cardVersion,
    this.cardTries = 0,
  });

  static Friend? fromMap(dynamic map) {
    if (map is! Map || map['id'] is! String || map['secret'] is! String) {
      return null;
    }
    final messages = map['messages'];
    return Friend(
      id: map['id'] as String,
      name: map['name']?.toString() ?? '',
      secret: map['secret'] as String,
      messages: messages is List
          ? messages.map(ChatMessage.fromMap).nonNulls.toList()
          : const [],
      unread: map['unread'] is int ? map['unread'] as int : 0,
      picture: readPicture(map['picture']),
      cardVersion: map['cardVersion'] as String?,
      cardTries: map['cardTries'] is int ? map['cardTries'] as int : 0,
    );
  }

  final String id;
  final String name;

  /// Known to both phones only. Never leaves this one.
  final String secret;

  /// Oldest first.
  final List<ChatMessage> messages;
  final int unread;

  /// The small picture the friend chose for themselves.
  final Uint8List? picture;

  /// Which name and picture of the user this friend was told, and how often
  /// it was tried. [cardArrived] once their phone has them.
  final String? cardVersion;
  final int cardTries;
  static const cardArrived = 99;

  Friend copyWith({
    List<ChatMessage>? messages,
    int? unread,
    String? cardVersion,
    int? cardTries,
  }) => Friend(
    id: id,
    name: name,
    secret: secret,
    messages: messages ?? this.messages,
    unread: unread ?? this.unread,
    picture: picture,
    cardVersion: cardVersion ?? this.cardVersion,
    cardTries: cardTries ?? this.cardTries,
  );

  Friend withCard(String name, Uint8List? picture) => Friend(
    id: id,
    name: name.isEmpty ? this.name : name,
    secret: secret,
    messages: messages,
    unread: unread,
    picture: picture,
    cardVersion: cardVersion,
    cardTries: cardTries,
  );

  Map<String, dynamic> toMap() => {
    'id': id,
    'name': name,
    'secret': secret,
    'messages': [for (final message in messages) message.toMap()],
    'unread': unread,
    if (picture != null) 'picture': base64Encode(picture!),
    if (cardVersion != null) 'cardVersion': cardVersion,
    if (cardTries > 0) 'cardTries': cardTries,
  };
}

/// Largest small picture that is sent to friends or accepted from them.
const maxCardPictureBytes = 24 * 1024;

/// A small JPEG or PNG picture from outside, or null for anything else.
Uint8List? readPicture(dynamic text) {
  if (text is! String || text.length > maxCardPictureBytes * 4 ~/ 3 + 4) {
    return null;
  }
  try {
    final bytes = base64Decode(text);
    final isPicture =
        bytes.length > 100 &&
        ((bytes[0] == 0xff && bytes[1] == 0xd8) ||
            (bytes[0] == 0x89 && bytes[1] == 0x50));
    return isPicture ? bytes : null;
  } on FormatException {
    return null;
  }
}
