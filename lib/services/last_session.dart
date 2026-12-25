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

/// What was in the player when the app was closed, so that the next start can
/// go on from there.
class LastSession {
  const LastSession({
    required this.songs,
    required this.index,
    required this.position,
    this.mix,
  });

  /// Null for anything that cannot be played again.
  /// [position] is the id of the song and where it was, which is newer.
  static LastSession? fromStorage(dynamic stored, {dynamic position}) {
    if (stored is! Map) return null;
    final (songs, index, seconds) = (
      stored['songs'],
      stored['index'],
      stored['ms'],
    );
    if (songs is! List || index is! int || seconds is! int) return null;
    final playable = [
      for (final song in songs)
        if (song is Map && _idOf(song).isNotEmpty) song,
    ];
    if (playable.length != songs.length ||
        index < 0 ||
        index >= playable.length) {
      return null;
    }
    final later = switch (position) {
      [final id, final int ms] when id == playable[index]['ytid'] => ms,
      _ => seconds,
    };
    return LastSession(
      songs: playable,
      index: index,
      position: Duration(milliseconds: max(0, later)),
      mix: stored['mix'] is String ? stored['mix'] as String : null,
    );
  }

  /// Long lists are cut, as only what is close to the song matters.
  factory LastSession.of(
    List<Map> queue, {
    required int index,
    required Duration position,
    Duration? length,
    String? mix,
  }) {
    final start = max(0, index - _songsBefore);
    final end = min(queue.length, index + 1 + _songsAfter);
    return LastSession(
      songs: [
        for (var i = start; i < end; i++)
          {
            for (final MapEntry(:key, :value) in queue[i].entries)
              // The entry gets a new number, and files are looked up again.
              if (key != 'queueEntryId' &&
                  (value is String || value is num || value is bool))
                key: value,
            if (i == index && length != null && length > Duration.zero)
              'duration': length.inSeconds,
          },
      ],
      index: index - start,
      position: position,
      mix: mix,
    );
  }

  static const _songsBefore = 10;
  static const _songsAfter = 80;

  static String _idOf(Map song) => song['ytid']?.toString() ?? '';

  final List<Map> songs;
  final int index;
  final Duration position;
  final String? mix;

  /// Where to go on. A song that was as good as over starts again.
  Duration get startAt {
    final seconds = songs[index]['duration'];
    final isOver =
        seconds is num &&
        seconds > 0 &&
        position.inSeconds >= seconds.toInt() - 4;
    return isOver ? Duration.zero : position;
  }

  Map<String, dynamic> toStorage() => {
    'songs': songs,
    'index': index,
    'ms': position.inMilliseconds,
    if (mix != null) 'mix': mix,
  };
}
