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

import 'package:http/http.dart' as http;

/// A message as the relay delivers it.
typedef RelayMessage = ({String id, String topic, String body, DateTime time});

class RelayBusyException implements Exception {
  const RelayBusyException();
}

/// Passes sealed messages between phones through a ntfy server. The server
/// sees random mailbox names and unreadable text, keeps messages for 12 hours,
/// and needs no account.
class RelayClient {
  RelayClient({this.server = defaultServer, http.Client? client})
    : _client = client ?? http.Client();

  /// Another ntfy server can be set when building the app.
  static const defaultServer = String.fromEnvironment(
    'DAYAN_RELAY',
    defaultValue: 'https://ntfy.sh',
  );

  final String server;
  final http.Client _client;

  /// The relay turns longer messages into attachments.
  static const maxBodyLength = 3900;

  /// The relay sends a sign of life every 45 seconds.
  static const _silenceLimit = Duration(seconds: 80);

  Future<void> publish(String topic, String body) async {
    final response = await _client
        .post(
          Uri.parse('$server/$topic'),
          // Keeps the message from being handed on to Google.
          headers: const {'Firebase': 'no'},
          body: body,
        )
        .timeout(const Duration(seconds: 15));
    if (response.statusCode == 429) throw const RelayBusyException();
    if (response.statusCode != 200) {
      throw http.ClientException('Relay answered ${response.statusCode}');
    }
  }

  /// Messages of [topics] since [since], then new ones as they come in. Ends
  /// when the connection is lost.
  Stream<RelayMessage> listen(
    List<String> topics, {
    required DateTime since,
    void Function()? onConnected,
  }) {
    // Not an async* function: cancelling one of those waits for the next
    // message, which may take hours.
    StreamSubscription<String>? lines;
    var isCancelled = false;
    late final StreamController<RelayMessage> controller;

    Future<void> connect() async {
      try {
        final request = http.Request(
          'GET',
          Uri.parse('$server/${topics.join(',')}/json').replace(
            queryParameters: {
              'since': '${since.millisecondsSinceEpoch ~/ 1000}',
            },
          ),
        );
        final response = await _client
            .send(request)
            .timeout(const Duration(seconds: 20));
        final text = response.stream
            .timeout(_silenceLimit)
            .transform(utf8.decoder)
            .transform(const LineSplitter());
        if (isCancelled) {
          // Opening a listener is the only way to close the connection.
          await text.listen(null, onError: (_) {}).cancel();
          return;
        }
        if (response.statusCode != 200) {
          await text.listen(null, onError: (_) {}).cancel();
          throw response.statusCode == 429
              ? const RelayBusyException()
              : http.ClientException('Relay answered ${response.statusCode}');
        }
        lines = text.listen(
          (line) {
            final event = _decode(line);
            if (event?['event'] == 'open') onConnected?.call();
            final message = event == null ? null : _readMessage(event);
            if (message != null) controller.add(message);
          },
          onError: controller.addError,
          onDone: controller.close,
          cancelOnError: false,
        );
      } catch (e, stackTrace) {
        if (isCancelled) return;
        controller.addError(e, stackTrace);
        await controller.close();
      }
    }

    controller = StreamController<RelayMessage>(
      onListen: connect,
      onCancel: () {
        isCancelled = true;
        unawaited(lines?.cancel());
      },
    );
    return controller.stream;
  }

  Map? _decode(String line) {
    try {
      final value = jsonDecode(line);
      return value is Map ? value : null;
    } on FormatException {
      return null;
    }
  }

  RelayMessage? _readMessage(Map event) {
    final time = event['time'];
    if (event['event'] != 'message' || time is! num) return null;
    return (
      id: event['id'].toString(),
      topic: event['topic'].toString(),
      body: event['message']?.toString() ?? '',
      time: DateTime.fromMillisecondsSinceEpoch(time.toInt() * 1000),
    );
  }
}
