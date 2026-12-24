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
}
