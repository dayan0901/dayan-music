import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:musify/services/friends/friend_crypto.dart';
import 'package:musify/services/friends/friend_models.dart';
import 'package:musify/services/friends/friends_service.dart';
import 'package:musify/services/friends/listen_together.dart';
import 'package:musify/services/friends/relay_client.dart';

class MemoryStorage implements FriendStorage {
  Map? value;

  @override
  Map? read() => value;

  // Through JSON, as only plain values survive being stored.
  @override
  Future<void> write(Map<String, dynamic> value) async =>
      this.value = jsonDecode(jsonEncode(value)) as Map;
}

class FakePlayer implements SharedPlayer {
  FakePlayer(this.now, {this.loadTime = Duration.zero});

  final DateTime Function() now;
  final Duration loadTime;
  final _changes = StreamController<void>.broadcast();
  Map? _song;
  Duration _position = Duration.zero;
  DateTime? _startedAt;
  int seeks = 0;

  @override
  Map? get song => _song;
  @override
  bool get isPlaying => _startedAt != null;
  @override
  Duration get position => _startedAt == null
      ? _position
      : _position + now().difference(_startedAt!);
  @override
  Stream<void> get changes => _changes.stream;

  @override
  Future<void> play(Map song) async {
    _song = null;
    _startedAt = null;
    await Future<void>.delayed(loadTime);
    _song = song;
    _position = Duration.zero;
    _startedAt = now();
    _changes.add(null);
  }

  @override
  Future<void> resume() async {
    _startedAt ??= now();
    _changes.add(null);
  }

  @override
  Future<void> pause() async {
    _position = position;
    _startedAt = null;
    _changes.add(null);
  }

  @override
  Future<void> seek(Duration position) async {
    seeks++;
    _position = position;
    if (_startedAt != null) _startedAt = now();
    _changes.add(null);
  }
}

Map<String, dynamic> song(String id, [String title = 'Song']) => {
  'ytid': id,
  'title': title,
  'artist': 'Artist',
  'duration': 200,
  'audioPath': '/private/path',
};

void main() {
  /// A real ntfy server, started by the test when its path is given.
  final binary = Platform.environment['DAYAN_TEST_NTFY'];

  group('invite codes', () {
    test('are found in pasted text and are never the same', () {
      final code = createInviteCode();
      expect(readInviteCode('Join me!\n${code.toLowerCase()} 🎵'), code);
      expect(readInviteCode(code.replaceAll('-', ' ')), code);
      expect(createInviteCode(), isNot(code));
      expect(readInviteCode('DAYAN-ABC'), isNull);
      expect(readInviteCode('hello'), isNull);
    });
  });

  test('songs from outside are checked and lose private details', () {
    final compact = compactSong(song('YQHsXMglC9A'));
    expect(compact.toString(), isNot(contains('private')));
    expect(expandSong(compact)!['title'], 'Song');
    expect(expandSong({'y': '../../etc', 't': 'x'}), isNull);
    expect(expandSong({'y': 'https://bad', 't': 'x'}), isNull);
  });

  test('only the right key opens a message', () async {
    final a = await SecureChannel.fromSecret(List.filled(32, 1));
    final b = await SecureChannel.fromSecret(List.filled(32, 2));
    final sealed = await a.seal({'text': 'secret words'});
    expect(sealed, isNot(contains('secret')));
    expect(await a.open(sealed), {'text': 'secret words'});
    expect(await b.open(sealed), isNull);
    expect(await a.open('nonsense'), isNull);
    expect(
      await a.open(await a.seal({'x': 'a' * 600000})),
      isNull,
      reason: 'a small message must not unpack into a huge one',
    );
  });

  group('two phones', () {
    late Process process;
    late Directory directory;
    late String server;
    final open = <FriendsService>[];

    Future<void> waitFor(bool Function() condition, [String? what]) async {
      final timeout = DateTime.now().add(const Duration(seconds: 12));
      while (!condition()) {
        if (DateTime.now().isAfter(timeout)) fail('Never happened: $what');
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    }

    FriendsService phone(MemoryStorage storage) {
      final service = FriendsService(
        storage: storage,
        relay: RelayClient(server: server),
        retryDelay: const Duration(milliseconds: 200),
      );
      open.add(service);
      return service;
    }

    setUpAll(() async {
      HttpOverrides.global = null;
      directory = await Directory.systemTemp.createTemp('dayan_relay');
      final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final port = socket.port;
      await socket.close();
      server = 'http://127.0.0.1:$port';
      process = await Process.start(binary!, [
        'serve',
        '--listen-http=127.0.0.1:$port',
        '--cache-file=${directory.path}/cache.db',
        '--visitor-request-limit-burst=1000',
      ]);
      unawaited(process.stdout.drain<void>());
      unawaited(process.stderr.drain<void>());
      for (var i = 0; i < 100; i++) {
        try {
          final response = await http.get(Uri.parse('$server/v1/health'));
          if (response.statusCode == 200) return;
        } catch (_) {}
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      fail('The relay did not start');
    });
    tearDown(() {
      for (final service in open) {
        service.dispose();
      }
      open.clear();
    });
    tearDownAll(() async {
      process.kill();
      await process.exitCode;
      await directory.delete(recursive: true);
    });

    Future<(FriendsService, FriendsService)> pair([
      MemoryStorage? first,
      MemoryStorage? second,
    ]) async {
      final anna = phone(first ?? MemoryStorage());
      final ben = phone(second ?? MemoryStorage());
      await anna.setName('Annabella');
      await ben.setName('Benjamin');
      await anna.start();
      await ben.start();
      final code = await anna.createInvite();
      await waitFor(() => anna.isConnected, 'connect');
      await ben.join(code);
      await waitFor(
        () => anna.friends.length == 1 && ben.friends.length == 1,
        'pairing',
      );
      await waitFor(() => anna.isConnected && ben.isConnected, 'reconnect');
      return (anna, ben);
    }

    test('pair with a code that then stops working', () async {
      final (anna, ben) = await pair();
      expect(anna.friends.single.name, 'Benjamin');
      expect(ben.friends.single.name, 'Annabella');
      expect(anna.friends.single.secret, ben.friends.single.secret);
      expect(anna.inviteCode, isNull);
      expect(ben.isJoining, isFalse);
    });

    test('a third person with the code gets nothing', () async {
      final anna = phone(MemoryStorage());
      await anna.start();
      final code = await anna.createInvite();
      await waitFor(() => anna.isConnected);
      final ben = phone(MemoryStorage());
      await ben.start();
      await ben.join(code);
      await waitFor(() => anna.friends.length == 1);
      final eve = phone(MemoryStorage());
      await eve.start();
      await eve.join(code);
      await Future<void>.delayed(const Duration(seconds: 1));
      expect(anna.friends, hasLength(1));
      expect(eve.friends, isEmpty);
    });

    test('send text and songs, and see when they arrived', () async {
      final (anna, ben) = await pair();
      final toBen = anna.friends.single.id;
      final fromAnna = ben.friends.single.id;
      await anna.sendText(toBen, '  Hi Ben 👋 नमस्ते  ');
      await anna.sendSong(toBen, song('YQHsXMglC9A', 'Hello'));
      await waitFor(() => ben.friend(fromAnna)!.messages.length == 2);

      final received = ben.friend(fromAnna)!.messages;
      expect(received.first.text, 'Hi Ben 👋 नमस्ते');
      expect(received.last.songs.single['title'], 'Hello');
      expect(received.every((message) => !message.isMine), isTrue);
      expect(ben.unread, 2);
      ben.markRead(fromAnna);
      expect(ben.unread, 0);
      await waitFor(
        () => anna.friend(toBen)!.messages.every((m) => m.isDelivered),
        'receipts',
      );
    });

    test('send a playlist too long for one message', () async {
      final (anna, ben) = await pair();
      final songs = [
        for (var i = 0; i < 260; i++)
          song('id${'$i'.padLeft(9, '0')}', 'Song number $i ${randomId()}'),
      ];
      await anna.sendPlaylist(anna.friends.single.id, 'Road trip', songs);
      await waitFor(() => ben.friends.single.messages.isNotEmpty, 'playlist');
      final playlist = ben.friends.single.messages.single;
      expect(playlist.text, 'Road trip');
      expect(playlist.songs, hasLength(FriendsService.maxSongsInPlaylist));
      expect(playlist.songs.last['title'], songs[199]['title']);
    });

    test('messages wait for a phone that was off', () async {
      final storage = MemoryStorage();
      final (anna, ben) = await pair(null, storage);
      await ben.stop();
      await anna.sendText(anna.friends.single.id, 'Are you there?');
      await Future<void>.delayed(const Duration(milliseconds: 300));

      final restarted = phone(storage);
      await restarted.start();
      await waitFor(() => restarted.unread == 1, 'late message');
      expect(restarted.friends.single.messages.single.text, 'Are you there?');
    });

    test('a removed friend can no longer write', () async {
      final (anna, ben) = await pair();
      await ben.removeFriend(ben.friends.single.id);
      await anna.sendText(anna.friends.single.id, 'Hello?');
      await Future<void>.delayed(const Duration(milliseconds: 800));
      expect(ben.friends, isEmpty);
      expect(ben.unread, 0);
    });

    test('the relay never sees what is said', () async {
      final (anna, ben) = await pair();
      await anna.sendText(anna.friends.single.id, 'very private');
      await waitFor(() => ben.unread == 1);
      final stored = File('${directory.path}/cache.db').readAsBytesSync();
      final text = latin1.decode(stored);
      expect(text, contains('dayan'));
      for (final word in ['very private', 'Annabella', 'Benjamin']) {
        expect(text, isNot(contains(word)));
      }
    });

    test('listen to the same song at the same moment', () async {
      final (anna, ben) = await pair();
      // Ben's clock is wrong and his connection slow.
      DateTime annaNow() => DateTime.now();
      DateTime benNow() => DateTime.now().add(const Duration(minutes: 3));
      final annaPlayer = FakePlayer(annaNow);
      final benPlayer = FakePlayer(
        benNow,
        loadTime: const Duration(milliseconds: 900),
      );
      const interval = Duration(milliseconds: 400);
      final host = ListenTogether(
        friends: anna,
        player: annaPlayer,
        now: annaNow,
        checkInterval: interval,
      );
      final guest = ListenTogether(
        friends: ben,
        player: benPlayer,
        now: benNow,
        checkInterval: interval,
      );
      addTearDown(host.dispose);
      addTearDown(guest.dispose);

      void expectInSync() => expect(
        (annaPlayer.position - benPlayer.position).inMilliseconds.abs(),
        lessThan(1000),
      );

      await annaPlayer.play(song('YQHsXMglC9A'));
      await annaPlayer.seek(const Duration(seconds: 40));
      await host.invite(anna.friends.single.id);
      await waitFor(() => guest.session?.phase == ListenPhase.invited);
      expect(benPlayer.song, isNull, reason: 'nothing starts without asking');

      await guest.accept();
      await waitFor(
        () => benPlayer.isPlaying && benPlayer.position.inSeconds > 30,
        'start',
      );
      await Future<void>.delayed(const Duration(milliseconds: 600));
      expectInSync();

      await annaPlayer.pause();
      await waitFor(() => !benPlayer.isPlaying, 'pause');
      expectInSync();

      await annaPlayer.play(song('2Vv-BfVoq4g', 'Perfect'));
      await waitFor(() => benPlayer.song?['title'] == 'Perfect', 'next song');
      await Future<void>.delayed(const Duration(milliseconds: 900));
      expectInSync();

      await annaPlayer.seek(const Duration(seconds: 100));
      await waitFor(() => benPlayer.position.inSeconds >= 99, 'seek');
      expectInSync();

      // Choosing another song ends it for the guest, and the host is told.
      await benPlayer.play(song('fJ9rUzIMcZQ'));
      await waitFor(() => guest.session == null && host.session == null);
      expect(benPlayer.song!['ytid'], 'fJ9rUzIMcZQ');
    });

    test('listening together sends little while nothing changes', () async {
      final (anna, ben) = await pair();
      final player = FakePlayer(DateTime.now);
      const interval = Duration(milliseconds: 100);
      final host = ListenTogether(
        friends: anna,
        player: player,
        checkInterval: interval,
      );
      final guest = ListenTogether(
        friends: ben,
        player: FakePlayer(DateTime.now),
        checkInterval: interval,
      );
      addTearDown(host.dispose);
      addTearDown(guest.dispose);
      await player.play(song('YQHsXMglC9A'));
      await host.invite(anna.friends.single.id);
      await waitFor(() => guest.session != null);
      await guest.accept();
      await waitFor(() => host.isActive);
      await Future<void>.delayed(const Duration(milliseconds: 800));
      var signals = 0;
      final count = ben.signals.listen((_) => signals++);
      addTearDown(count.cancel);
      await Future<void>.delayed(const Duration(seconds: 3));
      expect(signals, 0);
    });
  }, skip: binary == null ? 'Set DAYAN_TEST_NTFY to run' : false);
}
