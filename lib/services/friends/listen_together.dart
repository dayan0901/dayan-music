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

import 'package:flutter/foundation.dart';
import 'package:musify/services/friends/friend_models.dart';
import 'package:musify/services/friends/friends_service.dart';

/// What listening together needs from the player.
abstract class SharedPlayer {
  /// The current song once it can be heard or is paused, null while loading.
  Map? get song;
  Duration get position;
  bool get isPlaying;

  /// Fires when the song, play or pause may have changed, or after a seek.
  Stream<void> get changes;
  Future<void> play(Map song);
  Future<void> resume();
  Future<void> pause();
  Future<void> seek(Duration position);
}

enum ListenRole { host, guest }

enum ListenPhase { inviting, invited, active }

@immutable
class ListenSession {
  const ListenSession(this.friendId, this.role, this.phase);

  final String friendId;
  final ListenRole role;
  final ListenPhase phase;
}

/// Lets a friend hear the same song at the same moment. One phone leads and
/// the other follows. Each plays the song from YouTube itself; only the title
/// and the position are sent, and only when something changes.
class ListenTogether extends ChangeNotifier {
  ListenTogether({
    required this._friends,
    required this._player,
    DateTime Function()? now,
    this._checkInterval = const Duration(seconds: 5),
  }) : _now = now ?? DateTime.now {
    _signalSubscription = _friends.signals.listen(_receive);
    _playerSubscription = _player.changes.listen((_) => _onPlayerChange());
  }

  final FriendsService _friends;
  final SharedPlayer _player;
  final DateTime Function() _now;
  final Duration _checkInterval;

  /// Smaller differences are not worth the gap in the sound that a jump makes.
  static const _tolerance = Duration(milliseconds: 900);

  late final StreamSubscription<FriendSignal> _signalSubscription;
  late final StreamSubscription<void> _playerSubscription;
  ListenSession? _session;
  Timer? _checkTimer;
  Timer? _sendTimer;

  // Leading: what the friend was told last.
  _SharedState? _sent;

  // Following: what the friend plays, and how far their clock is ahead.
  _SharedState? _target;
  Duration _clockOffset = Duration.zero;
  bool _isApplying = false;

  ListenSession? get session => _session;
  bool get isActive => _session?.phase == ListenPhase.active;

  void _setSession(ListenSession? session) {
    _session = session;
    _checkTimer?.cancel();
    _checkTimer = null;
    if (session == null) {
      _sendTimer?.cancel();
      _sent = null;
      _target = null;
    } else if (session.phase == ListenPhase.active) {
      _checkTimer = Timer.periodic(_checkInterval, (_) => _check());
    }
    notifyListeners();
  }

  Future<bool> _signal(String action, [Map<String, dynamic>? data]) =>
      _friends.sendSignal(_session!.friendId, {'action': action, ...?data});

  /// Asks a friend to listen along. This phone leads.
  Future<void> invite(String friendId) async {
    if (_session != null) await leave();
    _setSession(ListenSession(friendId, ListenRole.host, ListenPhase.inviting));
    if (!await _signal('invite')) _setSession(null);
  }

  Future<void> accept() async {
    final session = _session;
    if (session == null || session.phase != ListenPhase.invited) return;
    _setSession(
      ListenSession(session.friendId, ListenRole.guest, ListenPhase.active),
    );
    // The answer to this also tells how far apart the clocks are.
    await _signal('accept', {'time': _now().millisecondsSinceEpoch});
  }

  /// Declines, takes back or ends listening together.
  Future<void> leave() async {
    if (_session == null) return;
    unawaited(_signal('leave'));
    _setSession(null);
  }

  void _receive(FriendSignal signal) {
    final (:friend, :data) = signal;
    final session = _session;
    final isPartner = session?.friendId == friend.id;

    switch (data['action']) {
      case 'invite':
        // Someone who is already listening is not interrupted.
        if (isActive && !isPartner) return;
        _setSession(
          ListenSession(friend.id, ListenRole.guest, ListenPhase.invited),
        );
      case 'accept' when isPartner && session!.role == ListenRole.host:
        _setSession(
          ListenSession(friend.id, ListenRole.host, ListenPhase.active),
        );
        _sent = null;
        _share(replyTo: data['time']);
      case 'state' when isPartner && session!.role == ListenRole.guest:
        final asked = data['replyTo'];
        final answered = data['time'];
        if (asked is int && answered is int) {
          // The answer was given about halfway between question and arrival.
          final middle = (asked + _now().millisecondsSinceEpoch) ~/ 2;
          _clockOffset = Duration(milliseconds: answered - middle);
        }
        final state = _SharedState.fromMap(data);
        if (state == null) return;
        _target = state;
        unawaited(_follow());
      case 'leave' when isPartner:
        _setSession(null);
    }
  }

  // --------------------------------------------------------------- leading

  void _onPlayerChange() {
    if (!isActive) return;
    if (_session!.role == ListenRole.host) {
      // Starting a song causes several changes in a row.
      _sendTimer?.cancel();
      _sendTimer = Timer(const Duration(milliseconds: 500), _share);
    } else if (!_isApplying &&
        _target != null &&
        _player.song != null &&
        _player.song!['ytid'] != _target!.song['y']) {
      // The user chose something else.
      unawaited(leave());
    }
  }

  void _share({dynamic replyTo}) {
    if (!isActive) return;
    final song = _player.song;
    if (song == null) return;
    final state = _SharedState(
      song: compactSong(song),
      position: _player.position,
      isPlaying: _player.isPlaying,
      time: _now(),
    );
    if (replyTo == null && (_sent?.predicts(state) ?? false)) return;
    _sent = state;
    unawaited(
      _signal('state', {
        ...state.toMap(),
        if (replyTo is int) 'replyTo': replyTo,
      }),
    );
  }

  // ------------------------------------------------------------- following

  void _check() {
    if (_session?.role == ListenRole.host) {
      // Catches jumps that did not come with an event.
      _share();
    } else if (_player.song?['ytid'] == _target?.song['y']) {
      // Another song means the user is choosing one, which is left alone.
      unawaited(_follow());
    }
  }

  Future<void> _follow() async {
    if (_isApplying || !isActive || _target == null) return;
    _isApplying = true;
    try {
      final target = _target!..isNew = false;
      if (_player.song?['ytid'] != target.song['y']) {
        final song = expandSong(target.song);
        if (song == null) return;
        await _player.play(song);
      }
      // Loading may have taken a while, and the friend may have gone on.
      if (!isActive || !identical(target, _target)) return;
      if (_player.song == null) return;

      if (target.isPlaying && !_player.isPlaying) {
        await _player.resume();
      } else if (!target.isPlaying && _player.isPlaying) {
        await _player.pause();
      }
      final wanted = target.positionAt(_now().add(_clockOffset));
      if ((wanted - _player.position).abs() > _tolerance) {
        await _player.seek(wanted);
      }
    } finally {
      _isApplying = false;
      // Something newer may have arrived while this was being applied.
      if (_target?.isNew ?? false) unawaited(_follow());
    }
  }

  @override
  void dispose() {
    _checkTimer?.cancel();
    _sendTimer?.cancel();
    unawaited(_signalSubscription.cancel());
    unawaited(_playerSubscription.cancel());
    super.dispose();
  }
}

class _SharedState {
  _SharedState({
    required this.song,
    required this.position,
    required this.isPlaying,
    required this.time,
  });

  static _SharedState? fromMap(Map map) {
    final song = map['song'];
    final position = map['position'];
    final time = map['time'];
    if (song is! Map || position is! int || time is! int || position < 0) {
      return null;
    }
    return _SharedState(
      song: Map<String, dynamic>.from(song),
      position: Duration(milliseconds: position),
      isPlaying: map['isPlaying'] == true,
      time: DateTime.fromMillisecondsSinceEpoch(time),
    )..isNew = true;
  }

  final Map<String, dynamic> song;
  final Duration position;
  final bool isPlaying;

  /// When [position] was read, on the clock of the leading phone.
  final DateTime time;
  bool isNew = false;

  Duration positionAt(DateTime now) =>
      isPlaying ? position + now.difference(time) : position;

  /// Whether a friend who knows this state already expects [next].
  bool predicts(_SharedState next) =>
      song['y'] == next.song['y'] &&
      isPlaying == next.isPlaying &&
      (positionAt(next.time) - next.position).abs() <
          const Duration(milliseconds: 1500);

  Map<String, dynamic> toMap() => {
    'song': song,
    'position': position.inMilliseconds,
    'isPlaying': isPlaying,
    'time': time.millisecondsSinceEpoch,
  };
}
