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
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:http/http.dart' as http;
import 'package:musify/constants/version.dart';
import 'package:musify/main.dart';
import 'package:musify/services/data_manager.dart';
import 'package:musify/services/native_bridge.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/utilities/platform_utils.dart';
import 'package:path_provider/path_provider.dart';

/// Where the website says which version is the newest.
final Uri _newestVersion = Uri.parse(
  'https://dayan0901.github.io/dayan-music/app/latest.json',
);

const _storedKey = 'newestVersion';
const _checkedKey = 'newestVersionCheckedAt';
const _closedKey = 'closedUpdate';

/// Only from here. The phone also refuses anything with another signature.
bool _isTrusted(Uri uri) =>
    uri.scheme == 'https' &&
    ((uri.host == 'dayan0901.github.io' &&
            uri.path.startsWith('/dayan-music/app/')) ||
        (uri.host == 'github.com' &&
            uri.path.startsWith('/dayan0901/dayan-music/releases/')));

/// A version of the app on the website.
@immutable
class AppUpdate {
  const AppUpdate({
    required this.version,
    required this.build,
    required this.file,
    required this.size,
    required this.sha256,
    required this.notes,
  });

  /// Null when [stored] is not a complete description.
  static AppUpdate? read(dynamic stored) {
    if (stored is! Map) return null;
    final (version, build, size, hash) = (
      stored['version'],
      stored['build'],
      stored['size'],
      stored['sha256'],
    );
    final file = Uri.tryParse(stored['file']?.toString() ?? '');
    if (version is! String ||
        !RegExp(r'^\d{1,3}(\.\d{1,3}){1,2}$').hasMatch(version) ||
        build is! int ||
        size is! int ||
        size <= 0 ||
        size > 200 * 1024 * 1024 ||
        hash is! String ||
        !RegExp(r'^[0-9a-f]{64}$').hasMatch(hash) ||
        file == null ||
        !_isTrusted(file)) {
      return null;
    }
    return AppUpdate(
      version: version,
      build: build,
      file: file,
      size: size,
      sha256: hash,
      notes: [
        if (stored['notes'] case final List notes)
          for (final note in notes.take(8))
            if (note is String && note.trim().isNotEmpty) note.trim(),
      ],
    );
  }

  final String version;
  final int build;
  final Uri file;
  final int size;
  final String sha256;

  /// What is new, a line each.
  final List<String> notes;

  Map<String, dynamic> toStorage() => {
    'version': version,
    'build': build,
    'file': '$file',
    'size': size,
    'sha256': sha256,
    'notes': notes,
  };
}

enum UpdateStep { waiting, loading, ready, failed }

/// Looks for a new version and gets it when the user wants it. It never does
/// anything by itself beyond asking the website once in a while.
class AppUpdater extends ChangeNotifier {
  AppUpdater({
    http.Client Function()? createClient,
    Future<Directory> Function()? folder,
    Future<bool> Function(String path)? install,
    this.build = appBuild,
    DateTime Function()? now,
  }) : _createClient = createClient ?? http.Client.new,
       _folder = folder ?? _cacheFolder,
       _install = install ?? NativeBridge.installApp,
       _now = now ?? DateTime.now {
    _take(AppUpdate.read(_settings?.get(_storedKey)));
  }

  final http.Client Function() _createClient;
  final Future<Directory> Function() _folder;
  final Future<bool> Function(String path) _install;
  final DateTime Function() _now;
  final int build;

  static const _checkPause = Duration(hours: 1);

  static Box? get _settings =>
      Hive.isBoxOpen('settings') ? Hive.box('settings') : null;

  static Future<Directory> _cacheFolder() async =>
      Directory('${(await getTemporaryDirectory()).path}/updates');

  AppUpdate? _update;
  UpdateStep _step = UpdateStep.waiting;
  double _progress = 0;
  http.Client? _client;

  /// The newer version, if there is one.
  AppUpdate? get update => _update;
  UpdateStep get step => _step;
  double get progress => _progress;

  /// Whether the line on the home page is still wanted for this version.
  bool get isAnnounced =>
      _update != null && _settings?.get(_closedKey) != _update!.build;

  void _take(AppUpdate? update) {
    _update = update != null && update.build > build ? update : null;
  }

  /// Asks the website, at most every hour, or at once when the user [asked].
  /// Whether the website answered.
  Future<bool> check({bool asked = false}) async {
    final last = _settings?.get(_checkedKey);
    if (last is int && !asked) {
      final age = _now().difference(DateTime.fromMillisecondsSinceEpoch(last));
      // A clock that was set back must not stop this for good.
      if (age < _checkPause && !age.isNegative) return true;
    }
    final client = _createClient();
    try {
      final response = await client
          .get(_newestVersion)
          .timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) return false;
      final update = AppUpdate.read(
        jsonDecode(utf8.decode(response.bodyBytes)),
      );
      if (update == null) return false;
      await addOrUpdateData<int>(
        'settings',
        _checkedKey,
        _now().millisecondsSinceEpoch,
      );
      await addOrUpdateData<Map>('settings', _storedKey, update.toStorage());
      if (_step == UpdateStep.loading) return true;
      _take(update);
      if (_update == null) await _clean();
      notifyListeners();
      return true;
    } catch (e, stackTrace) {
      logger.log('Update check failed', error: e, stackTrace: stackTrace);
      return false;
    } finally {
      client.close();
    }
  }

  /// Hides the line until there is an even newer version.
  Future<void> close() async {
    final update = _update;
    if (update == null) return;
    await addOrUpdateData<int>('settings', _closedKey, update.build);
    notifyListeners();
  }

  void _show(UpdateStep step, [double progress = 0]) {
    _step = step;
    _progress = progress;
    notifyListeners();
  }

  /// Gets the new version and hands it to Android, which asks the user.
  Future<void> start() async {
    final update = _update;
    if (update == null || _step == UpdateStep.loading) return;
    _show(UpdateStep.loading);
    final client = _client = _createClient();
    try {
      final folder = await _folder();
      final file = File('${folder.path}/Dayan-${update.version}.apk');
      if (!await _isComplete(file, update)) {
        await _clean();
        await folder.create(recursive: true);
        await _load(client, update, file);
        if (!await _isComplete(file, update)) {
          await file.delete();
          throw const FormatException('The file is not what was announced');
        }
      }
      _show(UpdateStep.ready, 1);
      if (!await _install(file.path)) _show(UpdateStep.failed);
    } catch (e, stackTrace) {
      if (identical(_client, client)) {
        logger.log('Update failed', error: e, stackTrace: stackTrace);
        _show(UpdateStep.failed);
      }
    } finally {
      client.close();
      if (identical(_client, client)) _client = null;
    }
  }

  void cancel() {
    if (_step != UpdateStep.loading) return;
    _client?.close();
    _client = null;
    _show(UpdateStep.waiting);
  }

  Future<void> _load(http.Client client, AppUpdate update, File file) async {
    final response = await client
        .send(http.Request('GET', update.file))
        .timeout(const Duration(seconds: 20));
    if (response.statusCode != 200) {
      throw HttpException('Answer ${response.statusCode}', uri: update.file);
    }
    final sink = file.openWrite();
    var received = 0;
    try {
      await for (final part in response.stream.timeout(
        const Duration(seconds: 30),
      )) {
        received += part.length;
        if (received > update.size) {
          throw const FormatException('The file is too big');
        }
        sink.add(part);
        final progress = received / update.size;
        if (identical(_client, client) && progress - _progress > 0.01) {
          _show(UpdateStep.loading, progress);
        }
      }
    } finally {
      await sink.close();
    }
  }

  Future<bool> _isComplete(File file, AppUpdate update) async {
    if (!file.existsSync() || file.lengthSync() != update.size) return false;
    final hash = await sha256.bind(file.openRead()).first;
    return '$hash' == update.sha256;
  }

  /// Files of versions that are installed by now only take up room.
  Future<void> _clean() async {
    try {
      final folder = await _folder();
      if (folder.existsSync()) await folder.delete(recursive: true);
    } on FileSystemException catch (e) {
      logger.log('Old update not deleted', error: e);
    }
  }
}

final appUpdater = AppUpdater();

/// The browser version renews itself, and other computers have no such file.
Future<void> checkForUpdate() async {
  if (!isAndroidPlatform || offlineMode.value) return;
  await appUpdater.check();
}
