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

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/main.dart';
import 'package:musify/screens/now_playing_page.dart';
import 'package:musify/services/artist_service.dart';
import 'package:musify/services/new_releases.dart';
import 'package:musify/services/playlists_manager.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/utilities/flutter_toast.dart';
import 'package:musify/utilities/platform_utils.dart';
import 'package:musify/utilities/tv.dart';
import 'package:musify/widgets/artist_shelf.dart';

/// New songs of the artists the user follows. Not there when there are none.
class NewReleasesShelf extends StatefulWidget {
  const NewReleasesShelf({super.key});

  @override
  State<NewReleasesShelf> createState() => _NewReleasesShelfState();
}

class _NewReleasesShelfState extends State<NewReleasesShelf> {
  Timer? _timer;
  bool _isOpening = false;

  @override
  void initState() {
    super.initState();
    if (isWeb) return;
    userLikedPlaylists.addListener(_checkSoon);
    // After the rows that everyone has.
    _timer = Timer(const Duration(seconds: 6), newReleases.check);
  }

  @override
  void dispose() {
    userLikedPlaylists.removeListener(_checkSoon);
    _timer?.cancel();
    super.dispose();
  }

  void _checkSoon() {
    _timer?.cancel();
    _timer = Timer(const Duration(seconds: 2), newReleases.check);
  }

  Future<void> _play(Map release) async {
    if (_isOpening) return;
    _isOpening = true;
    try {
      final album = await getArtistAlbum(release['ytid'].toString());
      final songs = album?['list'];
      if (!mounted) return;
      if (songs is! List || songs.isEmpty) {
        showToast(context, context.l10n!.error);
        return;
      }
      unawaited(
        audioHandler.playPlaylistSong(
          playlist: {'title': release['title'], 'list': songs},
          songIndex: 0,
          shuffle: false,
        ),
      );
      if (isTv) unawaited(openPlayer(context));
    } finally {
      _isOpening = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (isWeb) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: Listenable.merge([
        newReleases,
        userLikedPlaylists,
        offlineMode,
      ]),
      builder: (context, _) {
        final releases = offlineMode.value
            ? const <Map<String, dynamic>>[]
            : newReleases.releases;
        return AnimatedSize(
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: releases.isEmpty
              ? const SizedBox(width: double.infinity)
              : ArtistShelf(
                  title: context.l10n!.newFromFollowed,
                  icon: FluentIcons.megaphone_loud_24_filled,
                  items: releases,
                  subtitleOf: (release) => release['artist']?.toString() ?? '',
                  onTap: (release) => unawaited(_play(release)),
                ),
        );
      },
    );
  }
}
