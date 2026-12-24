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
import 'package:material_ui/material_ui.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/screens/collection_page.dart';
import 'package:musify/services/appearance_service.dart';
import 'package:musify/services/mood_mixes.dart';
import 'package:musify/widgets/home/mood_style.dart';
import 'package:musify/widgets/playlist_artwork.dart';
import 'package:musify/widgets/section_header.dart';

/// Opens the page of [mood], or of a surprise.
void openMood(BuildContext context, Mood? mood) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (context) => CollectionPage(
        title: mood.label(context),
        subtitle: context.l10n!.moodSubtitle,
        icon: mood.icon,
        colors: mood.colors,
        mix: mood?.name ?? 'mix',
        load: ({refresh = false}) => mood == null
            ? loadSurprise(refresh: refresh)
            : loadMood(mood, refresh: refresh),
      ),
    ),
  );
}

/// Opens a page of songs for each mood, below the shortcuts on the home
/// screen.
class MoodRow extends StatelessWidget {
  const MoodRow({super.key});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final moods = <Mood?>[null, ...Mood.values];

    return SizedBox(
      height: 48,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: moods.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final mood = moods[index];
          final isFirst = index == 0;
          final foreground = isFirst
              ? colorScheme.onPrimary
              : colorScheme.onSurface;
          return Center(
            child: ActionChip(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(appSkin.value.pillRadius),
              ),
              side: BorderSide.none,
              backgroundColor: isFirst
                  ? colorScheme.primary
                  : colorScheme.surfaceContainerHighest,
              labelStyle: TextStyle(
                fontFamily: 'Outfit',
                fontWeight: FontWeight.w600,
                color: foreground,
              ),
              avatar: Icon(
                mood.icon,
                size: 17,
                color: isFirst ? foreground : colorScheme.primary,
              ),
              label: Text(mood.label(context)),
              onPressed: () => openMood(context, mood),
            ),
          );
        },
      ),
    );
  }
}

/// The mixes that are put together anew every day.
class DailyMixShelf extends StatelessWidget {
  const DailyMixShelf({super.key, required this.mixes});

  final List<DailyMix> mixes;

  static const _colors = [
    (Color(0xFF7A3FD0), Color(0xFF3B2A7A)),
    (Color(0xFFB5442F), Color(0xFF6B2340)),
    (Color(0xFF1F7F6F), Color(0xFF194A63)),
    (Color(0xFF9A6A1C), Color(0xFF5C3218)),
  ];

  @override
  Widget build(BuildContext context) {
    if (mixes.isEmpty) return const SizedBox.shrink();
    final l10n = context.l10n!;
    final colorScheme = Theme.of(context).colorScheme;
    final skin = appSkin.value;
    final size = (MediaQuery.sizeOf(context).width * 0.38).clamp(120.0, 180.0);

    return Column(
      children: [
        SectionHeader(
          title: l10n.madeForYou,
          icon: FluentIcons.calendar_star_24_filled,
        ),
        SizedBox(
          height: size + 46,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: mixes.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (context, index) {
              final mix = mixes[index];
              final colors = _colors[index % _colors.length];
              final title = l10n.dailyMix(mix.number);
              final artists = mix.artists.take(3).join(', ');

              return GestureDetector(
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => CollectionPage(
                      title: title,
                      subtitle: artists,
                      icon: FluentIcons.music_note_2_24_filled,
                      colors: colors,
                      load: ({refresh = false}) =>
                          loadDailyMix(mix, refresh: refresh),
                    ),
                  ),
                ),
                child: SizedBox(
                  width: size,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ClipRRect(
                        // Round covers would cut off the title.
                        borderRadius: BorderRadius.circular(
                          skin.coverRadius.clamp(0, 24),
                        ),
                        child: SizedBox.square(
                          dimension: size,
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              PlaylistArtwork(
                                playlistArtwork: (mix.cover ?? '').isEmpty
                                    ? null
                                    : mix.cover,
                                size: size,
                              ),
                              DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    stops: const [0.25, 1],
                                    colors: [
                                      colors.$1.withValues(alpha: 0.05),
                                      colors.$1,
                                    ],
                                  ),
                                ),
                              ),
                              Align(
                                alignment: Alignment.bottomLeft,
                                child: Padding(
                                  padding: const EdgeInsets.all(12),
                                  child: Text(
                                    title,
                                    style: skin
                                        .heading(19, Colors.white)
                                        .copyWith(height: 1.1),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        artists,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colorScheme.onSurfaceVariant,
                          fontSize: 12,
                          height: 1.3,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
