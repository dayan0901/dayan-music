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

import 'package:audio_service/audio_service.dart';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/main.dart';
import 'package:musify/screens/share_lyrics_page.dart';
import 'package:musify/services/appearance_service.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/services/lyrics/lyrics_models.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/theme/skins.dart';
import 'package:musify/widgets/now_playing/synced_lyrics_view.dart';

Color _lyricsColor(BuildContext context) {
  final colors = Theme.of(context).colorScheme;
  // The deep accent would be harsh next to the soft colours of these looks.
  return const {
        AppSkin.nimi,
        AppSkin.sakura,
        AppSkin.ocean,
        AppSkin.rain,
      }.contains(appSkin.value)
      ? Color.lerp(colors.surfaceContainerHighest, colors.primary, 0.2)!
      : colors.tertiaryContainer;
}

/// Loads the lyrics of [metadata] and rebuilds with them. The builder gets
/// null while loading and when the song has none.
class SongLyricsBuilder extends StatefulWidget {
  const SongLyricsBuilder({
    super.key,
    required this.metadata,
    required this.builder,
  });

  final MediaItem metadata;
  final Widget Function(BuildContext context, Lyrics? lyrics, bool isLoading)
  builder;

  @override
  State<SongLyricsBuilder> createState() => _SongLyricsBuilderState();
}

class _SongLyricsBuilderState extends State<SongLyricsBuilder> {
  String? _loadedKey;
  Lyrics? _lyrics;
  bool _isLoading = false;

  String get _key => '${widget.metadata.artist} - ${widget.metadata.title}';

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void didUpdateWidget(SongLyricsBuilder oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_key != _loadedKey) unawaited(_load());
  }

  Future<void> _load() async {
    final key = _key;
    final metadata = widget.metadata;
    _loadedKey = key;
    _lyrics = null;

    final canHaveLyrics =
        !offlineMode.value && metadata.extras?['isLive'] != true;
    _isLoading = canHaveLyrics;
    if (!canHaveLyrics) return;

    Lyrics? result;
    try {
      result = await getSongLyricsResult(
        metadata.artist,
        metadata.title,
        duration: metadata.duration,
        album: metadata.album,
      );
    } catch (e, stackTrace) {
      logger.log('Lyrics failed to load', error: e, stackTrace: stackTrace);
    }

    if (!mounted || key != _loadedKey) return;
    setState(() {
      _lyrics = result == null || result.isEmpty ? null : result;
      _isLoading = false;
    });
  }

  @override
  Widget build(BuildContext context) =>
      widget.builder(context, _lyrics, _isLoading);
}

/// Live lyrics when the timing is known, plain text otherwise.
class LyricsText extends StatelessWidget {
  const LyricsText({super.key, required this.lyrics, this.isPreview = false});

  final Lyrics lyrics;
  final bool isPreview;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: syncedLyricsEnabled,
      builder: (context, syncedEnabled, _) {
        if (lyrics.isSynced && syncedEnabled) {
          return SyncedLyricsView(
            lyrics: lyrics,
            textColor: Colors.white,
            textAlign: TextAlign.start,
            fontSize: isPreview ? 24 : 28,
            isPreview: isPreview,
          );
        }
        return SingleChildScrollView(
          physics: isPreview
              ? const NeverScrollableScrollPhysics()
              : const BouncingScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          child: SizedBox(
            width: double.infinity,
            child: Text(
              formatPlainLyrics(lyrics),
              style: TextStyle(
                color: Colors.white,
                fontSize: isPreview ? 20 : 22,
                fontWeight: FontWeight.w600,
                height: 1.5,
              ),
            ),
          ),
        );
      },
    );
  }
}

/// The lyrics section below the player. Tapping it opens the full page.
class LyricsCard extends StatelessWidget {
  const LyricsCard({super.key, required this.lyrics, required this.height});

  static const headerHeight = 52.0;

  final Lyrics lyrics;
  final double height;

  @override
  Widget build(BuildContext context) {
    void open() => Navigator.of(context).push(
      PageRouteBuilder<void>(
        pageBuilder: (_, _, _) => const LyricsPage(),
        transitionsBuilder: (_, animation, _, child) => FadeTransition(
          opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
          child: child,
        ),
      ),
    );

    return Material(
      color: _lyricsColor(context),
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: open,
        child: SizedBox(
          height: height,
          child: Column(
            children: [
              SizedBox(
                height: headerHeight,
                child: Padding(
                  padding: const EdgeInsetsDirectional.only(start: 20, end: 16),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          context.l10n!.lyrics,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const Icon(
                        FluentIcons.arrow_maximize_24_regular,
                        color: Colors.white,
                        size: 20,
                      ),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: IgnorePointer(
                  child: LyricsText(lyrics: lyrics, isPreview: true),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Full-screen lyrics that follow the current song.
class LyricsPage extends StatelessWidget {
  const LyricsPage({super.key});

  void _share(BuildContext context, MediaItem metadata, Lyrics lyrics) {
    // Starts with the line being sung. Blank lines are not shown there.
    final index = lyrics.lineIndexAt(audioHandler.currentPositionData.position);
    final before = (lyrics.synced ?? const <LyricLine>[]).take(
      index < 0 ? 0 : index,
    );
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ShareLyricsPage(
          metadata: metadata,
          lyrics: lyrics,
          initialLine: before
              .where((line) => line.text.trim().isNotEmpty)
              .length,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _lyricsColor(context),
      body: SafeArea(
        child: StreamBuilder<MediaItem?>(
          stream: audioHandler.mediaItem,
          initialData: audioHandler.mediaItem.value,
          builder: (context, snapshot) {
            final metadata = snapshot.data;
            if (metadata == null) return const SizedBox.shrink();

            return Column(
              children: [
                Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(20, 8, 8, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              metadata.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 17,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              metadata.artist ?? '',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: Colors.white70),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: MaterialLocalizations.of(context)
                            .closeButtonTooltip,
                        icon: const Icon(FluentIcons.chevron_down_24_regular),
                        color: Colors.white,
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: SongLyricsBuilder(
                    metadata: metadata,
                    builder: (context, lyrics, isLoading) {
                      if (lyrics != null) {
                        return Column(
                          children: [
                            Expanded(child: LyricsText(lyrics: lyrics)),
                            TextButton.icon(
                              style: TextButton.styleFrom(
                                foregroundColor: Colors.white,
                              ),
                              icon: const Icon(FluentIcons.share_24_regular),
                              label: Text(context.l10n!.shareLyrics),
                              onPressed: () =>
                                  _share(context, metadata, lyrics),
                            ),
                          ],
                        );
                      }
                      return Center(
                        child: isLoading
                            ? const CircularProgressIndicator(
                                color: Colors.white,
                              )
                            : Text(
                                context.l10n!.lyricsNotAvailable,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 18,
                                ),
                              ),
                      );
                    },
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
