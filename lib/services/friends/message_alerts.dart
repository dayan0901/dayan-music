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

import 'package:musify/extensions/l10n.dart';
import 'package:musify/main.dart';
import 'package:musify/services/data_manager.dart';
import 'package:musify/services/friends/friends_service.dart';
import 'package:musify/services/native_bridge.dart';
import 'package:musify/services/router_service.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/utilities/platform_utils.dart';

/// Android looks for new messages itself while the app is closed. No server
/// does that for the app, so it can take a quarter of an hour.
bool get canAlertMessages => isAndroidPlatform;

/// Hands Android the mailboxes, or takes them away again.
Future<void> updateMessageAlerts() async {
  if (!canAlertMessages) return;
  try {
    final l10n = NavigationManager().context.l10n!;
    final mail = messageAlerts.value
        ? await friendsService.describeMailboxes({
            'channel': l10n.messageAlerts,
            'hidden': l10n.messageAlertsHidden,
            'photo': l10n.messageAlertsPhoto,
            'voice': l10n.messageAlertsVoice,
          })
        : null;
    await NativeBridge.saveFriendMail(mail == null ? null : jsonEncode(mail));
  } catch (e, stackTrace) {
    logger.log('Message alerts not set', error: e, stackTrace: stackTrace);
  }
}

/// Returns false when the phone does not allow notifications.
Future<bool> setMessageAlerts({required bool isOn}) async {
  final isAllowed = !isOn || await NativeBridge.askForNotifications();
  messageAlerts.value = isOn && isAllowed;
  await addOrUpdateData<bool>('settings', 'messageAlerts', messageAlerts.value);
  await updateMessageAlerts();
  return isAllowed;
}

/// Asks once, when there is someone who could write.
Future<void> offerMessageAlerts() async {
  if (!canAlertMessages || !messageAlerts.value) return;
  if (await getData('settings', 'askedForAlerts', defaultValue: false) ==
      true) {
    return;
  }
  await addOrUpdateData<bool>('settings', 'askedForAlerts', true);
  await setMessageAlerts(isOn: true);
}
