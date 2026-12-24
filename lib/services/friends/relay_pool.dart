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
import 'dart:typed_data';

import 'package:musify/services/friends/relay_client.dart';

/// Several relays used as one.
///
/// Free relays limit how much one internet address may send a day, and on
/// mobile networks thousands of phones share an address. So every phone
/// listens on all relays, and a message goes out through two that have room.
/// Relays may also be down; the others carry on.
class RelayPool implements Relay {
  RelayPool({
    List<RelayClient>? relays,
    this.copies = 2,
    this.retryDelay = const Duration(seconds: 4),
  }) : _relays =
           relays ??
           [for (final server in defaultRelays) RelayClient(server: server)];

  final List<RelayClient> _relays;

  /// How many relays get each message.
  final int copies;
  final Duration retryDelay;

  final _open = <RelayClient>{};
  final _restUntil = <RelayClient, DateTime>{};

  /// Relays that are likely to work right now come first.
  List<RelayClient> get _ranked {
    final now = DateTime.now();
    int rank(RelayClient relay) {
      final rest = _restUntil[relay];
      if (rest != null && now.isBefore(rest)) return 2;
      return _open.contains(relay) ? 0 : 1;
    }

    final ranks = {for (final relay in _relays) relay: rank(relay)};
    return [
      for (var i = 0; i < 3; i++)
        for (final relay in _relays)
          if (ranks[relay] == i) relay,
    ];
  }

  Future<T> _tryEach<T>(Future<T> Function(RelayClient relay) action) async {
    Object? problem;
    StackTrace? trace;
    for (final relay in _ranked) {
      try {
        return await action(relay);
      } catch (e, stackTrace) {
        _restUntil[relay] = DateTime.now().add(
          e is RelayBusyException
              ? const Duration(minutes: 20)
              : const Duration(minutes: 1),
        );
        // "Busy" says more than a relay that could not be reached.
        if (problem == null || e is RelayBusyException) {
          problem = e;
          trace = stackTrace;
        }
      }
    }
    Error.throwWithStackTrace(problem ?? StateError('No relays'), trace!);
  }

  @override
  Future<void> publish(String topic, String body) async {
    final used = <RelayClient>{};
    await _tryEach((relay) async {
      await relay.publish(topic, body);
      used.add(relay);
    });
    // The second copy is a precaution and nobody waits for it.
    for (final relay
        in _ranked.where((relay) => !used.contains(relay)).take(copies - 1)) {
      unawaited(relay.publish(topic, body).then<void>((_) {}, onError: (_) {}));
    }
  }

  @override
  Future<Uri> upload(Uint8List bytes) =>
      _tryEach((relay) => relay.upload(bytes));

  @override
  Future<Uint8List> download(Uri address, {required int maxBytes}) {
    for (final relay in _relays) {
      if (relay.isMine(address)) {
        return relay.download(address, maxBytes: maxBytes);
      }
    }
    throw const FormatException('Not an address of a relay');
  }

  /// Never ends by itself: a lost relay is tried again while the others go on.
  @override
  Stream<RelayMessage> listen(
    List<String> topics, {
    required DateTime since,
    void Function()? onConnected,
    void Function()? onDisconnected,
  }) {
    final connections = <RelayClient, StreamSubscription<RelayMessage>>{};
    final timers = <Timer>{};
    var isCancelled = false;
    late final StreamController<RelayMessage> controller;

    void connect(RelayClient relay, DateTime from, int failures) {
      if (isCancelled) return;
      var next = from;
      var isOver = false;
      var tries = failures;

      void lost() {
        if (isOver || isCancelled) return;
        isOver = true;
        unawaited(connections.remove(relay)?.cancel());
        if (_open.remove(relay) && _open.isEmpty) onDisconnected?.call();
        late final Timer timer;
        timer = Timer(retryDelay * (1 << tries.clamp(0, 5)), () {
          timers.remove(timer);
          connect(relay, next, tries + 1);
        });
        timers.add(timer);
      }

      connections[relay] = relay
          .listen(
            topics,
            since: from,
            onConnected: () {
              if (isCancelled) return;
              tries = 0;
              final isFirst = _open.isEmpty;
              _open.add(relay);
              if (isFirst) onConnected?.call();
            },
          )
          .listen(
            (message) {
              // Each relay has its own clock.
              final time = message.time.subtract(const Duration(seconds: 5));
              if (time.isAfter(next)) next = time;
              controller.add(message);
            },
            onError: (_) => lost(),
            onDone: lost,
          );
    }

    controller = StreamController<RelayMessage>(
      onListen: () {
        for (final relay in _relays) {
          connect(relay, since, 0);
        }
      },
      onCancel: () {
        isCancelled = true;
        _open.clear();
        for (final timer in timers) {
          timer.cancel();
        }
        for (final connection in connections.values) {
          unawaited(connection.cancel());
        }
      },
    );
    return controller.stream;
  }
}
