import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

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

/// A phone that needs time to load and to jump, and whose player at first says
/// it is further than what can be heard, as real ones do.
class FakePlayer implements SharedPlayer {
  FakePlayer(
    this.now, {
    this.loadTime = Duration.zero,
    this.seekTime = Duration.zero,
    this.lateStart = Duration.zero,
    this.canChangePace = true,
  });

  final DateTime Function() now;
  final Duration loadTime;
  final Duration seekTime;
  final Duration lateStart;
  final _changes = StreamController<void>.broadcast();
  Map? _song;
  Duration _position = Duration.zero;
  DateTime? _startedAt;
  DateTime? _loadedAt;
  double _pace = 1;
  int seeks = 0;
  final paces = <double>[];
  final prepared = <String>[];

  /// How often loading fails before it works.
  int failures = 0;

  @override
  bool couldNotLoad = false;
  @override
  final bool canChangePace;
  @override
  Map? nextSong;
  @override
  Duration? get duration => const Duration(seconds: 200);
  @override
  Map? get song => _song;
  @override
  bool get isPlaying => _startedAt != null;
  @override
  bool get isStalled => false;

  /// What can be heard.
  Duration get heard {
    final startedAt = _startedAt;
    if (startedAt == null) return _position;
    final time = now().difference(startedAt);
    return time.isNegative ? _position : _position + time * _pace;
  }

  @override
  Duration get position {
    final loadedAt = _loadedAt;
    final isNew =
        loadedAt != null &&
        now().difference(loadedAt) < const Duration(milliseconds: 700);
    return isNew ? heard + lateStart : heard;
  }

  @override
  Stream<void> get changes => _changes.stream;

  void _from(Duration position, [Duration delay = Duration.zero]) {
    _position = position;
    _startedAt = now().add(delay);
  }

  @override
  Future<void> play(Map song, [Duration position = Duration.zero]) async {
    _song = null;
    _startedAt = null;
    _pace = 1;
    couldNotLoad = false;
    await Future<void>.delayed(loadTime);
    if (failures > 0) {
      failures--;
      couldNotLoad = true;
      return;
    }
    _song = song;
    _from(position);
    _loadedAt = now();
    _changes.add(null);
  }

  @override
  Map? chosenSong;
  @override
  List<Map> songsAfter = const [];
  final queue = <String>[];

  /// The user taps a song, which then loads like any other.
  Future<void> tap(Map song) {
    chosenSong = song;
    _changes.add(null);
    return play(song);
  }

  @override
  Future<void> insert(List<Map> songs) {
    queue.insertAll(0, [for (final song in songs.skip(1)) song['ytid']]);
    return play(songs.first);
  }

  @override
  Future<void> enqueue(Map song, {required bool isNext}) async =>
      queue.insert(isNext ? 0 : queue.length, song['ytid']);

  @override
  Future<void> skip({required bool isBack}) =>
      play({'ytid': isBack ? 'back0000000' : queue.removeAt(0)});

  @override
  void prepare(Map song) => prepared.add(song['ytid'] as String);

  @override
  Future<void> resume() async {
    if (_startedAt == null) _from(_position);
    _changes.add(null);
  }

  @override
  Future<void> pause() async {
    _position = heard;
    _startedAt = null;
    _changes.add(null);
  }

  @override
  Future<void> seek(Duration position) async {
    seeks++;
    _startedAt == null ? _position = position : _from(position, seekTime);
    _changes.add(null);
  }

  @override
  Future<void> setPace(double pace) async {
    if (pace == _pace) return;
    paces.add(pace);
    if (_startedAt != null) _from(heard);
    _pace = pace;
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

  test('only small pictures are taken from outside', () {
    expect(readPicture(base64Encode(List.filled(500, 1))), isNull);
    expect(readPicture('not base64 !'), isNull);
    expect(readPicture(42), isNull);
    final large = [0xff, 0xd8, ...List.filled(maxCardPictureBytes + 9, 1)];
    expect(readPicture(base64Encode(large)), isNull);
    expect(readPicture(base64Encode(large.sublist(0, 900))), hasLength(900));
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

    Future<void> waitFor(
      bool Function() condition, [
      String? what,
      Duration patience = const Duration(seconds: 12),
    ]) async {
      final timeout = DateTime.now().add(patience);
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

    test('see the picture and the new name of each other', () async {
      final (anna, ben) = await pair();
      final picture = Uint8List.fromList([
        0xff, 0xd8, //
        for (var i = 0; i < 9000; i++) i % 251,
      ]);
      await anna.setPicture(picture);
      final fromAnna = ben.friends.single.id;
      await waitFor(() => ben.friend(fromAnna)!.picture != null, 'the picture');
      expect(ben.friend(fromAnna)!.picture, picture);
      await waitFor(
        () => anna.friends.single.cardTries == Friend.cardArrived,
        'the confirmation',
      );
      expect(ben.unread, 0);

      await anna.setName('Anna B');
      await waitFor(() => ben.friend(fromAnna)!.name == 'Anna B', 'the name');
      expect(ben.friend(fromAnna)!.picture, picture);
      await anna.setPicture(null);
      await waitFor(() => ben.friend(fromAnna)!.picture == null, 'no picture');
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

    group('listening together', () {
      late FakePlayer annaPlayer;
      late FakePlayer benPlayer;
      late ListenTogether host;
      late ListenTogether guest;
      late FriendsService anna;
      late FriendsService ben;
      final alive = <ListenTogether>{};

      void close(ListenTogether session) {
        if (alive.remove(session)) session.dispose();
      }

      tearDown(() => alive.toList().forEach(close));

      /// Ben's clock is wrong and his phone slow.
      Future<void> prepare({bool canChangePace = true}) async {
        (anna, ben) = await pair();
        DateTime benNow() => DateTime.now().add(const Duration(minutes: 3));
        annaPlayer = FakePlayer(
          DateTime.now,
          lateStart: const Duration(milliseconds: 1300),
        );
        benPlayer = FakePlayer(
          benNow,
          loadTime: const Duration(milliseconds: 900),
          seekTime: const Duration(milliseconds: 350),
          canChangePace: canChangePace,
        );
        const interval = Duration(milliseconds: 150);
        host = ListenTogether(
          friends: anna,
          player: annaPlayer,
          checkInterval: interval,
        );
        guest = ListenTogether(
          friends: ben,
          player: benPlayer,
          now: benNow,
          checkInterval: interval,
        );
        alive.addAll([host, guest]);
      }

      Future<void> start({bool canChangePace = true}) async {
        await prepare(canChangePace: canChangePace);
        await annaPlayer.play(song('YQHsXMglC9A'));
        await annaPlayer.seek(const Duration(seconds: 40));
        await host.invite(anna.friends.single.id);
        await waitFor(() => guest.session?.phase == ListenPhase.invited);
        expect(benPlayer.song, isNull, reason: 'nothing starts without asking');
        await guest.accept();
        await waitFor(() => benPlayer.isPlaying, 'start');
      }

      int apart() => (annaPlayer.heard - benPlayer.heard).inMilliseconds.abs();

      /// Together soon, and then for good.
      Future<void> expectTogether(String when, {int most = 80}) async {
        await waitFor(
          () => annaPlayer.song?['ytid'] == benPlayer.song?['ytid'],
          when,
        );
        var good = 0;
        final timeout = DateTime.now().add(const Duration(seconds: 14));
        while (good < 40) {
          if (DateTime.now().isAfter(timeout)) {
            fail('$when: still ${apart()} ms apart');
          }
          await Future<void>.delayed(const Duration(milliseconds: 50));
          good = apart() <= most ? good + 1 : 0;
        }
      }

      test('both hear the same moment', () async {
        await start();
        await expectTogether('start');

        await annaPlayer.pause();
        await waitFor(() => !benPlayer.isPlaying, 'pause');
        await expectTogether('pause', most: 30);
        await annaPlayer.resume();
        await waitFor(() => benPlayer.isPlaying, 'resume');
        await expectTogether('resume');

        await annaPlayer.play(song('2Vv-BfVoq4g', 'Perfect'));
        await expectTogether('next song');
        expect(benPlayer.song!['title'], 'Perfect');

        await annaPlayer.seek(const Duration(seconds: 100));
        await waitFor(() => benPlayer.heard.inSeconds >= 99, 'jump');
        await expectTogether('jump');

        expect(benPlayer.paces.every((pace) => (pace - 1).abs() < 0.051), true);
        await waitFor(() => benPlayer.paces.last == 1, 'normal pace');
      }, timeout: const Timeout(Duration(minutes: 2)));

      test('a player that can only jump does so seldom', () async {
        await start(canChangePace: false);
        await expectTogether('start', most: 950);
        final before = benPlayer.seeks;
        await Future<void>.delayed(const Duration(seconds: 3));
        expect(benPlayer.seeks, before);
        expect(benPlayer.paces, isEmpty);
      });

      test('a song that does not load is tried again', () async {
        await prepare();
        benPlayer.failures = 1;
        await annaPlayer.play(song('YQHsXMglC9A'));
        await host.invite(anna.friends.single.id);
        await waitFor(() => guest.session?.phase == ListenPhase.invited);
        await guest.accept();
        await waitFor(() => benPlayer.couldNotLoad, 'failure');
        await waitFor(() => benPlayer.isPlaying, 'second try');
        await expectTogether('second try');
      });

      test('the next song is looked up early', () async {
        await start();
        annaPlayer.nextSong = song('2Vv-BfVoq4g', 'Perfect');
        await waitFor(() => benPlayer.prepared.isNotEmpty, 'preparing');
        expect(benPlayer.prepared, ['2Vv-BfVoq4g']);
      });

      test('the guest can pause, and catches up afterwards', () async {
        await start();
        await expectTogether('start');
        await benPlayer.pause();
        await Future<void>.delayed(const Duration(seconds: 1));
        expect(benPlayer.isPlaying, isFalse);
        await benPlayer.resume();
        await expectTogether('after a short pause');

        // Also at the very moment of a jump.
        await annaPlayer.seek(const Duration(seconds: 90));
        await waitFor(() => benPlayer.heard.inSeconds >= 89, 'jump');
        await benPlayer.pause();
        await Future<void>.delayed(const Duration(seconds: 1));
        expect(benPlayer.isPlaying, isFalse);
        // The friend goes on with another song meanwhile.
        await annaPlayer.play(song('2Vv-BfVoq4g', 'Perfect'));
        await Future<void>.delayed(const Duration(seconds: 1));
        expect(benPlayer.isPlaying, isFalse);
        expect(guest.isActive, isTrue);
        await benPlayer.resume();
        await expectTogether('after the pause');
        expect(guest.isActive, isTrue);
      });

      test('either of them can leave, and the music goes on', () async {
        for (final (leaves, stays, isHost) in [
          (() => guest, () => host, true),
          (() => host, () => guest, false),
        ]) {
          await start();
          await expectTogether('start');
          final told = stays().farewells.first;
          await leaves().leave();
          expect(leaves().session, isNull);
          await waitFor(() => stays().session == null, 'the other is told');
          expect(await told, (isHost ? anna : ben).friends.single.id);
          expect(annaPlayer.isPlaying && benPlayer.isPlaying, isTrue);

          // From now on each goes alone.
          await annaPlayer.pause();
          await Future<void>.delayed(const Duration(milliseconds: 700));
          expect(benPlayer.isPlaying, isTrue);
          expect(benPlayer.paces.isEmpty || benPlayer.paces.last == 1, isTrue);
        }
      }, timeout: const Timeout(Duration(minutes: 2)));

      test('both choose songs', () async {
        await start();
        await expectTogether('start');
        await waitFor(() => guest.canShareChoice && host.canShareChoice);
        final deeds = <FriendDeed>[];
        final sub = host.deeds.listen(deeds.add);
        addTearDown(sub.cancel);

        // The one who follows taps a playlist: both hear it.
        benPlayer.songsAfter = [song('2Vv-BfVoq4g', 'Perfect')];
        await benPlayer.tap(song('fJ9rUzIMcZQ', 'Bohemian Rhapsody'));
        await waitFor(
          () => annaPlayer.song?['ytid'] == 'fJ9rUzIMcZQ',
          'the choice arrives',
        );
        await expectTogether('after the choice');
        expect(guest.isActive && host.isActive, isTrue);
        expect(deeds.single.wish, Wish.play);
        expect(deeds.single.song!['title'], 'Bohemian Rhapsody');
        expect(annaPlayer.queue, ['2Vv-BfVoq4g']);

        // Adding, jumping and the next song.
        expect(guest.ask(Wish.add, song: song('YQHsXMglC9A')), isTrue);
        await waitFor(() => annaPlayer.queue.length == 2, 'added');
        expect(
          guest.ask(Wish.seek, position: const Duration(seconds: 100)),
          isTrue,
        );
        await waitFor(() => annaPlayer.heard.inSeconds >= 100, 'jump');
        await expectTogether('after the jump');
        expect(benPlayer.heard.inSeconds, greaterThanOrEqualTo(100));
        expect(guest.ask(Wish.next), isTrue);
        await waitFor(() => benPlayer.song?['ytid'] == '2Vv-BfVoq4g', 'next');
        await expectTogether('after the next song');

        // The leading phone does everything itself.
        expect(host.ask(Wish.next), isFalse);
      }, timeout: const Timeout(Duration(minutes: 1)));

      test('a wish that nobody hears is given up', () async {
        await start();
        await expectTogether('start');
        await waitFor(() => guest.canShareChoice);
        close(host);
        await benPlayer.tap(song('fJ9rUzIMcZQ'));
        await Future<void>.delayed(const Duration(seconds: 3));
        expect(benPlayer.song!['ytid'], 'fJ9rUzIMcZQ');
        await waitFor(
          () => benPlayer.song?['ytid'] == 'YQHsXMglC9A',
          'back to the song of the friend',
          const Duration(seconds: 16),
        );
      }, timeout: const Timeout(Duration(minutes: 1)));

      test('feelings arrive in one message', () async {
        await start();
        await waitFor(() => guest.canShareChoice && host.canShareChoice);
        final atAnna = <Reaction>[];
        final atBen = <Reaction>[];
        final signals = <Map>[];
        final subs = [
          host.reactionStream.listen(atAnna.add),
          guest.reactionStream.listen(atBen.add),
          anna.signals.listen((signal) => signals.add(signal.data)),
        ];
        addTearDown(() async {
          for (final sub in subs) {
            await sub.cancel();
          }
        });
        for (var i = 0; i < 5; i++) {
          guest.react('❤️');
        }
        guest.react('anything else');
        await waitFor(() => atAnna.isNotEmpty);
        expect(atAnna.single, (emoji: '❤️', count: 5, isMine: false));
        expect(atBen, hasLength(5));
        expect(atBen.every((reaction) => reaction.isMine), isTrue);
        expect(signals.where((s) => s['action'] == 'react'), hasLength(1));

        // Whatever is sent, nothing else is ever shown.
        await ben.sendSignal(ben.friends.single.id, {
          'action': 'react',
          'id': guest.session!.id,
          'emojis': {'some text': 3, '🔥': 900, '😂': 'x'},
        });
        await waitFor(() => atAnna.length > 1);
        expect(atAnna.last, (emoji: '🔥', count: 8, isMine: false));
        expect(atAnna, hasLength(2));
      });

      test('with an older app, choosing another song leaves', () async {
        await prepare();
        final toBen = anna.friends.single.id;
        final signals = <Map>[];
        final sub = anna.signals.listen((signal) => signals.add(signal.data));
        addTearDown(sub.cancel);
        close(host);
        await anna.sendSignal(toBen, {'action': 'invite', 'id': 'old1'});
        await waitFor(() => guest.session?.phase == ListenPhase.invited);
        await guest.accept();
        await anna.sendSignal(toBen, {
          'action': 'state',
          'id': 'old1',
          'song': compactSong(song('YQHsXMglC9A')),
          'position': 1000,
          'isPlaying': true,
          'time': DateTime.now().millisecondsSinceEpoch,
        });
        await waitFor(() => benPlayer.isPlaying, 'start');
        expect(guest.canShareChoice, isFalse);
        expect(guest.ask(Wish.next), isFalse);
        await Future<void>.delayed(const Duration(milliseconds: 500));
        await benPlayer.tap(song('fJ9rUzIMcZQ'));
        await waitFor(() => guest.session == null);
        expect(benPlayer.song!['ytid'], 'fJ9rUzIMcZQ');
        await waitFor(() => signals.any((s) => s['action'] == 'leave'));
      });

      test('a lost goodbye is repeated, a late one harms nothing', () async {
        await start();
        await expectTogether('start');
        final friendOfBen = ben.friends.single.id;
        final friendOfAnna = anna.friends.single.id;
        final old = guest.session!.id;
        // As if the app was closed: no goodbye.
        close(guest);
        final again = guest = ListenTogether(
          friends: ben,
          player: benPlayer,
          checkInterval: const Duration(milliseconds: 150),
        );
        alive.add(again);
        expect(host.isActive, isTrue);
        await annaPlayer.seek(const Duration(seconds: 10));
        await waitFor(() => host.session == null, 'the host notices');

        await host.invite(friendOfAnna);
        await waitFor(() => again.session?.phase == ListenPhase.invited);
        await again.accept();
        await waitFor(() => host.isActive, 'second session');
        await ben.sendSignal(friendOfBen, {'action': 'leave', 'id': old});
        await Future<void>.delayed(const Duration(milliseconds: 500));
        expect(host.isActive, isTrue);
      });

      test('understands phones with a version before 6.4', () async {
        await prepare();
        await annaPlayer.play(song('YQHsXMglC9A'));
        final toAnna = ben.friends.single.id;
        final states = <Map>[];
        final sub = ben.signals.listen((signal) => states.add(signal.data));
        addTearDown(sub.cancel);
        await host.invite(anna.friends.single.id);
        await waitFor(() => states.isNotEmpty);
        close(guest);
        // Without ids and questions about the clock.
        await ben.sendSignal(toAnna, {'action': 'accept', 'time': 1000});
        await waitFor(() => host.isActive);
        await waitFor(() => states.any((s) => s['action'] == 'state'));
        final state = states.lastWhere((s) => s['action'] == 'state');
        expect(state['replyTo'], 1000);
        expect(state['song'], containsPair('y', 'YQHsXMglC9A'));
        await ben.sendSignal(toAnna, {'action': 'leave'});
        await waitFor(() => host.session == null);
      });

      test('little is sent while nothing changes', () async {
        await start();
        await expectTogether('start');
        final signals = <String>[];
        final counts = [
          for (final phone in [anna, ben])
            phone.signals.listen((s) => signals.add('${s.data['action']}')),
        ];
        await Future<void>.delayed(const Duration(seconds: 6));
        for (final count in counts) {
          await count.cancel();
        }
        expect(signals.where((action) => action != 'clock'), isEmpty);
        // At most two questions about the clock and their answers.
        expect(signals.length, lessThanOrEqualTo(4));
      });
    });
  }, skip: binary == null ? 'Set DAYAN_TEST_NTFY to run' : false);
}
