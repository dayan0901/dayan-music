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

import 'package:cached_network_image/cached_network_image.dart';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/services/spoken/spoken_word.dart';
import 'package:musify/utilities/platform_utils.dart';

/// The picture of an episode, which is wide, or of a book, which is square.
class SpokenCover extends StatelessWidget {
  const SpokenCover({
    super.key,
    required this.item,
    required this.width,
    required this.height,
    this.radius = 14,
  });

  final Map item;
  final double width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final address =
        '${width > 120 ? item['image'] ?? item['lowResImage'] : item['lowResImage'] ?? item['image'] ?? ''}';
    final empty = ColoredBox(
      color: colors.surfaceContainerHighest,
      child: Center(
        child: Icon(
          spokenKindOf(item) == SpokenKind.book
              ? FluentIcons.book_open_24_filled
              : FluentIcons.mic_24_filled,
          color: colors.onSurfaceVariant,
        ),
      ),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox(
        width: width,
        height: height,
        child: !address.startsWith('http')
            ? empty
            : isWeb
            ? Stack(
                fit: StackFit.expand,
                children: [
                  empty,
                  Image.network(
                    address,
                    fit: BoxFit.cover,
                    // Shown by the browser itself when the app may not read it.
                    webHtmlElementStrategy: WebHtmlElementStrategy.fallback,
                    errorBuilder: (_, _, _) => const SizedBox.shrink(),
                  ),
                ],
              )
            : CachedNetworkImage(
                imageUrl: address,
                fit: BoxFit.cover,
                memCacheWidth:
                    (width * MediaQuery.devicePixelRatioOf(context) * 1.4)
                        .round(),
                placeholder: (_, _) => empty,
                errorWidget: (_, _, _) => empty,
              ),
      ),
    );
  }
}
