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

import 'package:flutter/foundation.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:musify/services/friends/friends_service.dart';
import 'package:musify/services/native_bridge.dart';

enum Gender { boy, girl }

/// What the user told about themselves. It is only kept on this phone.
@immutable
class Profile {
  const Profile({this.name = '', this.birthYear, this.gender});

  static Profile? fromMap(dynamic map) {
    if (map is! Map) return null;
    return Profile(
      name: map['name']?.toString() ?? '',
      birthYear: map['birthYear'] is int ? map['birthYear'] as int : null,
      gender: Gender.values.asNameMap()[map['gender']],
    );
  }

  final String name;
  final int? birthYear;
  final Gender? gender;

  /// Roughly, as only the year is known.
  int? ageIn(DateTime now) => birthYear == null ? null : now.year - birthYear!;

  bool isMinor(DateTime now) => (ageIn(now) ?? 18) < 18;

  String get firstName => name.trim().split(RegExp(r'\s+')).first;

  Map<String, dynamic> toMap() => {
    'name': name,
    'birthYear': birthYear,
    'gender': gender?.name,
  };
}

const _profileKey = 'profile';
const _pictureKey = 'profilePicture';
const _sharesPictureKey = 'friendsSeePicture';
const _hideExplicitKey = 'hideExplicit';

Box? get _settings => Hive.isBoxOpen('settings') ? Hive.box('settings') : null;

/// Null until the welcome pages were finished or skipped.
final userProfile = ValueNotifier<Profile?>(
  Profile.fromMap(_settings?.get(_profileKey)),
);

/// Whether songs with an "explicit" mark or adult titles are left out. On by
/// default for everyone under 18.
final hideExplicit = ValueNotifier<bool>(_readHideExplicit());

bool _readHideExplicit() {
  final stored = _settings?.get(_hideExplicitKey);
  if (stored is bool) return stored;
  return userProfile.value?.isMinor(DateTime.now()) ?? false;
}

Uint8List? _readPicture() {
  final stored = _settings?.get(_pictureKey);
  return stored is Uint8List && stored.isNotEmpty
      ? stored
      : stored is List && stored.isNotEmpty
      ? Uint8List.fromList(stored.cast<int>())
      : null;
}

/// The picture the user chose for themselves. It stays on this phone; friends
/// get a small copy, unless [friendsSeePicture] is off.
final profilePicture = ValueNotifier<Uint8List?>(_readPicture());

final friendsSeePicture = ValueNotifier<bool>(
  _settings?.get(_sharesPictureKey) != false,
);

const _pictureSide = 400;
const _smallPictureSide = 112;

/// Takes over a picture file. Returns false when it cannot be read.
Future<bool> setProfilePicture(Uint8List? file) async {
  if (file == null) {
    profilePicture.value = null;
    await _settings?.delete(_pictureKey);
    await friendsService.setPicture(null);
    return true;
  }
  final picture = await NativeBridge.shrinkPhoto(file, maxSide: _pictureSide);
  if (picture == null) return false;
  profilePicture.value = picture.bytes;
  await _settings?.put(_pictureKey, picture.bytes);
  await _sharePicture();
  return true;
}

Future<void> _sharePicture() async {
  final picture = profilePicture.value;
  if (picture == null || !friendsSeePicture.value) {
    await friendsService.setPicture(null);
    return;
  }
  final small = await NativeBridge.shrinkPhoto(
    picture,
    maxSide: _smallPictureSide,
  );
  if (small != null) await friendsService.setPicture(small.bytes);
}

Future<void> setFriendsSeePicture({required bool isOn}) async {
  friendsSeePicture.value = isOn;
  await _settings?.put(_sharesPictureKey, isOn);
  await _sharePicture();
}

/// Changes the name everywhere.
Future<void> renameProfile(String name) async {
  final trimmed = name.trim();
  if (trimmed.isEmpty) return;
  final old = userProfile.value ?? const Profile();
  final profile = Profile(
    name: trimmed,
    birthYear: old.birthYear,
    gender: old.gender,
  );
  userProfile.value = profile;
  await _settings?.put(_profileKey, profile.toMap());
  await friendsService.setName(trimmed);
}

Future<void> saveProfile(Profile profile) async {
  userProfile.value = profile;
  await _settings?.put(_profileKey, profile.toMap());
  hideExplicit.value = _readHideExplicit();
  if (profile.name.trim().isNotEmpty && friendsService.myName.isEmpty) {
    await friendsService.setName(profile.name);
  }
}

void setHideExplicit({required bool isHidden}) {
  hideExplicit.value = isHidden;
  unawaited(_settings?.put(_hideExplicitKey, isHidden));
}

/// Re-reads everything after a backup was restored.
void reloadProfile() {
  userProfile.value = Profile.fromMap(_settings?.get(_profileKey));
  hideExplicit.value = _readHideExplicit();
  profilePicture.value = _readPicture();
  friendsSeePicture.value = _settings?.get(_sharesPictureKey) != false;
}
