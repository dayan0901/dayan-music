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

import 'package:flutter/foundation.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:musify/main.dart' show logger;
import 'package:musify/services/friends/friend_crypto.dart';
import 'package:musify/services/friends/friend_models.dart';
import 'package:musify/services/friends/relay_client.dart';

/// Where friends and chats are kept.
abstract class FriendStorage {
  Map? read();
  Future<void> write(Map<String, dynamic> value);
}

/// Uses the box that is left out of backups, as it holds the chat keys.
class HiveFriendStorage implements FriendStorage {
  static const _key = 'friends';

  @override
  Map? read() {
    final value = Hive.box('userNoBackup').get(_key);
    return value is Map ? value : null;
  }

  @override
  Future<void> write(Map<String, dynamic> value) =>
      Hive.box('userNoBackup').put(_key, value);
}

final friendsService = FriendsService(
  storage: HiveFriendStorage(),
  relay: RelayClient(),
);

/// A signal for listening together, which is not part of the chat.
typedef FriendSignal = ({Friend friend, Map<String, dynamic> data});

/// Chats between two phones. Every message is sealed on this phone and can
/// only be opened by the friend.
class FriendsService extends ChangeNotifier {
  FriendsService({
    required this._storage,
    required this._relay,
    this._retryDelay = const Duration(seconds: 3),
  }) {
    final stored = _storage.read();
    _myId = stored?['myId'] is String ? stored!['myId'] as String : randomId();
    _myName = stored?['myName']?.toString() ?? '';
    final friends = stored?['friends'];
    if (friends is List) {
      _friends = friends.map(Friend.fromMap).nonNulls.toList();
    }
    final invite = stored?['invite'];
    if (invite is Map) _invite = _Invite.fromMap(invite);
    final since = stored?['since'];
    if (since is int) _since = DateTime.fromMillisecondsSinceEpoch(since);
  }

  final FriendStorage _storage;
  final RelayClient _relay;
  final Duration _retryDelay;

  static const maxFriends = 20;
  static const maxSongsInPlaylist = 200;
  static const maxTextLength = 1000;
  static const _maxStoredMessages = 300;

  /// The relay forgets messages after 12 hours, so they are sent again before.
  static const _resendAfter = Duration(hours: 10);
  static const _giveUpAfter = Duration(days: 14);
  static const _inviteLifetime = Duration(hours: 12);

  /// A signal older than this no longer says anything about the present.
  static const _signalLifetime = Duration(seconds: 90);

  late final String _myId;
  String _myName = '';
  List<Friend> _friends = const [];
  _Invite? _invite;
  DateTime? _since;

  final Map<String, SecureChannel> _channels = {};
  final Set<String> _seenRelayIds = {};
  final Map<String, List<String?>> _parts = {};
  final Map<String, Set<String>> _pendingReceipts = {};
  Timer? _receiptTimer;
  StreamSubscription<RelayMessage>? _connection;
  Timer? _reconnectTimer;
  Future<void> _incoming = Future.value();
  Future<void> _saving = Future.value();
  bool _shouldRun = false;
  bool _isConnected = false;
  int _run = 0;
  int _failures = 0;

  final _signals = StreamController<FriendSignal>.broadcast();
  final _arrivals = StreamController<(Friend, ChatMessage)>.broadcast();

  /// The chat on screen, which does not count as unread.
  String? openChatId;

  String get myName => _myName;
  List<Friend> get friends => _friends;
  bool get isConnected => _isConnected;

  /// The code waiting for a friend, or null.
  String? get inviteCode => _invite?.isMine ?? false ? _invite!.code : null;

  /// Whether a friend's code was entered and their phone has not answered yet.
  bool get isJoining => _invite != null && !_invite!.isMine;
  int get unread => _friends.fold(0, (sum, friend) => sum + friend.unread);

  /// Signals for listening together.
  Stream<FriendSignal> get signals => _signals.stream;

  /// Messages as they come in.
  Stream<(Friend, ChatMessage)> get arrivals => _arrivals.stream;

  Friend? friend(String id) =>
      _friends.where((friend) => friend.id == id).firstOrNull;

  Future<void> setName(String name) async {
    final trimmed = name.trim();
    _myName = trimmed.length > 30 ? trimmed.substring(0, 30) : trimmed;
    await _save();
  }

  // ------------------------------------------------------------- connection

  /// Connects while there is someone to hear from. Without friends the app
  /// never contacts the relay.
  Future<void> start() async {
    _shouldRun = true;
    if (_connection == null) await _connect();
  }

  Future<void> stop() async {
    _shouldRun = false;
    await _disconnect();
  }

  Future<void> _disconnect() async {
    _run++;
    _reconnectTimer?.cancel();
    final connection = _connection;
    _connection = null;
    await connection?.cancel();
    if (_isConnected) {
      _isConnected = false;
      notifyListeners();
    }
  }

  Future<void> _reconnect() async {
    await _disconnect();
    if (_shouldRun) await _connect();
  }

  Future<void> _connect() async {
    final run = ++_run;
    final invite = _invite;
    if (invite != null && invite.isExpired) _invite = null;

    final channels = <SecureChannel>[
      for (final friend in _friends) await _channelOf(friend),
      if (_invite != null) await SecureChannel.fromInvite(_invite!.code),
    ];
    if (channels.isEmpty || run != _run || !_shouldRun) return;

    final limit = DateTime.now().subtract(const Duration(hours: 12));
    final since = _since == null || _since!.isBefore(limit) ? limit : _since!;
    _connection = _relay
        .listen(
          [for (final channel in channels) channel.topic],
          // The relay counts in whole seconds.
          since: since.subtract(const Duration(seconds: 5)),
          onConnected: () {
            if (run != _run) return;
            _failures = 0;
            _isConnected = true;
            notifyListeners();
            unawaited(_resendOldMessages());
          },
        )
        .listen(
          (message) => _incoming = _incoming.then((_) => _receive(message)),
          onError: (Object e) {
            if (e is! TimeoutException) logger.log('Friends offline', error: e);
            // After an error nothing more comes, even if it is not closed.
            unawaited(_connection?.cancel());
            _scheduleReconnect(run);
          },
          onDone: () => _scheduleReconnect(run),
          cancelOnError: false,
        );
  }

  void _scheduleReconnect(int run) {
    if (run != _run || _connection == null) return;
    _connection = null;
    if (_isConnected) {
      _isConnected = false;
      notifyListeners();
    }
    if (!_shouldRun) return;
    final factor = 1 << (_failures++).clamp(0, 5);
    _reconnectTimer = Timer(_retryDelay * factor, () {
      if (run == _run && _shouldRun) unawaited(_connect());
    });
  }

  Future<SecureChannel> _channelOf(Friend friend) async =>
      _channels[friend.id] ??= await SecureChannel.fromSecret(
        base64Url.decode(friend.secret),
      );

  // --------------------------------------------------------------- pairing

  /// Creates a code for one friend. It works once and for twelve hours.
  Future<String> createInvite() async {
    final invite = _Invite(
      code: createInviteCode(),
      isMine: true,
      createdAt: DateTime.now(),
      seed: (await PairingKeys.create()).seed,
    );
    _invite = invite;
    await _save();
    await _reconnect();
    return invite.code;
  }

  Future<void> cancelInvite() async {
    _invite = null;
    await _save();
    await _reconnect();
  }

  /// Uses a friend's code. The friend is added once their phone answers.
  Future<void> join(String code) async {
    final keys = await PairingKeys.create();
    _invite = _Invite(
      code: code,
      isMine: false,
      createdAt: DateTime.now(),
      seed: keys.seed,
    );
    await _save();
    await _reconnect();
    final channel = await SecureChannel.fromInvite(code);
    await _relay.publish(
      channel.topic,
      await channel.seal({
        'from': _myId,
        'kind': 'join',
        'key': keys.publicKey,
        'name': _myName,
      }),
    );
  }

  Future<void> _receivePairing(Map<String, dynamic> message) async {
    final invite = _invite;
    final from = message['from'];
    final key = message['key'];
    if (invite == null || from is! String || key is! String) return;
    final expected = invite.isMine ? 'join' : 'welcome';
    if (message['kind'] != expected) return;
    if (!invite.isMine && message['to'] != _myId) return;

    final keys = await PairingKeys.restore(invite.seed);
    final secret = await keys.agree(key, invite.code);
    if (invite.isMine) {
      final channel = await SecureChannel.fromInvite(invite.code);
      await _relay.publish(
        channel.topic,
        await channel.seal({
          'from': _myId,
          'to': from,
          'kind': 'welcome',
          'key': keys.publicKey,
          'name': _myName,
        }),
      );
    }

    final name = message['name']?.toString().trim() ?? '';
    _channels.remove(from);
    _friends = [
      ..._friends.where((friend) => friend.id != from),
      Friend(
        id: from,
        name: name.isEmpty
            ? 'Friend'
            : name.substring(0, name.length.clamp(0, 30)),
        secret: secret,
        // Pairing again, for example after a new phone, keeps the chat.
        messages: friend(from)?.messages ?? const [],
      ),
    ];
    // The first one to use the code gets it. From now on it is worthless.
    _invite = null;
    await _save();
    // Not awaited, as this runs inside the connection it closes.
    unawaited(_reconnect());
  }

  /// Forgets the friend, the chat and its key. Nothing they send arrives.
  Future<void> removeFriend(String id) async {
    _friends = _friends.where((friend) => friend.id != id).toList();
    _channels.remove(id);
    await _save();
    await _reconnect();
  }

  // -------------------------------------------------------------- messages

  Future<void> sendText(String friendId, String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return Future.value();
    return _send(
      friendId,
      MessageKind.text,
      text: trimmed.length > maxTextLength
          ? trimmed.substring(0, maxTextLength)
          : trimmed,
    );
  }

  Future<void> sendSong(String friendId, Map song) =>
      _send(friendId, MessageKind.song, songs: [song]);

  Future<void> sendPlaylist(String friendId, String title, List<Map> songs) =>
      _send(
        friendId,
        MessageKind.playlist,
        text: title,
        songs: songs.take(maxSongsInPlaylist).toList(),
      );

  Future<void> _send(
    String friendId,
    MessageKind kind, {
    String text = '',
    List<Map> songs = const [],
  }) async {
    final message = ChatMessage(
      id: randomId(),
      isMine: true,
      kind: kind,
      sentAt: DateTime.now(),
      text: text,
      songs: songs.map(compactSong).map(expandSong).nonNulls.toList(),
    );
    _updateFriend(
      friendId,
      (friend) => friend.copyWith(messages: _withMessage(friend, message)),
    );
    await _transmit(friendId, message);
  }

  /// Sends again what the friend's phone did not confirm.
  Future<void> _resendOldMessages() async {
    final now = DateTime.now();
    for (final friend in _friends) {
      for (final message in friend.messages) {
        final lastTry = message.lastTry;
        final isDue = lastTry == null || now.difference(lastTry) > _resendAfter;
        if (message.isMine &&
            !message.isDelivered &&
            isDue &&
            now.difference(message.sentAt) < _giveUpAfter) {
          await _transmit(friend.id, message);
        }
      }
    }
  }

  Future<void> retry(String friendId, String messageId) async {
    final message = friend(friendId)?.messages
        .where((message) => message.id == messageId)
        .firstOrNull;
    if (message != null) await _transmit(friendId, message);
  }

  Future<void> _transmit(String friendId, ChatMessage message) async {
    final sent = await _post(friendId, {
      'kind': message.kind.name,
      'id': message.id,
      'at': message.sentAt.millisecondsSinceEpoch,
      if (message.text.isNotEmpty) 'text': message.text,
      if (message.songs.isNotEmpty)
        'songs': message.songs.map(compactSong).toList(),
    });
    if (!sent) return;
    _updateFriend(
      friendId,
      (friend) => friend.copyWith(
        messages: [
          for (final other in friend.messages)
            if (other.id == message.id)
              other.copyWith(lastTry: DateTime.now())
            else
              other,
        ],
      ),
    );
  }

  /// Sends a signal for listening together. It is not stored or repeated.
  Future<bool> sendSignal(String friendId, Map<String, dynamic> data) =>
      _post(friendId, {'kind': 'signal', 'data': data});

  Future<bool> _post(String friendId, Map<String, dynamic> content) async {
    final target = friend(friendId);
    if (target == null) return false;
    try {
      final channel = await _channelOf(target);
      final sealed = await channel.seal({'from': _myId, ...content});
      const size = RelayClient.maxBodyLength - 40;
      if (sealed.length <= size) {
        await _relay.publish(channel.topic, sealed);
        return true;
      }
      // Long playlists travel in pieces.
      final id = randomId(6);
      final count = (sealed.length / size).ceil();
      for (var i = 0; i < count; i++) {
        final end = (i + 1) * size;
        await _relay.publish(
          channel.topic,
          '#$id.$i.$count.'
          '${sealed.substring(i * size, end > sealed.length ? sealed.length : end)}',
        );
      }
      return true;
    } catch (e, stackTrace) {
      logger.log('Message not sent', error: e, stackTrace: stackTrace);
      return false;
    }
  }

  // --------------------------------------------------------------- receive

  Future<void> _receive(RelayMessage message) async {
    try {
      if (!_seenRelayIds.add(message.id)) return;
      if (_seenRelayIds.length > 2000) {
        _seenRelayIds.remove(_seenRelayIds.first);
      }
      if (_since == null || message.time.isAfter(_since!)) {
        _since = message.time;
      }

      final body = _assemble(message);
      if (body == null) return;

      for (final friend in _friends) {
        final channel = await _channelOf(friend);
        if (channel.topic != message.topic) continue;
        final content = await channel.open(body);
        // Everything in a mailbox is seen by both sides, own messages too.
        if (content == null || content['from'] != friend.id) return;
        await _receiveFrom(friend.id, content, message.time);
        return;
      }

      final invite = _invite;
      if (invite == null) return;
      final channel = await SecureChannel.fromInvite(invite.code);
      if (channel.topic != message.topic) return;
      final content = await channel.open(body);
      if (content != null && content['from'] != _myId) {
        await _receivePairing(content);
      }
    } catch (e, stackTrace) {
      logger.log('Message not read', error: e, stackTrace: stackTrace);
    }
  }

  /// Returns the whole text once all of its pieces are here.
  String? _assemble(RelayMessage message) {
    final body = message.body;
    if (!body.startsWith('#')) return body;
    final match = RegExp(r'^#([\w-]{1,20})\.(\d{1,2})\.(\d{1,2})\.')
        .firstMatch(body);
    if (match == null) return null;
    final index = int.parse(match.group(2)!);
    final count = int.parse(match.group(3)!);
    if (count < 1 || count > 20 || index >= count) return null;

    final key = '${message.topic}/${match.group(1)}';
    if (_parts.length > 20) _parts.remove(_parts.keys.first);
    final parts = _parts.putIfAbsent(key, () => List.filled(count, null));
    if (parts.length != count) return null;
    parts[index] = body.substring(match.end);
    if (parts.contains(null)) return null;
    _parts.remove(key);
    return parts.join();
  }

  Future<void> _receiveFrom(
    String friendId,
    Map<String, dynamic> content,
    DateTime time,
  ) async {
    switch (content['kind']) {
      case 'receipt':
        final ids = content['ids'];
        if (ids is! List) return;
        _updateFriend(
          friendId,
          (friend) => friend.copyWith(
            messages: [
              for (final message in friend.messages)
                if (message.isMine && ids.contains(message.id))
                  message.copyWith(isDelivered: true)
                else
                  message,
            ],
          ),
        );
      case 'signal':
        final data = content['data'];
        // The relay's clock and this one may differ a little.
        final isFresh = DateTime.now().difference(time).abs() < _signalLifetime;
        final sender = friend(friendId);
        if (data is Map && isFresh && sender != null) {
          _signals.add((friend: sender, data: Map<String, dynamic>.from(data)));
        }
      default:
        final message = ChatMessage.fromMap({
          'id': content['id'],
          'isMine': false,
          'kind': content['kind'],
          'sentAt': content['at'],
          'text': _limited(content['text']),
          'songs': content['songs'],
        });
        if (message == null) return;
        _confirm(friendId, message.id);
        final current = friend(friendId);
        if (current == null ||
            current.messages.any((other) => other.id == message.id)) {
          return;
        }
        final isOpen = openChatId == friendId;
        _updateFriend(
          friendId,
          (friend) => friend.copyWith(
            messages: _withMessage(friend, message),
            unread: isOpen ? 0 : friend.unread + 1,
          ),
        );
        if (!isOpen) _arrivals.add((current, message));
    }
  }

  String _limited(dynamic text) {
    final value = text?.toString() ?? '';
    return value.length > maxTextLength
        ? value.substring(0, maxTextLength)
        : value;
  }

  /// Confirms messages in one go, as the relay limits how many are sent a day.
  void _confirm(String friendId, String messageId) {
    _pendingReceipts.putIfAbsent(friendId, () => {}).add(messageId);
    _receiptTimer ??= Timer(const Duration(milliseconds: 1200), () {
      _receiptTimer = null;
      final receipts = Map.of(_pendingReceipts);
      _pendingReceipts.clear();
      for (final MapEntry(:key, :value) in receipts.entries) {
        unawaited(_post(key, {'kind': 'receipt', 'ids': value.toList()}));
      }
    });
  }

  List<ChatMessage> _withMessage(Friend friend, ChatMessage message) {
    final messages = [...friend.messages, message]
      ..sort((a, b) => a.sentAt.compareTo(b.sentAt));
    return messages.length > _maxStoredMessages
        ? messages.sublist(messages.length - _maxStoredMessages)
        : messages;
  }

  void markRead(String friendId) {
    if ((friend(friendId)?.unread ?? 0) == 0) return;
    _updateFriend(friendId, (friend) => friend.copyWith(unread: 0));
  }

  void _updateFriend(String id, Friend Function(Friend friend) update) {
    _friends = [
      for (final friend in _friends)
        if (friend.id == id) update(friend) else friend,
    ];
    unawaited(_save());
  }

  Future<void> _save() {
    notifyListeners();
    final value = <String, dynamic>{
      'myId': _myId,
      'myName': _myName,
      'friends': [for (final friend in _friends) friend.toMap()],
      'invite': _invite?.toMap(),
      'since': _since?.millisecondsSinceEpoch,
    };
    return _saving = _saving.then((_) => _storage.write(value)).catchError((
      Object e,
      StackTrace stackTrace,
    ) {
      logger.log('Friends not saved', error: e, stackTrace: stackTrace);
    });
  }

  @override
  void dispose() {
    _shouldRun = false;
    _receiptTimer?.cancel();
    _reconnectTimer?.cancel();
    _run++;
    unawaited(_connection?.cancel());
    unawaited(_signals.close());
    unawaited(_arrivals.close());
    super.dispose();
  }
}

class _Invite {
  const _Invite({
    required this.code,
    required this.isMine,
    required this.createdAt,
    required this.seed,
  });

  static _Invite? fromMap(Map map) {
    final createdAt = map['createdAt'];
    if (map['code'] is! String || map['seed'] is! String || createdAt is! int) {
      return null;
    }
    return _Invite(
      code: map['code'] as String,
      isMine: map['isMine'] == true,
      createdAt: DateTime.fromMillisecondsSinceEpoch(createdAt),
      seed: map['seed'] as String,
    );
  }

  final String code;
  final bool isMine;
  final DateTime createdAt;
  final String seed;

  bool get isExpired =>
      DateTime.now().difference(createdAt) > FriendsService._inviteLifetime;

  Map<String, dynamic> toMap() => {
    'code': code,
    'isMine': isMine,
    'createdAt': createdAt.millisecondsSinceEpoch,
    'seed': seed,
  };
}
