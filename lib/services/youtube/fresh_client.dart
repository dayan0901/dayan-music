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
import 'dart:io';

import 'package:http/http.dart' as http;

/// Used for searching and playlists.
final searchConnection = FreshClient();

/// A client that does not get stuck.
///
/// Connections die unnoticed when a phone sleeps or changes networks. A
/// request that gets no answer is asked again over a new one.
class FreshClient extends http.BaseClient {
  FreshClient({
    http.Client Function() createClient = http.Client.new,
    this.patience = const Duration(seconds: 6),
  }) : _createClient = createClient;

  final http.Client Function() _createClient;
  final Duration patience;

  http.Client? _client;

  void startFresh() => _client = null;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final client = _client ??= _createClient();
    final again = request is http.Request ? _copy(request) : null;
    try {
      return await client.send(request).timeout(patience);
    } catch (error) {
      if (identical(client, _client)) startFresh();
      final canHelp =
          error is TimeoutException ||
          error is SocketException ||
          error is http.ClientException;
      if (again == null || !canHelp) rethrow;
      return (_client ??= _createClient()).send(again).timeout(patience * 2);
    }
  }

  static http.Request _copy(http.Request request) =>
      http.Request(request.method, request.url)
        ..followRedirects = request.followRedirects
        ..maxRedirects = request.maxRedirects
        ..persistentConnection = request.persistentConnection
        ..headers.addAll(request.headers)
        ..bodyBytes = request.bodyBytes;

  @override
  void close() => _client?.close();
}
