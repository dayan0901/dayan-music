import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:musify/services/youtube/fresh_client.dart';

void main() {
  test('searching goes on over a new connection when one is dead', () async {
    var connections = 0;
    final client = FreshClient(
      patience: const Duration(milliseconds: 50),
      createClient: () {
        final isDead = ++connections == 1;
        return MockClient((request) async {
          if (isDead) return Completer<http.Response>().future;
          return http.Response('${request.method} ${request.body}', 200);
        });
      },
    );
    final url = Uri.parse('https://search.test/');
    expect((await client.post(url, body: 'songs')).body, 'POST songs');
    expect((await client.get(url)).body, 'GET ');
    expect(connections, 2);
  });

  test('without internet it fails', () async {
    final client = FreshClient(
      createClient: () =>
          MockClient((_) => throw const SocketException('offline')),
    );
    await expectLater(
      client.get(Uri.parse('https://search.test/')),
      throwsA(isA<SocketException>()),
    );
  });
}
