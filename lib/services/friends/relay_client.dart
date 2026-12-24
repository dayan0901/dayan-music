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
import 'dart:math';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

/// A message as the relay delivers it.
typedef RelayMessage = ({String id, String topic, String body, DateTime time});

class RelayBusyException implements Exception {
  const RelayBusyException();
}

/// Public ntfy servers, from the list the makers of ntfy publish. All of them
/// can be used without an account.
const defaultRelays = [
  'https://ntfy.adminforge.de',
  'https://ntfy.envs.net',
  'https://ntfy.hostux.net',
  'https://ntfy.sh',
];

/// Carries sealed messages and files between phones.
abstract class Relay {
  Future<void> publish(String topic, String body);

  Stream<RelayMessage> listen(
    List<String> topics, {
    required DateTime since,
    void Function()? onConnected,
    void Function()? onDisconnected,
  });

  /// Keeps [bytes] for a few hours and returns where.
  Future<Uri> upload(Uint8List bytes);

  Future<Uint8List> download(Uri address, {required int maxBytes});
}

/// The file is no longer on the relay.
class FileGoneException implements Exception {
  const FileGoneException();
}

/// Passes sealed messages between phones through a ntfy server. The server
/// sees random mailbox names and unreadable text, keeps messages for 12 hours,
/// and needs no account.
class RelayClient implements Relay {
  RelayClient({required this.server, http.Client? client})
    : _client = client ?? http.Client();

  final String server;
  final http.Client _client;

  /// The relay turns longer messages into attachments.
  static const maxBodyLength = 3900;

  /// The relay sends a sign of life every 45 seconds.
  static const _silenceLimit = Duration(seconds: 80);

  @override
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

  bool isMine(Uri address) {
    final base = Uri.parse(server);
    return address.scheme == base.scheme &&
        address.host == base.host &&
        address.port == base.port &&
        address.path.startsWith('/file/');
  }

  @override
  Future<Uri> upload(Uint8List bytes) async {
    // A file is always part of a message, so it goes to a mailbox that nobody
    // else knows. The friend gets its address in a sealed message.
    final response = await _client
        .put(
          Uri.parse('$server/${_randomTopic()}'),
          headers: const {'Firebase': 'no', 'Filename': 'f.bin'},
          body: bytes,
        )
        .timeout(const Duration(seconds: 60));
    if (response.statusCode == 429 || response.statusCode == 413) {
      throw const RelayBusyException();
    }
    final data = _decode(response.body);
    final attachment = data?['attachment'];
    final address = attachment is Map
        ? Uri.tryParse(attachment['url']?.toString() ?? '')
        : null;
    if (response.statusCode != 200 || address == null || !isMine(address)) {
      throw http.ClientException('Relay took no file: ${response.statusCode}');
    }
    return address;
  }

  @override
  Future<Uint8List> download(Uri address, {required int maxBytes}) async {
    final response = await _client
        .send(http.Request('GET', address)..followRedirects = false)
        .timeout(const Duration(seconds: 20));
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in response.stream.timeout(
      const Duration(seconds: 20),
    )) {
      bytes.add(chunk);
      if (bytes.length > maxBytes) throw const FormatException('File too big');
    }
    if (response.statusCode == 404 || response.statusCode == 410) {
      throw const FileGoneException();
    }
    if (response.statusCode != 200) {
      throw http.ClientException('Relay answered ${response.statusCode}');
    }
    return bytes.takeBytes();
  }

  static String _randomTopic() {
    final random = Random.secure();
    return 'dayanf${List.generate(24, (_) => random.nextInt(16).toRadixString(16)).join()}';
  }

  /// Messages of [topics] since [since], then new ones as they come in. Ends
  /// when the connection is lost.
  @override
  Stream<RelayMessage> listen(
    List<String> topics, {
    required DateTime since,
    void Function()? onConnected,
    void Function()? onDisconnected,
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
