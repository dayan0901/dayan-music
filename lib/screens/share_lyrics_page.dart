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

import 'dart:io';
import 'dart:ui' as ui;

import 'package:audio_service/audio_service.dart';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/main.dart';
import 'package:musify/services/lyrics/lyrics_models.dart';
import 'package:musify/utilities/flutter_toast.dart';
import 'package:musify/widgets/dayan_logo.dart';
import 'package:musify/widgets/song_artwork.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// Turns a few lines of a song into a picture to share.
class ShareLyricsPage extends StatefulWidget {
  const ShareLyricsPage({
    super.key,
    required this.metadata,
    required this.lyrics,
    this.initialLine = 0,
  });

  final MediaItem metadata;
  final Lyrics lyrics;
  final int initialLine;

  @override
  State<ShareLyricsPage> createState() => _ShareLyricsPageState();
}

class _ShareLyricsPageState extends State<ShareLyricsPage> {
  /// Keeps the text readable and the quote short.
  static const _maxLines = 4;

  final _cardKey = GlobalKey();
  late final List<String> _lines = widget.lyrics.text
      .split('\n')
      .map((line) => line.trim())
      .where((line) => line.isNotEmpty)
      .toList();

  /// The selected lines are always next to each other.
  late int _first = widget.initialLine.clamp(0, _lines.length - 1);
  late int _last = _first;
  bool _isSharing = false;

  void _tapLine(int index) {
    setState(() {
      final first = index < _first ? index : _first;
      final last = index > _last ? index : _last;
      final isInside = index >= _first && index <= _last;
      if (isInside || last - first >= _maxLines) {
        _first = _last = index;
      } else {
        _first = first;
        _last = last;
      }
    });
  }

  Future<void> _share() async {
    setState(() => _isSharing = true);
    try {
      final boundary =
          _cardKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 3);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      final directory = await getTemporaryDirectory();
      final file = File('${directory.path}/dayan-lyrics.png');
      await file.writeAsBytes(data!.buffer.asUint8List());
      await SharePlus.instance.share(
        ShareParams(files: [XFile(file.path, mimeType: 'image/png')]),
      );
    } catch (e, stackTrace) {
      logger.log('Sharing lyrics failed', error: e, stackTrace: stackTrace);
      if (mounted) showToast(context, context.l10n!.error);
    } finally {
      if (mounted) setState(() => _isSharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n!;
    final colors = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: Text(l10n.shareLyrics)),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
              child: RepaintBoundary(
                key: _cardKey,
                child: _LyricsCardImage(
                  metadata: widget.metadata,
                  text: _lines.sublist(_first, _last + 1).join('\n'),
                ),
              ),
            ),
            Text(
              l10n.pickLines,
              style: TextStyle(color: colors.onSurfaceVariant),
            ),
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.all(16),
                itemCount: _lines.length,
                itemBuilder: (context, index) {
                  final isSelected = index >= _first && index <= _last;
                  return InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => _tapLine(index),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      child: Text(
                        _lines[index],
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: isSelected
                              ? FontWeight.w700
                              : FontWeight.w500,
                          color: isSelected
                              ? colors.primary
                              : colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(50),
                ),
                onPressed: _isSharing ? null : _share,
                icon: const Icon(FluentIcons.share_24_regular),
                label: Text(l10n.share),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LyricsCardImage extends StatelessWidget {
  const _LyricsCardImage({required this.metadata, required this.text});

  final MediaItem metadata;
  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [colors.tertiaryContainer, colors.surface],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SongArtworkWidget(metadata: metadata, size: 44, borderRadius: 8),
              const SizedBox(width: 12),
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
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      metadata.artist ?? '',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Text(
            text,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 22,
              height: 1.3,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 20),
          const DayanWordmark(height: 16),
        ],
      ),
    );
  }
}
