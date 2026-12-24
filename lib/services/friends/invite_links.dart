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

import 'package:flutter/foundation.dart';
import 'package:musify/services/friends/friend_crypto.dart';

const _site = 'dayan0901.github.io';

/// A link that opens the app and adds a friend. Without the app it leads to
/// the website, where it can be downloaded.
///
/// The code stands behind the `#`, a part that browsers never send to a
/// server.
String inviteLink(String code) => 'https://$_site/dayan-music/join/#$code';

/// The code in a link such as [inviteLink] or `dayan://join/CODE`.
String? codeFromLink(Uri link) {
  final isOurs =
      link.scheme == 'dayan' ||
      (link.host == _site && link.path.startsWith('/dayan-music/join'));
  return isOurs ? readInviteCode(link.toString()) : null;
}

/// A code from a link that was opened and is still to be used.
final pendingInvite = ValueNotifier<String?>(null);

/// The friend in `dayan://chat/ID`, which a notification opens.
String? friendFromLink(Uri link) =>
    link.scheme == 'dayan' && link.host == 'chat'
    ? link.pathSegments.firstOrNull
    : null;

/// A friend whose notification was tapped, until the chat is open.
final pendingChat = ValueNotifier<String?>(null);
