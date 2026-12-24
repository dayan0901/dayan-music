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

import 'package:flutter/foundation.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/main.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/services/io_service.dart';
import 'package:musify/services/native_bridge.dart';
import 'package:musify/services/router_service.dart';
import 'package:musify/services/youtube/song_engine.dart';
import 'package:musify/utilities/platform_utils.dart';
import 'package:musify/utilities/tv.dart';
import 'package:path_provider/path_provider.dart';

/// A television is no alarm clock.
bool get hasAlarm => isAndroidPlatform && !isTv;

/// The alarm that wakes with a song. Android rings by itself, with a copy of
/// the song on this phone, so it works without the app and without internet.
class WakeAlarm extends ChangeNotifier {
  bool isOn = false;
  int hour = 7;
  int minute = 0;

  /// Monday is bit 0. Zero rings once.
  int days = 0;
  String title = '';
  String artist = '';
  DateTime? next;
  bool isLoadingSong = false;
  bool get hasSong => title.isNotEmpty;
  int _choice = 0;

  Future<void> read() async {
    _take(await NativeBridge.readAlarm());
    notifyListeners();
  }

  void _take(Map<String, dynamic> stored) {
    isOn = stored['isOn'] == true;
    hour = stored['hour'] as int? ?? hour;
    minute = stored['minute'] as int? ?? minute;
    days = stored['days'] as int? ?? 0;
    title = stored['title'] as String? ?? '';
    artist = stored['artist'] as String? ?? '';
    _setNext(stored['next'] as int?);
  }

  void _setNext(int? time) =>
      next = time == null ? null : DateTime.fromMillisecondsSinceEpoch(time);

  Future<void> change({bool? isOn, int? hour, int? minute, int? days}) async {
    this.isOn = isOn ?? this.isOn;
    this.hour = hour ?? this.hour;
    this.minute = minute ?? this.minute;
    this.days = days ?? this.days;
    notifyListeners();
    await _save();
  }

  Future<void> _save([Map<String, dynamic> song = const {}]) async {
    final l10n = NavigationManager().context.l10n!;
    _setNext(
      await NativeBridge.saveAlarm({
        'isOn': isOn,
        'hour': hour,
        'minute': minute,
        'days': days,
        'stopLabel': l10n.alarmStop,
        'snoozeLabel': l10n.alarmSnooze,
        'channelLabel': l10n.alarm,
        ...song,
      }),
    );
    notifyListeners();
  }

  /// Not part of a backup, as the file is only of use on this phone.
  static Future<Directory> _folder() async {
    final files = await getApplicationSupportDirectory();
    return Directory('${files.parent.path}/no_backup/alarm');
  }

  /// Puts a copy of [song] on the phone. Returns false when that failed; the
  /// song from before stays then.
  Future<bool> choose(Map song) async {
    final id = song['ytid'].toString();
    final choice = ++_choice;
    isLoadingSong = true;
    notifyListeners();
    File? part;
    try {
      final folder = await _folder();
      await folder.create(recursive: true);
      part = File('${folder.path}/$id.$choice.part');
      final downloaded = File(FilePaths.getAudioPath(id));
      if (downloaded.existsSync()) {
        await downloaded.copy(part.path);
      } else {
        final stream = await fetchBestAudioStream(id, song: song);
        if (stream == null) return false;
        await songEngine.download(
          stream,
          part,
          renew: () async {
            await invalidateSongStreamCache(id);
            return fetchBestAudioStream(id, song: song);
          },
        );
      }
      // The user chose another one meanwhile.
      if (choice != _choice) return true;
      final file = await part.rename('${folder.path}/$id.m4a');
      title = song['title']?.toString() ?? '';
      artist = song['artist']?.toString() ?? '';
      await _save({'title': title, 'artist': artist, 'path': file.path});
      await for (final other in folder.list()) {
        if (other.path != file.path) await other.delete();
      }
      return true;
    } catch (e, stackTrace) {
      logger.log('No song for the alarm', error: e, stackTrace: stackTrace);
      return false;
    } finally {
      if (part != null && part.existsSync()) await part.delete();
      if (choice == _choice) {
        isLoadingSong = false;
        notifyListeners();
      }
    }
  }
}

final wakeAlarm = WakeAlarm();
