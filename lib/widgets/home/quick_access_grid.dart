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

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/services/appearance_service.dart';
import 'package:musify/services/playlists_manager.dart';
import 'package:musify/services/router_service.dart';
import 'package:musify/theme/skins.dart';
import 'package:musify/widgets/playlist_artwork.dart';
import 'package:musify/widgets/skins/nimi_decor.dart';

/// Tiles after the liked songs tile, so the grid holds eight in total.
const quickAccessPlaylists = 7;

/// Picks the playlists for the grid: the user's own come first, suggestions
/// only fill the space that is left.
List<Map> pickQuickAccessPlaylists(
  List<List<dynamic>> sources, {
  int limit = quickAccessPlaylists,
}) {
  final seen = <String>{};
  return [
    for (final source in sources)
      for (final playlist in source.whereType<Map>())
        if ((playlist['ytid']?.toString() ?? '').isNotEmpty &&
            !isArtistPlaylist(playlist) &&
            seen.add(playlist['ytid'].toString()))
          playlist,
  ].take(limit).toList();
}

/// Compact two-column shortcuts at the top of the home screen.
class QuickAccessGrid extends StatelessWidget {
  const QuickAccessGrid({super.key, required this.suggestions});

  final List<dynamic> suggestions;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        pinnedPlaylistIds,
        userCustomPlaylists,
        userLikedPlaylists,
      ]),
      builder: (context, _) {
        final playlists = pickQuickAccessPlaylists([
          resolvePinnedPlaylists(pinnedPlaylistIds.value),
          userCustomPlaylists.value,
          userLikedPlaylists.value,
          suggestions,
        ]);
        final colorScheme = Theme.of(context).colorScheme;

        final tiles = [
          _QuickTile(
            title: context.l10n!.likedSongs,
            artwork: ColoredBox(
              color: colorScheme.primary,
              child: Center(
                child: Icon(
                  FluentIcons.heart_24_filled,
                  color: colorScheme.onPrimary,
                ),
              ),
            ),
            onTap: () =>
                NavigationManager.router.go('/library/userSongs/liked'),
          ),
          for (final playlist in playlists)
            _QuickTile(
              title: playlist['title']?.toString() ?? '',
              artwork: PlaylistArtwork(
                playlistArtwork: playlist['image']?.toString(),
                size: _QuickTile.height,
                iconSize: 22,
              ),
              onTap: () => context.push(
                '/home/playlist/${Uri.encodeComponent(playlist['ytid'].toString())}',
              ),
            ),
        ];

        return LayoutBuilder(
          builder: (context, constraints) {
            const gap = 8.0;
            final columns = constraints.maxWidth >= 600 ? 4 : 2;
            final width =
                (constraints.maxWidth - gap * (columns - 1)) / columns;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final tile in tiles)
                  SizedBox(
                    width: width.floorToDouble(),
                    height: _QuickTile.height,
                    child: tile,
                  ),
              ],
            );
          },
        );
      },
    );
  }
}

class _QuickTile extends StatelessWidget {
  const _QuickTile({
    required this.title,
    required this.artwork,
    required this.onTap,
  });

  static const height = 56.0;

  final String title;
  final Widget artwork;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    final skin = appSkin.value;
    final isMinimal = skin == AppSkin.minimal;
    final radius = BorderRadius.circular(skin.tileRadius);

    // Records keep their round shape, with a hole in the middle.
    final leading = switch (skin) {
      AppSkin.minimal => null,
      AppSkin.vinyl => Padding(
        padding: const EdgeInsets.all(4),
        child: Stack(
          alignment: Alignment.center,
          children: [
            ClipOval(child: artwork),
            Container(
              width: 11,
              height: 11,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: colorScheme.surface,
                border: Border.all(color: Colors.black54, width: 2),
              ),
            ),
          ],
        ),
      ),
      AppSkin.nimi => Padding(
        padding: const EdgeInsets.all(6),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            ClipRRect(borderRadius: BorderRadius.circular(14), child: artwork),
            Positioned(
              left: -5,
              top: -5,
              child: Transform.rotate(
                angle: -0.4,
                child: const RibbonBow(width: 23),
              ),
            ),
          ],
        ),
      ),
      AppSkin.sakura || AppSkin.ocean => Padding(
        padding: const EdgeInsets.all(7),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(17),
          child: artwork,
        ),
      ),
      _ => artwork,
    };

    return DecoratedBox(
      decoration: skin.surface(colorScheme, radius: skin.tileRadius),
      child: Material(
        type: MaterialType.transparency,
        borderRadius: radius,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Row(
            children: [
              if (leading != null)
                SizedBox.square(dimension: height, child: leading),
              Expanded(
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: isMinimal ? 0 : 10),
                  child: Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textScaler: MediaQuery.textScalerOf(context)
                        .clamp(maxScaleFactor: 1.3),
                    style: TextStyle(
                      color: colorScheme.onSurface,
                      fontSize: isMinimal ? 16 : 13,
                      height: 1.2,
                      fontWeight: isMinimal ? FontWeight.w500 : FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
