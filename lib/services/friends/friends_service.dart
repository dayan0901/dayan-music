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

import 'package:crypto/crypto.dart' show sha256;
import 'package:flutter/foundation.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:musify/main.dart' show logger;
import 'package:musify/services/friends/friend_crypto.dart';
import 'package:musify/services/friends/friend_files.dart';
import 'package:musify/services/friends/friend_models.dart';
import 'package:musify/services/friends/relay_client.dart';
import 'package:musify/services/friends/relay_pool.dart';
import 'package:musify/services/friends/web_friend_files.dart';
import 'package:musify/services/io_service.dart';
import 'package:musify/utilities/platform_utils.dart';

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
  files: isWeb
      ? const WebFriendFiles()
      : FriendFileStore(() => '$applicationDirPath/friends'),
  relay: const String.fromEnvironment('DAYAN_RELAY') == ''
      ? RelayPool()
      // A test server can be set when building the app.
      : RelayClient(server: const String.fromEnvironment('DAYAN_RELAY')),
);

enum FileResult { done, asked, failed }

/// A signal for listening together, which is not part of the chat.
typedef FriendSignal = ({Friend friend, Map<String, dynamic> data});

/// Chats between two phones. Every message is sealed on this phone and can
/// only be opened by the friend.
class FriendsService extends ChangeNotifier {
  FriendsService({
    required this._storage,
    required this._relay,
    this.files = const FriendFileStore(_noFolder),
    this._retryDelay = const Duration(seconds: 3),
    this.joinEvery = const Duration(seconds: 12),
  }) {
    final stored = _storage.read();
    _myId = stored?['myId'] is String ? stored!['myId'] as String : randomId();
    _myName = stored?['myName']?.toString() ?? '';
    _myPicture = readPicture(stored?['myPicture']);
    final friends = stored?['friends'];
    if (friends is List) {
      _friends = friends.map(Friend.fromMap).nonNulls.toList();
    }
    final invite = stored?['invite'];
    if (invite is Map) _invite = _Invite.fromMap(invite);
    final used = stored?['used'];
    if (used is Map) _used = _Invite.fromMap(used);
    final since = stored?['since'];
    if (since is int) _since = DateTime.fromMillisecondsSinceEpoch(since);
  }

  final FriendStorage _storage;
  final Relay _relay;

  /// Photos and recordings on this phone.
  final FriendFileStore files;

  static String _noFolder() => throw StateError('No folder for files');

  final Duration _retryDelay;

  /// How often a phone that wants to join knocks again.
  final Duration joinEvery;

  static const maxFriends = 20;
  static const maxSongsInPlaylist = 200;
  static const maxTextLength = 1000;
  static const _maxStoredMessages = 300;

  /// Messages the friend's phone did not confirm are sent again after this
  /// time, whenever the app connects.
  static const _resendAfter = Duration(minutes: 30);
  static const _giveUpAfter = Duration(days: 14);
  static const _inviteLifetime = Duration(hours: 12);

  /// A signal older than this no longer says anything about the present.
  static const _signalLifetime = Duration(seconds: 90);

  late final String _myId;
  String _myName = '';
  Uint8List? _myPicture;
  List<Friend> _friends = const [];
  _Invite? _invite;

  /// The last code that was used, to answer the friend again if our first
  /// answer got lost.
  _Invite? _used;
  Timer? _joinTimer;
  Timer? _outboxTimer;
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
    await _sendCards();
  }

  /// The small picture friends see next to the name. Null takes it away.
  Future<void> setPicture(Uint8List? picture) async {
    if (picture != null && picture.length > maxCardPictureBytes) return;
    _myPicture = picture;
    await _save();
    await _sendCards();
  }

  /// Changes with the name and the picture.
  String get _cardVersion => sha256
      .convert([...utf8.encode(_myName), 0, ...?_myPicture])
      .toString()
      .substring(0, 12);

  static const _maxCardTries = 6;
  final Map<String, DateTime> _cardSentAt = {};

  /// Tells friends the user's name and picture, until their phones have them.
  /// A name alone was already exchanged when they became friends.
  Future<void> _sendCards() async {
    if (_connection == null) return;
    final version = _cardVersion;
    for (final friend in _friends) {
      if (_myPicture == null && friend.cardVersion == null) continue;
      final tries = friend.cardVersion == version ? friend.cardTries : 0;
      final last = _cardSentAt['${friend.id}/$version'];
      if (tries >= _maxCardTries ||
          (last != null &&
              DateTime.now().difference(last) < const Duration(minutes: 20))) {
        continue;
      }
      _cardSentAt['${friend.id}/$version'] = DateTime.now();
      final isSent = await _post(friend.id, {
        'kind': 'card',
        'version': version,
        'name': _myName,
        if (_myPicture != null) 'picture': base64Encode(_myPicture!),
      });
      if (!isSent) {
        _cardSentAt.remove('${friend.id}/$version');
        continue;
      }
      _updateFriend(
        friend.id,
        (friend) =>
            friend.cardVersion == version &&
                friend.cardTries == Friend.cardArrived
            ? friend
            : friend.copyWith(cardVersion: version, cardTries: tries + 1),
      );
    }
  }

  // ------------------------------------------------------------- connection

  /// Connects while there is someone to hear from. Without friends the app
  /// never contacts the relay.
  Future<void> start() async {
    _shouldRun = true;
    if (_connection == null) await _connect();
  }

  /// Connects anew. While an app sleeps its connections die without a sign.
  Future<void> refresh() async {
    _shouldRun = true;
    await _reconnect();
  }

  Future<void> stop() async {
    _shouldRun = false;
    await _disconnect();
  }

  Future<void> _disconnect() async {
    _run++;
    _reconnectTimer?.cancel();
    _joinTimer?.cancel();
    _outboxTimer?.cancel();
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
    if (_used?.isExpired ?? false) _used = null;

    final channels = <SecureChannel>[
      for (final friend in _friends) await _channelOf(friend),
      if (_invite != null) await SecureChannel.fromInvite(_invite!.code),
      if (_used != null) await SecureChannel.fromInvite(_used!.code),
    ];
    if (channels.isEmpty || run != _run || !_shouldRun) return;

    final limit = DateTime.now().subtract(const Duration(hours: 12));
    // Relays may have been unreachable while others were not, and messages
    // that were seen before are recognised.
    final last = _since?.subtract(const Duration(minutes: 10));
    final since = last == null || last.isBefore(limit) ? limit : last;
    _connection = _relay
        .listen(
          [for (final channel in channels) channel.topic],
          since: since,
          onConnected: () {
            if (run != _run) return;
            _failures = 0;
            _isConnected = true;
            notifyListeners();
            unawaited(_resendOldMessages());
            unawaited(_sendCards());
          },
          onDisconnected: () {
            if (run != _run) return;
            _isConnected = false;
            notifyListeners();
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
    if (isJoining) {
      unawaited(_knock());
      _joinTimer = Timer.periodic(joinEvery, (_) => _knock());
    }
    _outboxTimer = Timer.periodic(
      const Duration(seconds: 25),
      (_) => _sendOutbox(),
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
    // Knocks as soon as it is connected, and again until there is an answer.
    _shouldRun = true;
    await _reconnect();
  }

  /// Tells the friend's phone that we have its code. Once is not enough: the
  /// friend may just be in another app, or a relay may be busy.
  Future<void> _knock() async {
    final invite = _invite;
    if (invite == null || invite.isMine) return;
    try {
      final keys = await PairingKeys.restore(invite.seed);
      final channel = await SecureChannel.fromInvite(invite.code);
      await _relay.publish(
        channel.topic,
        await channel.seal({
          'from': _myId,
          'kind': 'join',
          'key': keys.publicKey,
          'name': _myName,
        }),
      );
      _setProblem(null);
    } catch (e, stackTrace) {
      logger.log('Knocking failed', error: e, stackTrace: stackTrace);
      _setProblem(e);
    }
  }

  /// Why the last attempt to reach a relay failed, or null.
  Object? get problem => _problem;
  Object? _problem;

  void _setProblem(Object? problem) {
    if (_problem.runtimeType == problem.runtimeType) return;
    _problem = problem;
    notifyListeners();
  }

  Future<void> _answer(_Invite invite, String to) async {
    final keys = await PairingKeys.restore(invite.seed);
    final channel = await SecureChannel.fromInvite(invite.code);
    await _relay.publish(
      channel.topic,
      await channel.seal({
        'from': _myId,
        'to': to,
        'kind': 'welcome',
        'key': keys.publicKey,
        'name': _myName,
      }),
    );
  }

  Future<void> _receivePairing(
    _Invite invite,
    Map<String, dynamic> message,
  ) async {
    final from = message['from'];
    final key = message['key'];
    if (from is! String || key is! String) return;
    final expected = invite.isMine ? 'join' : 'welcome';
    if (message['kind'] != expected) return;
    if (!invite.isMine && message['to'] != _myId) return;

    if (invite.usedBy != null) {
      // Knocking again means that our answer did not arrive. Only the phone
      // that used the code first is answered.
      if (invite.usedBy == '$from/$key') await _answer(invite, from);
      return;
    }

    final keys = await PairingKeys.restore(invite.seed);
    final secret = await keys.agree(key, invite.code);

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
        picture: friend(from)?.picture,
      ),
    ];
    // The first one to use the code gets it. For others it is worthless now.
    _invite = null;
    if (invite.isMine) _used = invite.withUser('$from/$key');
    _setProblem(null);
    await _save();
    if (invite.isMine) {
      try {
        await _answer(invite, from);
      } catch (e, stackTrace) {
        // They will knock again.
        logger.log('Answer not sent', error: e, stackTrace: stackTrace);
      }
    }
    // Not awaited, as this runs inside the connection it closes.
    unawaited(_reconnect());
  }

  /// Forgets the friend, the chat and its key. Nothing they send arrives.
  Future<void> removeFriend(String id) async {
    for (final message in friend(id)?.messages ?? const <ChatMessage>[]) {
      if (message.file != null) {
        unawaited(files.delete(message.id, isPhoto: message.isPhoto));
      }
    }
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

  /// Sends a photo or a recording. Returns false when it is too large.
  Future<bool> sendFile(
    String friendId,
    MessageKind kind,
    Uint8List bytes, {
    int seconds = 0,
    int width = 0,
    int height = 0,
  }) async {
    if (bytes.isEmpty || bytes.length > maxFriendFileBytes) return false;
    final message = ChatMessage(
      id: randomId(),
      isMine: true,
      kind: kind,
      sentAt: DateTime.now(),
      file: FriendFile(
        key: createFileKey(),
        size: bytes.length,
        seconds: seconds,
        width: width,
        height: height,
      ),
    );
    await files.save(message.id, bytes, isPhoto: message.isPhoto);
    _updateFriend(
      friendId,
      (friend) => friend.copyWith(messages: _withMessage(friend, message)),
    );
    await _transmit(friendId, message);
    return true;
  }

  /// Brings the file of [message] to a relay, unless one still has it.
  Future<ChatMessage?> _upload(String friendId, ChatMessage message) async {
    final file = message.file;
    if (file == null || file.isUploaded) return message;
    try {
      final bytes = await files.read(message.id, isPhoto: message.isPhoto);
      final address = await _relay.upload(await sealFile(bytes, file.key));
      final uploaded = message.copyWith(file: file.uploadedTo(address));
      _replaceMessage(friendId, uploaded);
      return uploaded;
    } catch (e, stackTrace) {
      logger.log('File not sent', error: e, stackTrace: stackTrace);
      return null;
    }
  }

  final Set<String> _wanted = {};

  /// Loads a photo or recording the friend sent. When no relay has it any
  /// more, the friend's phone is asked for it and it arrives later.
  Future<FileResult> download(String friendId, String messageId) async {
    final message = friend(friendId)?.messages
        .where((message) => message.id == messageId)
        .firstOrNull;
    final file = message?.file;
    if (message == null || file == null) return FileResult.failed;
    try {
      final address = file.address;
      if (address == null) throw const FileGoneException();
      final sealed = await _relay.download(
        address,
        maxBytes: maxFriendFileBytes + 1024,
      );
      final bytes = await openFile(sealed, file.key);
      await files.save(messageId, bytes, isPhoto: message.isPhoto);
      _wanted.remove(messageId);
      notifyListeners();
      return FileResult.done;
    } on FileGoneException {
      _wanted.add(messageId);
      await _post(friendId, {'kind': 'want', 'id': messageId});
      return FileResult.asked;
    } catch (e, stackTrace) {
      logger.log('File not loaded', error: e, stackTrace: stackTrace);
      return FileResult.failed;
    }
  }

  void _replaceMessage(String friendId, ChatMessage message) => _updateFriend(
    friendId,
    (friend) => friend.copyWith(
      messages: [
        for (final other in friend.messages)
          if (other.id == message.id) message else other,
      ],
    ),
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

  /// Sends what could not be sent before.
  Future<void> _sendOutbox() async {
    for (final friend in _friends) {
      for (final message in friend.messages) {
        if (message.isMine && message.lastTry == null) {
          await _transmit(friend.id, message);
        }
      }
    }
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

  final Set<String> _onTheWay = {};

  Future<void> _transmit(String friendId, ChatMessage original) async {
    // A big file may still be uploading when the outbox looks again.
    if (!_onTheWay.add(original.id)) return;
    try {
      final message = await _upload(friendId, original);
      if (message != null) await _transmitNow(friendId, message);
    } finally {
      _onTheWay.remove(original.id);
    }
  }

  Future<void> _transmitNow(String friendId, ChatMessage message) async {
    final file = message.file;
    final sent = await _post(friendId, {
      'kind': message.kind.name,
      'id': message.id,
      'at': message.sentAt.millisecondsSinceEpoch,
      if (message.text.isNotEmpty) 'text': message.text,
      if (message.songs.isNotEmpty)
        'songs': message.songs.map(compactSong).toList(),
      if (file != null) 'file': file.toMap()..remove('uploadedAt'),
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

  /// What Android needs to look for new messages while the app is closed, or
  /// null without friends. [texts] are the words it shows.
  Future<Map<String, dynamic>?> describeMailboxes(
    Map<String, String> texts,
  ) async {
    if (_friends.isEmpty) return null;
    final now = DateTime.now();
    final recent = now.subtract(const Duration(days: 2));
    final friends = <Map<String, dynamic>>[];
    for (final friend in _friends) {
      final channel = await _channelOf(friend);
      friends.add({
        'id': friend.id,
        'name': friend.name,
        'topic': channel.topic,
        'key': await channel.exportKey(),
      });
    }
    final seen = [
      for (final friend in _friends)
        for (final message in friend.messages)
          if (!message.isMine && message.sentAt.isAfter(recent)) message.id,
    ];
    return {
      'relays': defaultRelays,
      'since': (_since ?? now).millisecondsSinceEpoch ~/ 1000,
      'friends': friends,
      // Also those that were sent again.
      'seen': seen.length > 300 ? seen.sublist(seen.length - 300) : seen,
      'texts': texts,
    };
  }

  // --------------------------------------------------------------- receive

  Future<void> _receive(RelayMessage message) async {
    try {
      // The same message comes through several relays. No two messages are
      // equal, as sealing makes each one different.
      if (!_seenRelayIds.add('${message.topic}/${message.body.hashCode}')) {
        return;
      }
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

      for (final invite in [?_invite, ?_used]) {
        final channel = await SecureChannel.fromInvite(invite.code);
        if (channel.topic != message.topic) continue;
        final content = await channel.open(body);
        if (content != null && content['from'] != _myId) {
          await _receivePairing(invite, content);
        }
        return;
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
      case 'want':
        // The file is gone from the relay, and the friend wants to see it.
        final wanted = friend(friendId)?.messages
            .where(
              (message) =>
                  message.isMine &&
                  message.file != null &&
                  message.id == content['id'],
            )
            .firstOrNull;
        final isFresh =
            DateTime.now().difference(time).abs() < const Duration(hours: 12);
        if (wanted != null && isFresh) {
          await _transmit(
            friendId,
            wanted.copyWith(file: wanted.file!.withoutAddress()),
          );
        }
      case 'card':
        final name = content['name']?.toString().trim() ?? '';
        final version = content['version'];
        final before = friend(friendId);
        final picture = readPicture(content['picture']);
        if (before != null &&
            (before.name != name || !listEquals(before.picture, picture))) {
          _updateFriend(
            friendId,
            (friend) => friend.withCard(
              name.substring(0, name.length.clamp(0, 30)),
              picture,
            ),
          );
        }
        if (version is String && version.length <= 20) {
          await _post(friendId, {'kind': 'card-ok', 'version': version});
        }
      case 'card-ok':
        if (content['version'] == _cardVersion) {
          _updateFriend(
            friendId,
            (friend) => friend.copyWith(
              cardVersion: _cardVersion,
              cardTries: Friend.cardArrived,
            ),
          );
        }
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
          'file': content['file'],
        });
        if (message == null) return;
        _confirm(friendId, message.id);
        final current = friend(friendId);
        if (current == null) return;
        final known = current.messages
            .where((other) => other.id == message.id && !other.isMine)
            .firstOrNull;
        if (known != null) {
          // Sent again: a file may have a new address now.
          if (known.file != null && message.file != null) {
            _replaceMessage(friendId, known.copyWith(file: message.file));
            if (_wanted.contains(message.id)) {
              unawaited(download(friendId, message.id));
            }
          }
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
      if (_myPicture != null) 'myPicture': base64Encode(_myPicture!),
      'friends': [for (final friend in _friends) friend.toMap()],
      'invite': _invite?.toMap(),
      'used': _used?.toMap(),
      'since': _since?.millisecondsSinceEpoch,
    };
    return _saving = _saving.then((_) => _storage.write(value)).catchError((
      Object e,
      StackTrace stackTrace,
    ) {
      logger.log('Friends not saved', error: e, stackTrace: stackTrace);
    });
  }

  bool _isDisposed = false;

  /// Work that was under way may end after the service was closed.
  @override
  void notifyListeners() {
    if (!_isDisposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _isDisposed = true;
    _shouldRun = false;
    _receiptTimer?.cancel();
    _joinTimer?.cancel();
    _outboxTimer?.cancel();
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
    this.usedBy,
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
      usedBy: map['usedBy'] as String?,
    );
  }

  _Invite withUser(String user) => _Invite(
    code: code,
    isMine: isMine,
    createdAt: createdAt,
    seed: seed,
    usedBy: user,
  );

  final String code;
  final bool isMine;
  final DateTime createdAt;
  final String seed;

  /// Who joined with this code: their id and key.
  final String? usedBy;

  bool get isExpired =>
      DateTime.now().difference(createdAt) > FriendsService._inviteLifetime;

  Map<String, dynamic> toMap() => {
    'code': code,
    'isMine': isMine,
    'createdAt': createdAt.millisecondsSinceEpoch,
    'seed': seed,
    'usedBy': usedBy,
  };
}
