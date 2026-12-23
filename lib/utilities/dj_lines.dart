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

import 'dart:math';

/// What the DJ knows about the song that is starting.
class DjFacts {
  const DjFacts({
    required this.name,
    required this.now,
    this.playCount = 0,
    this.isLiked = false,
    this.lastPlayed,
    this.previousArtist,
    this.artist,
    this.isFirst = false,
  });

  /// Title and artist, ready to be read out.
  final String name;
  final DateTime now;
  final int playCount;
  final bool isLiked;
  final DateTime? lastPlayed;
  final String? previousArtist;
  final String? artist;

  /// Whether the DJ has not spoken since the app was opened.
  final bool isFirst;
}

/// A short sentence to say before a song. Only says what is true.
String djLine(DjFacts facts, {Random? random}) {
  final name = facts.name;
  final last = facts.lastPlayed;
  final days = last == null ? null : facts.now.difference(last).inDays;

  final lines = [
    if (facts.isFirst) ...[
      '${_greeting(facts.now)} Let’s start with $name.',
      '${_greeting(facts.now)} Your music is ready. Here is $name.',
    ] else if (days != null && days >= 30) ...[
      'You haven’t heard this one in a while. $name.',
      'Remember this? $name.',
    ] else if (facts.playCount >= 5) ...[
      'You’ve played this one ${facts.playCount} times. $name.',
      'One of your favourites. $name.',
    ] else if (facts.isLiked) ...[
      'From your liked songs, $name.',
      'You saved this one. $name.',
    ] else if (facts.artist != null &&
        facts.artist == facts.previousArtist) ...[
      'Staying with ${facts.artist}. $name.',
    ] else if (facts.playCount == 0) ...[
      'Something new for you. $name.',
      'See if you like this one. $name.',
    ] else ...[
      'Up next, $name.',
      'And now, $name.',
    ],
  ];
  return lines[(random ?? Random()).nextInt(lines.length)];
}

String _greeting(DateTime now) => switch (now.hour) {
  >= 4 && < 12 => 'Good morning.',
  >= 12 && < 17 => 'Good afternoon.',
  _ => 'Good evening.',
};
