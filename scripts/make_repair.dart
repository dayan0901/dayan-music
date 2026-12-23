// Makes the signed file for online repair. docs/MAINTAINING.md explains it.
//
//   dart run scripts/make_repair.dart keygen   once: creates the secret key
//   dart run scripts/make_repair.dart sign     repair/settings.json
//                                              -> repair/repair.json
// ignore_for_file: avoid_print

import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';

final _key = File('android/repair.key');
final _settings = File('repair/settings.json');
final _output = File('repair/repair.json');

Future<void> main(List<String> arguments) async {
  switch (arguments.firstOrNull) {
    case 'keygen':
      if (_key.existsSync()) {
        print('${_key.path} exists already. A new key would cut off every app');
        exit(1);
      }
      final pair = await Ed25519().newKeyPair();
      _key.writeAsStringSync(base64Encode(await pair.extractPrivateKeyBytes()));
      print('repairPublicKey: ${await _publicKey(pair)}');
    case 'sign':
      final pair = await Ed25519().newKeyPairFromSeed(
        base64Decode(_key.readAsStringSync().trim()),
      );
      final payload = jsonEncode(jsonDecode(_settings.readAsStringSync()));
      final signature = await Ed25519().sign(
        utf8.encode(payload),
        keyPair: pair,
      );
      _output.writeAsStringSync(
        '${const JsonEncoder.withIndent('  ').convert({'settings': payload, 'signature': base64Encode(signature.bytes)})}\n',
      );
      print('Signed with ${await _publicKey(pair)}: ${_output.path}');
    default:
      print('Use keygen or sign');
      exit(64);
  }
}

Future<String> _publicKey(SimpleKeyPair pair) async =>
    base64Encode((await pair.extractPublicKey()).bytes);
