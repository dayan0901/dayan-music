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

import 'package:material_ui/material_ui.dart';
import 'package:musify/services/appearance_service.dart';
import 'package:musify/widgets/skins/playing_builder.dart';

/// Softly pulsing shapes that hold the place of content while it loads.
class SkeletonPulse extends StatelessWidget {
  const SkeletonPulse({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: LoopingAnimation(
      isActive: true,
      period: const Duration(milliseconds: 1400),
      child: child,
      builder: (context, value, child) => Opacity(
        opacity: 0.45 + 0.4 * (1 - (2 * value - 1).abs()),
        child: child,
      ),
    ),
  );
}

class SkeletonBox extends StatelessWidget {
  const SkeletonBox({
    super.key,
    this.width,
    required this.height,
    this.radius = 6,
  });

  final double? width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) => Container(
    width: width,
    height: height,
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(radius),
    ),
  );
}

/// Stands in for a row of covers.
class ShelfSkeleton extends StatelessWidget {
  const ShelfSkeleton({super.key, this.circular = false});

  final bool circular;

  @override
  Widget build(BuildContext context) {
    // The same sizes as in ArtistShelf, so nothing moves when it is replaced.
    final size = (MediaQuery.sizeOf(context).width * 0.38).clamp(120.0, 180.0);
    final radius = circular ? size : appSkin.value.coverRadius;

    return SkeletonPulse(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 18),
            child: SkeletonBox(width: 170, height: 18),
          ),
          SizedBox(
            height: size + 62,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: 4,
              separatorBuilder: (_, _) => const SizedBox(width: 12),
              itemBuilder: (_, _) => Column(
                crossAxisAlignment: circular
                    ? CrossAxisAlignment.center
                    : CrossAxisAlignment.start,
                children: [
                  SkeletonBox(width: size, height: size, radius: radius),
                  const SizedBox(height: 10),
                  SkeletonBox(width: size * 0.7, height: 13),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Stands in for a list of songs.
class SongListSkeleton extends StatelessWidget {
  const SongListSkeleton({super.key, this.rows = 6});

  final int rows;

  @override
  Widget build(BuildContext context) => SkeletonPulse(
    child: Column(
      children: [
        for (var i = 0; i < rows; i++)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                const SkeletonBox(width: 52, height: 52, radius: 10),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SkeletonBox(width: i.isEven ? 190 : 140, height: 14),
                      const SizedBox(height: 8),
                      const SkeletonBox(width: 90, height: 11),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    ),
  );
}
