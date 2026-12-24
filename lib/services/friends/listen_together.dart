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
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:musify/services/friends/friend_crypto.dart';
import 'package:musify/services/friends/friend_models.dart';
import 'package:musify/services/friends/friends_service.dart';

/// What listening together needs from the player.
abstract class SharedPlayer {
  /// The current song once it can be heard or is paused, null while loading.
  Map? get song;

  /// The song the user started here although a friend's phone leads, also
  /// while it is still loading.
  Map? get chosenSong;

  /// What comes after it, when the user started a whole playlist.
  List<Map> get songsAfter;

  /// Whether loading a song was given up.
  bool get couldNotLoad;

  /// The song after it, if that is already known.
  Map? get nextSong;
  Duration get position;
  Duration? get duration;

  /// Whether it is meant to play, also while it [isStalled].
  bool get isPlaying;

  /// Nothing is heard although it is meant to play: the connection is too slow,
  /// or the song is over.
  bool get isStalled;

  /// Whether [setPace] works.
  bool get canChangePace;

  /// Fires when the song, play or pause may have changed, or after a seek.
  Stream<void> get changes;
  Future<void> play(Map song, Duration position);

  /// Looks up a song that will be played soon.
  void prepare(Map song);

  /// Plays [songs] in between, without losing what was to come.
  Future<void> insert(List<Map> songs);

  /// Adds a song to what comes next, or to the end.
  Future<void> enqueue(Map song, {required bool isNext});
  Future<void> skip({required bool isBack});
  Future<void> resume();
  Future<void> pause();
  Future<void> seek(Duration position);

  /// Runs a little faster or slower than 1 to catch up without a gap.
  Future<void> setPace(double pace);
}

enum ListenRole { host, guest }

enum ListenPhase { inviting, invited, active }

/// What the one who follows asks the leading phone to do.
enum Wish { play, soon, add, next, back, seek }

/// Something the friend did, to tell the user about it.
typedef FriendDeed = ({String friendId, Wish wish, Map? song});

/// Feelings that fly over the player of both. Only these are shown, whatever
/// is sent.
const reactions = ['❤️', '🔥', '😍', '😂', '😢', '👏'];

typedef Reaction = ({String emoji, int count, bool isMine});

@immutable
class ListenSession {
  const ListenSession(this.friendId, this.role, this.phase, this.id);

  final String friendId;
  final ListenRole role;
  final ListenPhase phase;

  /// Keeps a late "leave" from ending the next session. Null when the friend
  /// has a version before 6.4.
  final String? id;

  ListenSession get started =>
      ListenSession(friendId, role, ListenPhase.active, id);
}

/// Lets a friend hear the same song at the same moment. One phone leads and
/// the other follows. Both people can choose: what the one who follows does is
/// a [Wish], which the leading phone fulfils for both. Each plays the song from YouTube itself; only the title
/// and the position are sent, and only when something changes.
///
/// The follower compares its position with the leader's twice a second. Large
/// differences are made up with a jump. Small ones, which two people next to
/// each other hear as an echo, by playing slightly faster or slower for some
/// seconds.
class ListenTogether extends ChangeNotifier {
  ListenTogether({
    required this._friends,
    required this._player,
    DateTime Function()? now,
    this._checkInterval = const Duration(milliseconds: 500),
  }) : _now = now ?? DateTime.now {
    _signalSubscription = _friends.signals.listen(_receive);
    _playerSubscription = _player.changes.listen((_) => _onPlayerChange());
  }

  final FriendsService _friends;
  final SharedPlayer _player;
  final DateTime Function() _now;
  final Duration _checkInterval;

  /// Above this a jump is used, below it another pace.
  static const _maxPaced = Duration(milliseconds: 500);

  /// For players that can only jump, whose gaps are worse than being a bit off.
  static const _toleratedWithoutPace = Duration(milliseconds: 900);
  static const _closeEnough = Duration(milliseconds: 25);

  /// How far the leader may be from what the follower expects.
  static const _maxDrift = Duration(milliseconds: 80);

  /// Several questions at first, to find a quick answer among them.
  static const _clockQuestions = [
    Duration(milliseconds: 300),
    Duration(milliseconds: 1200),
    Duration(milliseconds: 1500),
    Duration(seconds: 2),
    Duration(seconds: 3),
    Duration(seconds: 7),
    Duration(seconds: 15),
    Duration(seconds: 30),
  ];
  static const _clockPause = Duration(minutes: 10);
  static const _retryPause = Duration(seconds: 8);

  /// Which version of this both phones speak. Since 2 both can choose songs
  /// and send reactions. Older ones say nothing.
  static const _version = 2;

  /// How long a wish may take before the friend's song goes on.
  static const _wishPatience = Duration(seconds: 12);
  static const _maxSongsPerWish = 15;

  late final StreamSubscription<FriendSignal> _signalSubscription;
  late final StreamSubscription<void> _playerSubscription;
  final _farewells = StreamController<String>.broadcast();
  final _deeds = StreamController<FriendDeed>.broadcast();
  final _reactions = StreamController<Reaction>.broadcast();
  int _friendVersion = 0;

  /// Taps that are sent in one go.
  final _unsentReactions = <String, int>{};
  Timer? _reactionTimer;
  ListenSession? _session;
  Timer? _checkTimer;
  Timer? _sendTimer;
  Timer? _clockTimer;

  /// The last few differences, as a single one can be wrong by chance.
  final _differences = <Duration>[];

  // Leading: what the friend was told last.
  _SharedState? _sent;
  DateTime? _sentAt;

  // Following.
  _SharedState? _target;
  final _clock = _FriendClock();
  bool _isApplying = false;

  /// The song this phone wished for and when, until the friend's phone plays
  /// it. [_before] is what to go back to when it does not.
  ({String? song, DateTime at})? _wish;
  _SharedState? _before;

  /// The user paused, or a call came in. The friend goes on alone until the
  /// user plays again.
  bool _isHeld = false;

  /// The song was playing here as well. If it is paused now although the friend
  /// goes on, it was the user.
  bool _wasPlaying = false;
  String? _startedSong;
  DateTime? _triedAt;
  String? _preparedSong;
  double _pace = 1;

  /// How long this phone needs until it plays after loading or a jump, learned
  /// from the last time.
  Duration _loadTime = const Duration(milliseconds: 1200);
  Duration _seekTime = const Duration(milliseconds: 150);
  _Learning? _learning;
  DateTime? _heardAt;
  DateTime? _askedAt;

  ListenSession? get session => _session;
  bool get isActive => _session?.phase == ListenPhase.active;

  /// Whether both can choose songs and send reactions.
  bool get canShareChoice => isActive && _friendVersion >= 2;

  /// What the friend chose, on the phone that leads.
  Stream<FriendDeed> get deeds => _deeds.stream;

  /// Reactions of both.
  Stream<Reaction> get reactionStream => _reactions.stream;

  /// How far the friend's clock is ahead of this one.
  @visibleForTesting
  Duration get clockOffset => _clock.offset;

  @visibleForTesting
  Duration get quickestAnswer => _clock.quickest;

  /// The id of a friend who ended listening together.
  Stream<String> get farewells => _farewells.stream;

  void _setSession(ListenSession? session) {
    _checkTimer?.cancel();
    _checkTimer = null;
    _clockTimer?.cancel();
    _sendTimer?.cancel();
    _differences.clear();
    _sent = null;
    _target = null;
    _startedSong = null;
    _preparedSong = null;
    _isHeld = _wasPlaying = false;
    _wish = _before = null;
    _friendVersion = 0;
    _reactionTimer?.cancel();
    _unsentReactions.clear();
    _askedAt = null;
    _learning = null;
    if (_pace != 1) _changePace(1);
    _session = session;
    if (isActive) {
      _heardAt = _now();
      _checkTimer = Timer.periodic(
        _checkInterval,
        (_) => session!.role == ListenRole.host ? _watch() : _align(),
      );
    }
    notifyListeners();
  }

  Future<bool> _signal(
    ListenSession session,
    String action, [
    Map<String, dynamic>? data,
  ]) => _friends.sendSignal(session.friendId, {
    'action': action,
    if (session.id != null) 'id': session.id,
    ...?data,
  });

  /// Asks a friend to listen along. This phone leads.
  Future<void> invite(String friendId) async {
    if (_session != null) await leave();
    final session = ListenSession(
      friendId,
      ListenRole.host,
      ListenPhase.inviting,
      randomId(4),
    );
    _setSession(session);
    if (!await _signal(session, 'invite') && _session == session) {
      _setSession(null);
    }
  }

  Future<void> accept() async {
    final session = _session;
    if (session == null || session.phase != ListenPhase.invited) return;
    _clock.reset();
    _setSession(session.started);
    _askClock(0);
    // The answer to this also tells how far apart the clocks are.
    await _signal(session, 'accept', {
      'time': _now().millisecondsSinceEpoch,
      'v': _version,
    });
  }

  void _meetVersion(dynamic version) {
    if (version is! int || version == _friendVersion) return;
    _friendVersion = version;
    notifyListeners();
  }

  // -------------------------------------------------------------- together

  /// Sends a feeling. Many taps in a row become one message.
  void react(String emoji) {
    if (!canShareChoice || !reactions.contains(emoji)) return;
    _reactions.add((emoji: emoji, count: 1, isMine: true));
    _unsentReactions.update(emoji, (count) => count + 1, ifAbsent: () => 1);
    if (_reactionTimer?.isActive ?? false) return;
    _reactionTimer = Timer(const Duration(milliseconds: 600), () {
      final session = _session;
      if (session == null || _unsentReactions.isEmpty) return;
      unawaited(
        _signal(session, 'react', {'emojis': Map.of(_unsentReactions)}),
      );
      _unsentReactions.clear();
    });
  }

  void _showReactions(dynamic emojis) {
    if (emojis is! Map) return;
    for (final emoji in reactions) {
      final count = emojis[emoji];
      if (count is! int || count < 1) continue;
      _reactions.add((emoji: emoji, count: math.min(count, 8), isMine: false));
    }
  }

  /// Asks the leading phone for [wish]. Returns false when this phone has to
  /// do it itself, because it leads, is alone or the friend's app is too old.
  bool ask(Wish wish, {Map? song, Duration? position}) {
    if (!canShareChoice || _session!.role != ListenRole.guest) return false;
    final target = _target;
    if (wish == Wish.seek) {
      // While paused here, looking around is this phone's own business.
      if (_isHeld || target == null || position == null) return false;
      // Not back to the old place until the friend's phone got there.
      _before ??= target;
      _target = target.movedTo(position, _now().add(_clock.offset));
      _differences.clear();
      _wish = (song: null, at: _now());
      unawaited(_follow());
    }
    unawaited(
      _signal(_session!, 'do', {
        'what': wish.name,
        if (song != null) 'songs': [compactSong(song)],
        if (position != null) 'position': position.inMilliseconds,
      }),
    );
    return true;
  }

  /// The user of the phone that follows started another song. Both hear it.
  void _askFor(Map song) {
    _startedSong = song['ytid'] as String;
    _before ??= _target;
    _wish = (song: _startedSong, at: _now());
    _isHeld = _wasPlaying = false;
    _learning = null;
    _differences.clear();
    if (_pace != 1) _changePace(1);
    unawaited(
      _signal(_session!, 'do', {
        'what': Wish.play.name,
        'songs': [
          compactSong(song),
          ..._player.songsAfter.take(_maxSongsPerWish).map(compactSong),
        ],
      }),
    );
  }

  /// Whether [state] is from before the friend's phone heard of the wish.
  bool _isBeforeWish(_SharedState state) {
    final wish = _wish;
    if (wish == null) return false;
    final target = _target;
    final isFulfilled = wish.song != null
        ? state.song['y'] == wish.song
        : target == null ||
              state.song['y'] != target.song['y'] ||
              target.differenceTo(state).abs() < const Duration(seconds: 2);
    final isOver = isFulfilled || _now().difference(wish.at) > _wishPatience;
    if (isOver) _wish = _before = null;
    return !isOver;
  }

  /// Does what the friend wished for, on the phone that leads.
  void _fulfil(ListenSession session, Map data) {
    final wish = Wish.values.asNameMap()[data['what']];
    final songs = [
      if (data['songs'] case final List songs)
        for (final song in songs.take(_maxSongsPerWish + 1))
          if (song is Map) ?expandSong(song),
    ];
    final song = songs.firstOrNull;
    final position = data['position'];
    switch (wish) {
      case Wish.play when song != null:
        unawaited(_player.insert(songs));
      case Wish.soon || Wish.add when song != null:
        unawaited(_player.enqueue(song, isNext: wish == Wish.soon));
      case Wish.next || Wish.back:
        unawaited(_player.skip(isBack: wish == Wish.back));
      case Wish.seek when position is int && position >= 0:
        unawaited(_player.seek(Duration(milliseconds: position)));
      default:
        return;
    }
    _deeds.add((friendId: session.friendId, wish: wish!, song: song));
  }

  /// Declines, takes back or ends listening together. The music goes on.
  Future<void> leave() async {
    final session = _session;
    if (session == null) return;
    _setSession(null);
    unawaited(_sayGoodbye(session));
  }

  /// The friend should not wait for someone who is gone.
  Future<void> _sayGoodbye(ListenSession session) async {
    for (final pause in const [2, 5, 15]) {
      if (await _signal(session, 'leave')) return;
      await Future<void>.delayed(Duration(seconds: pause));
    }
  }

  void _endedByFriend() {
    final session = _session!;
    final wasActive = isActive;
    _setSession(null);
    if (wasActive) _farewells.add(session.friendId);
  }

  void _receive(FriendSignal signal) {
    final (:friend, :data) = signal;
    final action = data['action'];
    final id = data['id'] is String ? data['id'] as String : null;

    if (action == 'invite') {
      // Someone who is already listening is not interrupted.
      if (isActive && _session!.friendId != friend.id) return;
      _setSession(
        ListenSession(friend.id, ListenRole.guest, ListenPhase.invited, id),
      );
      return;
    }

    final session = _session;
    final isOurs =
        session != null &&
        session.friendId == friend.id &&
        (id == null || session.id == null || id == session.id);
    if (!isOurs) {
      // The friend did not hear that this phone left.
      if (id != null && (action == 'state' || action == 'clock')) {
        unawaited(
          _friends.sendSignal(friend.id, {'action': 'leave', 'id': id}),
        );
      }
      return;
    }
    _heardAt = _now();
    final isHost = session.role == ListenRole.host;

    switch (action) {
      case 'accept' when isHost:
        _setSession(session.started);
        _meetVersion(data['v']);
        _share(replyTo: data['time']);
      case 'clock' when isHost && data['time'] is int:
        unawaited(
          _signal(session, 'clock', {
            'replyTo': data['time'],
            'time': _now().millisecondsSinceEpoch,
          }),
        );
      case 'clock' when !isHost:
        _readClock(data);
      case 'state' when !isHost && isActive:
        _readClock(data);
        _meetVersion(data['v']);
        final state = _SharedState.fromMap(data);
        if (state == null) return;
        if (_isBeforeWish(state)) {
          _before = state;
          return;
        }
        final before = _target;
        if (before == null ||
            !before.isLike(state) ||
            (_wanted(before) - _wanted(state)).abs() > _maxPaced) {
          // The friend moved, which says nothing about this phone.
          _learning = null;
        }
        _target = state;
        _differences.clear();
        _prepareNext(state);
        unawaited(_follow());
      case 'do' when isHost && isActive:
        _fulfil(session, data);
      case 'react' when isActive:
        _showReactions(data['emojis']);
      case 'leave':
        _endedByFriend();
    }
  }

  void _onPlayerChange() {
    if (!isActive) return;
    if (_session!.role == ListenRole.host) {
      // Starting a song causes several changes in a row.
      final isSameSong =
          _sent != null && _player.song?['ytid'] == _sent!.song['y'];
      _sendTimer?.cancel();
      _sendTimer = Timer(
        Duration(milliseconds: isSameSong ? 150 : 500),
        _share,
      );
      return;
    }

    final target = _target;
    if (_isApplying || target == null || _startedSong == null) return;
    final chosen = _player.chosenSong;
    if (canShareChoice && chosen != null && chosen['ytid'] != _startedSong) {
      _askFor(chosen);
      return;
    }
    final song = _player.song;
    if (song == null) return;
    if (song['ytid'] != _startedSong) {
      // The user chose something else.
      unawaited(leave());
    } else if (_isHeld && _player.isPlaying) {
      _isHeld = false;
      unawaited(_follow());
    } else {
      _noticePause(target);
    }
  }

  /// Whether the user paused while the friend goes on.
  bool _noticePause(_SharedState target) {
    if (!target.isPlaying) {
      _wasPlaying = false;
    } else if (_player.isPlaying) {
      _wasPlaying = true;
    } else if (_wasPlaying && !_isHeld) {
      _isHeld = true;
      _wasPlaying = false;
      _changePace(1);
    }
    return _isHeld;
  }

  // --------------------------------------------------------------- leading

  _SharedState? _readPlayer() {
    final song = _player.song;
    if (song == null) return null;
    final next = _player.nextSong;
    return _SharedState(
      song: compactSong(song),
      next: next == null ? null : compactSong(next),
      position: _player.position,
      isPlaying: _player.isPlaying && !_player.isStalled,
      time: _now(),
    );
  }

  void _share({dynamic replyTo}) {
    if (!isActive) return;
    final state = _readPlayer();
    if (state == null) return;
    if (replyTo == null &&
        _sent != null &&
        _sent!.isLike(state) &&
        _sent!.differenceTo(state).abs() < _maxDrift) {
      return;
    }
    _sent = state;
    _sentAt = _now();
    _differences.clear();
    unawaited(
      _signal(_session!, 'state', {
        ...state.toMap(),
        'v': _version,
        if (replyTo is int) 'replyTo': replyTo,
      }),
    );
  }

  /// Notices what comes without an event: jumps, and a song that needed longer
  /// to start than the player said at first.
  void _watch() {
    final state = _readPlayer();
    if (state == null || (_sendTimer?.isActive ?? false)) {
      _differences.clear();
    } else if (_sent == null) {
      _share();
    } else if (!_sent!.isLike(state)) {
      // The connection may recover at any moment.
      if (_now().difference(_sentAt!) > const Duration(seconds: 1)) _share();
    } else {
      final drift = _settledDifference(_sent!.differenceTo(state));
      if (drift != null &&
          drift.abs() > _maxDrift &&
          _now().difference(_sentAt!) > const Duration(seconds: 2)) {
        _share();
      }
    }
  }

  /// The middle one of the last three, or null when there are not enough yet.
  Duration? _settledDifference(Duration newest) {
    _differences.add(newest);
    if (_differences.length < 3) return null;
    if (_differences.length > 3) _differences.removeAt(0);
    return (_differences.toList()..sort())[1];
  }

  // ------------------------------------------------------------- following

  void _askClock(int question) {
    final isFirst = question < _clockQuestions.length;
    _clockTimer = Timer(isFirst ? _clockQuestions[question] : _clockPause, () {
      if (!isActive) return;
      _sendClockQuestion();
      _askClock(isFirst ? question + 1 : question);
    });
  }

  void _sendClockQuestion() => unawaited(
    _signal(_session!, 'clock', {'time': _now().millisecondsSinceEpoch}),
  );

  void _readClock(Map data) {
    final asked = data['replyTo'];
    final answered = data['time'];
    if (asked is! int || answered is! int) return;
    if (_clock.add(asked, answered, _now().millisecondsSinceEpoch)) {
      _differences.clear();
    }
  }

  void _prepareNext(_SharedState state) {
    final next = state.next;
    if (next == null || next['y'] == _preparedSong) return;
    final song = expandSong(next);
    if (song == null) return;
    _preparedSong = song['ytid'] as String;
    _player.prepare(song);
  }

  /// Where the friend is at this moment.
  Duration _wanted(_SharedState target) =>
      target.positionAt(_now().add(_clock.offset));

  bool _isOver(Duration wanted) {
    final duration = _player.duration;
    return duration != null && wanted > duration - const Duration(seconds: 1);
  }

  void _changePace(double pace) {
    _pace = pace;
    unawaited(_player.setPace(pace));
  }

  Future<void> _follow() async {
    if (_isApplying || !isActive || _target == null || _isHeld) return;
    _isApplying = true;
    try {
      final target = _target!..isNew = false;
      if (_player.song?['ytid'] != target.song['y']) {
        final song = expandSong(target.song);
        if (song == null) return;
        _startedSong = song['ytid'] as String;
        _triedAt = _now();
        _pace = 1;
        _wasPlaying = false;
        await _player.play(
          song,
          _wanted(target) + (target.isPlaying ? _loadTime : Duration.zero),
        );
        _differences.clear();
        _learning = _Learning.load;
      }
      _startedSong = target.song['y'] as String;
      // Loading may have taken a while, and the friend may have gone on.
      if (!isActive || !identical(target, _target)) return;
      if (_player.song == null) return;

      if (target.isPlaying && !_player.isPlaying) {
        await _player.resume();
      } else if (!target.isPlaying && _player.isPlaying) {
        await _player.pause();
        _changePace(1);
      }
      final wanted = _wanted(target);
      final difference = (wanted - _player.position).abs();
      if (!target.isPlaying) {
        // Nobody hears this jump, so it is always made.
        if (difference > _closeEnough) await _player.seek(wanted);
      } else if (difference > _allowed && _learning == null) {
        await _jump(target);
      }
    } finally {
      _isApplying = false;
      // Something newer may have arrived while this was being applied.
      if (_target?.isNew ?? false) unawaited(_follow());
    }
  }

  Duration get _allowed =>
      _player.canChangePace ? _maxPaced : _toleratedWithoutPace;

  Future<void> _jump(_SharedState target) async {
    final wanted = _wanted(target) + _seekTime;
    if (_isOver(wanted)) return;
    if (_pace != 1) _changePace(1);
    _differences.clear();
    _learning = _Learning.seek;
    await _player.seek(wanted);
    _differences.clear();
  }

  void _align() {
    final wish = _wish;
    if (wish != null) {
      if (_now().difference(wish.at) <= _wishPatience) {
        // Until the friend's phone plays it there is nothing to compare with.
        if (wish.song != null) return;
      } else {
        // Nobody fulfilled it, so both go on with the friend's song.
        _target = _before ?? _target;
        _wish = _before = null;
        unawaited(_follow());
        return;
      }
    }
    final target = _target;
    if (_isApplying || target == null) return;
    final wanted = _wanted(target);
    if (target.isPlaying && _isOver(wanted)) {
      _differences.clear();
      _checkFriendIsThere(wanted);
      return;
    }
    if (_isHeld) return;
    if (_player.couldNotLoad) {
      if (_now().difference(_triedAt ?? _now()) > _retryPause) {
        unawaited(_follow());
      }
      return;
    }
    // Another song means that the user is choosing one.
    if (_player.song?['ytid'] != target.song['y']) return;
    if (_noticePause(target)) return;
    if (_player.isPlaying != target.isPlaying) {
      unawaited(_follow());
      return;
    }
    if (!target.isPlaying || _player.isStalled) {
      _differences.clear();
      return;
    }

    final difference = _settledDifference(wanted - _player.position);
    if (difference == null) return;
    switch (_learning) {
      case _Learning.load:
        _loadTime = _learned(_loadTime + difference, 6000);
      case _Learning.seek:
        _seekTime = _learned(_seekTime + difference, 1500);
      case null:
    }
    _learning = null;

    if (difference.abs() > _allowed) {
      _isApplying = true;
      unawaited(_jump(target).whenComplete(() => _isApplying = false));
    } else if (_player.canChangePace) {
      final pace = _paceFor(difference);
      if (pace != _pace) _changePace(pace);
    }
  }

  static Duration _learned(Duration time, int max) =>
      Duration(milliseconds: time.inMilliseconds.clamp(0, max));

  /// Few steps, so that the pace seldom changes. Up to 5 percent is hardly
  /// heard, as the pitch stays the same.
  double _paceFor(Duration difference) {
    final size = difference.inMilliseconds.abs();
    // Once on its way it goes on until both are together.
    final isPacing = _pace != 1;
    if (size <= (isPacing ? 1 : 2) * _closeEnough.inMilliseconds) return 1;
    final step = size > 250
        ? 0.05
        : size > 90
        ? 0.02
        : 0.01;
    return difference.isNegative ? 1 - step : 1 + step;
  }

  /// The song should be over for a while and nothing came after it. The app of
  /// the friend may have been closed without a word.
  void _checkFriendIsThere(Duration wanted) {
    if (wanted < _player.duration! + const Duration(seconds: 20)) return;
    final now = _now();
    if (_askedAt == null) {
      _askedAt = now;
      _sendClockQuestion();
    } else if (now.difference(_askedAt!) > const Duration(seconds: 15)) {
      if (_heardAt!.isBefore(_askedAt!)) {
        _endedByFriend();
      } else {
        _askedAt = null;
      }
    }
  }

  @override
  void dispose() {
    _checkTimer?.cancel();
    _sendTimer?.cancel();
    _clockTimer?.cancel();
    _reactionTimer?.cancel();
    unawaited(_signalSubscription.cancel());
    unawaited(_playerSubscription.cancel());
    unawaited(_farewells.close());
    unawaited(_deeds.close());
    unawaited(_reactions.close());
    super.dispose();
  }
}

enum _Learning { load, seek }

/// How far the clock of the friend is ahead.
///
/// An answer was given about halfway between the question and its arrival. The
/// quicker it came, the less this can be wrong, so the quickest ones count.
class _FriendClock {
  final _answers = <({int offset, int trip})>[];
  Duration offset = Duration.zero;
  Duration quickest = Duration.zero;

  void reset() {
    _answers.clear();
    offset = Duration.zero;
  }

  /// Returns whether [offset] changed.
  bool add(int asked, int answered, int now) {
    final answer = (offset: answered - (asked + now) ~/ 2, trip: now - asked);
    if (answer.trip < 0 || answer.trip > 20000) return false;
    // More than both could be wrong: one of the clocks was set.
    _answers
      ..removeWhere(
        (other) =>
            (other.offset - answer.offset).abs() >
            (other.trip + answer.trip) ~/ 2 + 50,
      )
      ..add(answer);
    if (_answers.length > 12) _answers.removeAt(0);
    final trip = _answers.map((answer) => answer.trip).reduce(math.min);
    final quick = _answers.where((other) => other.trip <= trip * 1.2 + 20);
    final sum = quick.fold(0, (sum, other) => sum + other.offset);
    final before = offset;
    offset = Duration(milliseconds: (sum / quick.length).round());
    quickest = Duration(milliseconds: trip);
    return offset != before;
  }
}

class _SharedState {
  _SharedState({
    required this.song,
    required this.next,
    required this.position,
    required this.isPlaying,
    required this.time,
  });

  static _SharedState? fromMap(Map map) {
    final song = map['song'];
    final next = map['next'];
    final position = map['position'];
    final time = map['time'];
    if (song is! Map || position is! int || time is! int || position < 0) {
      return null;
    }
    return _SharedState(
      song: Map<String, dynamic>.from(song),
      next: next is Map ? Map<String, dynamic>.from(next) : null,
      position: Duration(milliseconds: position),
      isPlaying: map['isPlaying'] == true,
      time: DateTime.fromMillisecondsSinceEpoch(time),
    )..isNew = true;
  }

  final Map<String, dynamic> song;
  final Map<String, dynamic>? next;
  final Duration position;
  final bool isPlaying;

  /// When [position] was read, on the clock of the leading phone.
  final DateTime time;
  bool isNew = false;

  Duration positionAt(DateTime now) => isPlaying
      ? Duration(
          microseconds: math.max(
            0,
            (position + now.difference(time)).inMicroseconds,
          ),
        )
      : position;

  /// [now] is on the clock of the leading phone.
  _SharedState movedTo(Duration position, DateTime now) => _SharedState(
    song: song,
    next: next,
    position: position,
    isPlaying: isPlaying,
    time: now,
  );

  bool isLike(_SharedState other) =>
      song['y'] == other.song['y'] &&
      next?['y'] == other.next?['y'] &&
      isPlaying == other.isPlaying;

  /// How far [later] is from what a friend who knows this state expects.
  Duration differenceTo(_SharedState later) =>
      positionAt(later.time) - later.position;

  Map<String, dynamic> toMap() => {
    'song': song,
    'next': ?next,
    'position': position.inMilliseconds,
    'isPlaying': isPlaying,
    'time': time.millisecondsSinceEpoch,
  };
}
