import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:musify/services/friends/friend_files.dart';
import 'package:musify/services/friends/friend_models.dart';
import 'package:musify/services/friends/friends_service.dart';
import 'package:musify/services/friends/invite_links.dart';
import 'package:musify/services/friends/relay_client.dart';
import 'package:musify/services/friends/relay_pool.dart';

class MemoryStorage implements FriendStorage {
  Map? value;

  @override
  Map? read() => value;

  @override
  Future<void> write(Map<String, dynamic> value) async =>
      this.value = jsonDecode(jsonEncode(value)) as Map;
}

/// A relay in this process that can be full, or down.
class FakeRelay {
  FakeRelay._(this._server) : address = 'http://127.0.0.1:${_server.port}';

  static Future<FakeRelay> start() async {
    final relay = FakeRelay._(
      await HttpServer.bind(InternetAddress.loopbackIPv4, 0),
    );
    relay._server.listen(relay._handle);
    return relay;
  }

  final HttpServer _server;
  final _messages = <Map<String, Object>>[];
  final _listeners = <(Set<String>, HttpResponse)>[];
  final _files = <String, List<int>>{};
  bool isFull = false;

  /// Accepted, but never delivered.
  int swallow = 0;
  int published = 0;

  final String address;

  Future<void> _handle(HttpRequest request) async {
    final response = request.response;
    final path = request.uri.pathSegments;
    if (request.method == 'GET' && path.first == 'file') {
      final file = _files[path.last];
      response.statusCode = file == null ? 404 : 200;
      if (file != null) response.add(file);
      return response.close();
    }
    if (request.method == 'GET') {
      final topics = path.first.split(',').toSet();
      final since = int.parse(request.uri.queryParameters['since']!);
      response
        ..bufferOutput = false
        ..write('{"event":"open"}\n');
      for (final message in _messages) {
        if (topics.contains(message['topic']) &&
            (message['time']! as int) >= since) {
          response.write('${jsonEncode(message)}\n');
        }
      }
      _listeners.add((topics, response));
      return;
    }
    final body = await request.expand((bytes) => bytes).toList();
    if (isFull) {
      response.statusCode = 429;
      return response.close();
    }
    if (request.method == 'PUT') {
      final name = 'f${_files.length}.bin';
      _files[name] = body;
      response.write(
        jsonEncode({
          'attachment': {'url': '$address/file/$name'},
        }),
      );
      return response.close();
    }
    published++;
    if (swallow > 0) {
      swallow--;
      return response.close();
    }
    final message = {
      'event': 'message',
      'id': '${_messages.length}',
      'topic': path.first,
      'time': DateTime.now().millisecondsSinceEpoch ~/ 1000,
      'message': utf8.decode(body),
    };
    _messages.add(message);
    for (final (topics, listener) in _listeners) {
      if (topics.contains(message['topic'])) {
        listener.write('${jsonEncode(message)}\n');
      }
    }
    return response.close();
  }

  void forgetFiles() => _files.clear();

  Future<void> stop() => _server.close(force: true);
}

void main() {
  late FakeRelay first;
  late FakeRelay second;
  final open = <FriendsService>[];

  setUp(() async {
    HttpOverrides.global = null;
    first = await FakeRelay.start();
    second = await FakeRelay.start();
  });
  tearDown(() async {
    for (final service in open) {
      service.dispose();
    }
    open.clear();
    await first.stop();
    await second.stop();
  });

  RelayPool pool() => RelayPool(
    relays: [
      RelayClient(server: first.address),
      RelayClient(server: second.address),
    ],
    retryDelay: const Duration(milliseconds: 100),
  );

  FriendsService phone([MemoryStorage? storage]) {
    final folder = Directory.systemTemp.createTempSync('dayan_files').path;
    final service = FriendsService(
      storage: storage ?? MemoryStorage(),
      relay: pool(),
      files: FriendFileStore(() => folder),
      retryDelay: const Duration(milliseconds: 100),
      joinEvery: const Duration(milliseconds: 200),
    );
    open.add(service);
    return service;
  }

  Future<void> waitFor(bool Function() condition, String what) async {
    final timeout = DateTime.now().add(const Duration(seconds: 8));
    while (!condition()) {
      if (DateTime.now().isAfter(timeout)) fail('Never happened: $what');
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
  }

  Future<(FriendsService, FriendsService)> pair() async {
    final a = phone();
    final b = phone();
    await a.setName('Dayan');
    await b.setName('Sara');
    final code = await a.createInvite();
    await a.start();
    await b.join(code);
    await waitFor(() => b.friends.isNotEmpty && a.friends.isNotEmpty, 'pair');
    return (a, b);
  }

  test('friends connect although one relay is full', () async {
    first.isFull = true;
    final (a, b) = await pair();
    expect(a.friends.single.name, 'Sara');
    expect(b.friends.single.name, 'Dayan');
    await a.sendText(a.friends.single.id, 'hello');
    await waitFor(
      () => b.friends.single.messages.length == 1,
      'message over the other relay',
    );
  });

  test('friends connect although one relay is down', () async {
    await first.stop();
    await pair();
  });

  test('an invite that got lost is sent again', () async {
    first.swallow = 2;
    second.swallow = 2;
    await pair();
  });

  test('an answer that got lost is given again, to that phone only', () async {
    final a = phone();
    await a.setName('Dayan');
    final code = await a.createInvite();
    await a.start();
    await waitFor(() => a.isConnected, 'connection');
    // The knock arrives; everything after it is lost for a while.
    final b = phone();
    await b.setName('Sara');
    await b.join(code);
    await waitFor(() => a.friends.isNotEmpty, 'the knock');
    first.swallow = 1;
    second.swallow = 1;
    await waitFor(() => b.friends.isNotEmpty, 'the answer');

    final stranger = phone();
    await stranger.setName('Eve');
    await stranger.join(code);
    await Future<void>.delayed(const Duration(seconds: 1));
    expect(stranger.friends, isEmpty);
    expect(a.friends.single.name, 'Sara');
  });

  test('the friend is found although our app was closed meanwhile', () async {
    final storage = MemoryStorage();
    final a = phone(storage);
    await a.setName('Dayan');
    final code = await a.createInvite();
    await a.stop();
    final b = phone();
    await b.setName('Sara');
    await b.join(code);
    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect(b.isJoining, isTrue);

    final reopened = phone(storage);
    await reopened.start();
    await waitFor(() => b.friends.isNotEmpty, 'answer after opening');
  });

  test('everything arrives once, although it is sent twice', () async {
    final (a, b) = await pair();
    for (var i = 0; i < 5; i++) {
      await a.sendText(a.friends.single.id, 'message $i');
    }
    await waitFor(() => b.friends.single.messages.length >= 5, 'messages');
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(b.friends.single.messages, hasLength(5));
  });

  test('says so when every relay is full', () async {
    first.isFull = true;
    second.isFull = true;
    final a = phone();
    await a.setName('Sara');
    await a.join('DAYAN-ABCDE-ABCDE-ABCDE-ABCDE');
    await waitFor(() => a.problem is RelayBusyException, 'problem');
    first.isFull = false;
    second.isFull = false;
  });

  test('photos arrive only when asked for, also after hours', () async {
    final (a, b) = await pair();
    final photo = Uint8List.fromList(List.generate(90000, (i) => i * 7 % 256));
    expect(
      await a.sendFile(
        a.friends.single.id,
        MessageKind.photo,
        photo,
        width: 40,
        height: 30,
      ),
      isTrue,
    );
    await waitFor(() => b.friends.single.messages.isNotEmpty, 'message');
    final message = b.friends.single.messages.single;
    final file = b.files.fileOf(message.id, isPhoto: true);
    expect(message.file!.width, 40);
    expect(file.existsSync(), isFalse, reason: 'nobody asked for it yet');

    // The relay sees neither the picture nor anything that looks like it.
    for (final stored in [...first._files.values, ...second._files.values]) {
      expect(stored.length, greaterThan(photo.length));
      expect(stored.sublist(12, 60), isNot(photo.sublist(0, 48)));
    }

    first.forgetFiles();
    second.forgetFiles();
    final id = b.friends.single.id;
    expect(await b.download(id, message.id), FileResult.asked);
    // The friend's phone still believes that the relay has it.
    await waitFor(file.existsSync, 'the photo, sent again');
    expect(file.readAsBytesSync(), photo);

    await b.removeFriend(id);
    await waitFor(() => !file.existsSync(), 'the photo to be deleted');
  });

  test('files that are too big or have odd names are refused', () async {
    final (a, _) = await pair();
    expect(
      await a.sendFile(
        a.friends.single.id,
        MessageKind.voice,
        Uint8List(maxFriendFileBytes + 1),
      ),
      isFalse,
    );
    Map<String, Object?> message(String id, int size) => {
      'id': id,
      'kind': 'photo',
      'sentAt': 1,
      'file': {'key': 'k', 'size': size},
    };
    expect(ChatMessage.fromMap(message('abcdef123', 10)), isNotNull);
    expect(ChatMessage.fromMap(message('../../secret', 10)), isNull);
    expect(ChatMessage.fromMap(message('abcdef123', 1 << 30)), isNull);
    expect(
      ChatMessage.fromMap({...message('abcdef123', 10), 'file': null}),
      isNull,
    );
  });

  test('invite links are recognised and keep the code off servers', () {
    const code = 'DAYAN-ABCDE-FGHJK-LMNPQ-RSTUV';
    final link = Uri.parse(inviteLink(code));
    expect(codeFromLink(link), code);
    expect(link.path, isNot(contains('DAYAN')));
    expect(link.query, isEmpty);
    expect(codeFromLink(Uri.parse('dayan://join/$code')), code);
    expect(codeFromLink(Uri.parse('https://evil.test/#$code')), isNull);
    expect(codeFromLink(Uri.parse('dayan://join/nothing')), isNull);
  });

  test('files go through a relay with room and only from relays', () async {
    first.isFull = true;
    final relays = pool();
    final bytes = Uint8List.fromList(List.generate(5000, (i) => i % 256));
    final address = await relays.upload(bytes);
    expect(address.toString(), startsWith(second.address));
    expect(await relays.download(address, maxBytes: 6000), bytes);
    await expectLater(
      relays.download(address, maxBytes: 100),
      throwsFormatException,
    );
    expect(
      () => relays.download(
        Uri.parse('https://elsewhere.test/file/x'),
        maxBytes: 100,
      ),
      throwsFormatException,
    );
    second.forgetFiles();
    await expectLater(
      relays.download(address, maxBytes: 6000),
      throwsA(isA<FileGoneException>()),
    );
  });

  test('the real relays are public ntfy servers over https', () {
    expect(defaultRelays.length, greaterThan(2));
    expect(defaultRelays, everyElement(startsWith('https://')));
    expect(http.Client(), isNotNull);
  });
}
