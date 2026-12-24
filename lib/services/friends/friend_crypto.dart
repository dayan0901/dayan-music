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

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:cryptography/cryptography.dart';

const _alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
const _codeLength = 20;
const _codePrefix = 'DAYAN';

/// Large enough for hundreds of songs, small enough to be harmless.
const _maxInflatedBytes = 512 * 1024;

final _random = Random.secure();

String randomId([int bytes = 12]) =>
    base64UrlEncode(List.generate(bytes, (_) => _random.nextInt(256)))
        .replaceAll('=', '');

/// A one-time code to give to a friend. Letters that look alike are left out.
/// 20 of 32 letters are 100 random bits, far too many to guess.
String createInviteCode() {
  final letters = List.generate(
    _codeLength,
    (_) => _alphabet[_random.nextInt(_alphabet.length)],
  ).join();
  final groups = [
    for (var i = 0; i < _codeLength; i += 5) letters.substring(i, i + 5),
  ];
  return '$_codePrefix-${groups.join('-')}';
}

/// Finds a code in whatever the user pasted, or returns null.
String? readInviteCode(String input) {
  final match = RegExp(
    '$_codePrefix[-\\s]*((?:[$_alphabet][-\\s]*){$_codeLength})(?![$_alphabet])',
  ).firstMatch(input.toUpperCase());
  final letters = match?.group(1)?.replaceAll(RegExp(r'[-\s]'), '');
  if (letters == null) return null;
  return [
    _codePrefix,
    for (var i = 0; i < _codeLength; i += 5) letters.substring(i, i + 5),
  ].join('-');
}

/// The place where two phones exchange messages, and the key only they know.
class SecureChannel {
  const SecureChannel._(this.topic, this._key);

  static final _cipher = AesGcm.with256bits();

  /// Name of the mailbox on the relay. It cannot be traced back to the key.
  final String topic;
  final SecretKey _key;

  static Future<SecureChannel> fromSecret(List<int> secret) async {
    final hkdf = Hkdf(hmac: Hmac.sha256(), outputLength: 32);
    Future<SecretKey> derive(String purpose) => hkdf.deriveKey(
      secretKey: SecretKey(secret),
      nonce: utf8.encode('dayan-friends-v1'),
      info: utf8.encode(purpose),
    );
    final name = await (await derive('topic')).extractBytes();
    return SecureChannel._(
      'dayan${name.take(16).map((b) => b.toRadixString(16).padLeft(2, '0')).join()}',
      await derive('messages'),
    );
  }

  static Future<SecureChannel> fromInvite(String code) =>
      fromSecret(utf8.encode(code));

  /// For the part of the app that looks for messages while it is closed.
  Future<String> exportKey() async =>
      base64UrlEncode(await _key.extractBytes());

  Future<String> seal(Map<String, dynamic> message) async {
    final box = await _cipher.encrypt(
      packText(jsonEncode(message)),
      secretKey: _key,
      aad: utf8.encode(topic),
    );
    return base64UrlEncode(box.concatenation());
  }

  /// Returns null for anything that was not sealed with the same key.
  Future<Map<String, dynamic>?> open(String text) async {
    try {
      final clear = await _cipher.decrypt(
        SecretBox.fromConcatenation(
          base64Url.decode(text),
          nonceLength: 12,
          macLength: 16,
        ),
        secretKey: _key,
        aad: utf8.encode(topic),
      );
      final value = jsonDecode(utf8.decode(_inflate(clear)));
      return value is Map ? Map<String, dynamic>.from(value) : null;
    } on SecretBoxAuthenticationError {
      return null;
    } on FormatException {
      return null;
    } on ArgumentError {
      return null;
    }
  }

  static List<int> _inflate(List<int> bytes) {
    final output = _LimitedOutput();
    if (!const GZipDecoder().decodeStream(InputMemoryStream(bytes), output)) {
      throw const FormatException('Not packed');
    }
    return output.getBytes();
  }
}

/// [text] made smaller, in the format every version of the app reads.
Uint8List packText(String text) =>
    const GZipEncoder().encodeBytes(utf8.encode(text));

/// Stops a small message from unpacking into a huge one.
class _LimitedOutput extends OutputMemoryStream {
  void _check() {
    if (length > _maxInflatedBytes) {
      throw const FormatException('Message too large');
    }
  }

  @override
  void writeByte(int value) {
    super.writeByte(value);
    _check();
  }

  @override
  void writeBytes(List<int> bytes, {int? length}) {
    super.writeBytes(bytes, length: length);
    _check();
  }

  @override
  void writeStream(InputStream stream) {
    super.writeStream(stream);
    _check();
  }
}

/// The keys of one side while two phones get to know each other.
class PairingKeys {
  const PairingKeys._(this._pair, this.publicKey, this.seed);

  static final _algorithm = X25519();

  final SimpleKeyPair _pair;
  final String publicKey;

  /// Lets a started pairing go on after the app was closed.
  final String seed;

  static Future<PairingKeys> create() =>
      restore(base64UrlEncode(List.generate(32, (_) => _random.nextInt(256))));

  static Future<PairingKeys> restore(String seed) async {
    final pair = await _algorithm.newKeyPairFromSeed(base64Url.decode(seed));
    final publicKey = await pair.extractPublicKey();
    return PairingKeys._(pair, base64UrlEncode(publicKey.bytes), seed);
  }

  /// The lasting secret of both friends. Knowing the invite code is not enough
  /// to work it out, so an old code in a chat gives nothing away.
  Future<String> agree(String otherPublicKey, String code) async {
    final shared = await _algorithm.sharedSecretKey(
      keyPair: _pair,
      remotePublicKey: SimplePublicKey(
        base64Url.decode(otherPublicKey),
        type: KeyPairType.x25519,
      ),
    );
    final secret = await Hkdf(hmac: Hmac.sha256(), outputLength: 32).deriveKey(
      secretKey: shared,
      nonce: utf8.encode(code),
      info: utf8.encode('dayan-friends-pair'),
    );
    return base64UrlEncode(await secret.extractBytes());
  }
}
