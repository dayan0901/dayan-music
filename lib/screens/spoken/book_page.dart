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
import 'package:musify/services/appearance_service.dart';
import 'package:musify/services/spoken/archive_books.dart';
import 'package:musify/services/spoken/spoken_word.dart';
import 'package:musify/utilities/flutter_toast.dart';
import 'package:musify/utilities/formatter.dart';
import 'package:musify/utilities/tv.dart';
import 'package:musify/widgets/mini_player_bottom_space.dart';
import 'package:musify/widgets/skins/playing_builder.dart';
import 'package:musify/widgets/spinner.dart';
import 'package:musify/widgets/spoken/spoken_cover.dart';

/// A book with its chapters.
class BookPage extends StatefulWidget {
  const BookPage({super.key, required this.book});

  final Map<String, dynamic> book;

  @override
  State<BookPage> createState() => _BookPageState();
}

class _BookPageState extends State<BookPage> {
  late Future<OpenBook> _loading = _load();

  Future<OpenBook> _load() async {
    try {
      return await openBook(widget.book);
    } catch (e, stackTrace) {
      logger.log('Book not opened', error: e, stackTrace: stackTrace);
      rethrow;
    }
  }

  void _play(List<Map<String, dynamic>> chapters, int index) {
    unawaited(
      audioHandler.addPlaylistToQueue(
        chapters,
        replace: true,
        startIndex: index,
        shuffle: false,
      ),
    );
    if (isTv) unawaited(openPlayer(context));
  }

  /// The chapter to go on with.
  int _chapterOf(SpokenEntry? entry, List<Map<String, dynamic>> chapters) {
    if (entry == null || entry.isFinished) return 0;
    final index = chapters.indexWhere(
      (chapter) => chapter['ytid'] == entry.item['ytid'],
    );
    if (index < 0) return 0;
    final isOver =
        entry.length > Duration.zero &&
        entry.length - entry.position < const Duration(seconds: 15);
    return isOver && index + 1 < chapters.length ? index + 1 : index;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n!;
    return Scaffold(
      appBar: AppBar(
        actions: [
          ListenableBuilder(
            listenable: spokenLibrary,
            builder: (context, _) {
              final isSaved = spokenLibrary.isSaved(widget.book);
              return IconButton(
                tooltip: isSaved ? l10n.removeFromSaved : l10n.saveForLater,
                icon: Icon(
                  isSaved
                      ? FluentIcons.bookmark_24_filled
                      : FluentIcons.bookmark_24_regular,
                ),
                onPressed: () {
                  unawaited(
                    spokenLibrary.setSaved(widget.book, isSaved: !isSaved),
                  );
                  if (!isSaved) showToast(context, l10n.spokenLiked);
                },
              );
            },
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: FutureBuilder<OpenBook>(
        future: _loading,
        builder: (context, snapshot) {
          final open = snapshot.data;
          final chapters = open?.chapters ?? const <Map<String, dynamic>>[];
          return ListenableBuilder(
            listenable: spokenLibrary,
            builder: (context, _) {
              final entry = spokenLibrary.entry(spokenKey(widget.book));
              final start = _chapterOf(entry, chapters);
              return ListView.builder(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                itemCount: chapters.length + 3,
                itemBuilder: (context, index) => switch (index) {
                  0 => _buildHead(context, open),
                  1 => switch (snapshot.connectionState) {
                    ConnectionState.waiting => const Padding(
                      padding: EdgeInsets.all(40),
                      child: Center(child: Spinner()),
                    ),
                    _ when chapters.isEmpty => _buildProblem(context),
                    _ => _buildPlay(context, entry, chapters, start),
                  },
                  _ when index == chapters.length + 2 =>
                    const MiniPlayerBottomSpace(),
                  _ => _buildChapter(context, chapters, index - 2, entry),
                },
              );
            },
          );
        },
      ),
    );
  }

  Widget _buildHead(BuildContext context, OpenBook? open) {
    final colors = Theme.of(context).colorScheme;
    final book = widget.book;
    final length = spokenLength(book['duration'] as int?);
    return Column(
      children: [
        SpokenCover(
          item: {...book, 'image': open?.cover ?? book['image']},
          width: 210,
          height: 210,
          radius: appSkin.value.coverRadius,
        ),
        const SizedBox(height: 18),
        Text(
          '${book['title']}',
          textAlign: TextAlign.center,
          style: appSkin.value.heading(24, colors.onSurface),
        ),
        const SizedBox(height: 6),
        Text(
          ['${book['artist']}', if (length.isNotEmpty) length].join(' · '),
          textAlign: TextAlign.center,
          style: TextStyle(color: colors.onSurfaceVariant, fontSize: 15),
        ),
        if (open != null && open.description.isNotEmpty)
          _Description(open.description),
        const SizedBox(height: 16),
      ],
    );
  }

  Widget _buildProblem(BuildContext context) => Padding(
    padding: const EdgeInsets.all(24),
    child: Column(
      children: [
        Text(context.l10n!.bookNotOpened, textAlign: TextAlign.center),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: () => setState(() => _loading = _load()),
          child: Text(context.l10n!.tryAgain),
        ),
      ],
    ),
  );

  Widget _buildPlay(
    BuildContext context,
    SpokenEntry? entry,
    List<Map<String, dynamic>> chapters,
    int start,
  ) {
    final l10n = context.l10n!;
    final isBegun = entry != null && !entry.isFinished;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        children: [
          SizedBox(
            width: double.infinity,
            height: 52,
            child: FilledButton.icon(
              icon: const Icon(FluentIcons.play_24_filled),
              label: Text(isBegun ? l10n.continueLabel : l10n.startListening),
              onPressed: () => _play(chapters, start),
            ),
          ),
          if (isBegun) ...[
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(value: entry.share, minHeight: 6),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildChapter(
    BuildContext context,
    List<Map<String, dynamic>> chapters,
    int index,
    SpokenEntry? entry,
  ) {
    final colors = Theme.of(context).colorScheme;
    final chapter = chapters[index];
    final heard = entry?.item['chapter'];
    final isCurrent = entry != null && heard == index;
    final isHeard =
        entry != null && (entry.isFinished || (heard is int && index < heard));
    final seconds = chapter['duration'];
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 8),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      leading: SizedBox(
        width: 32,
        child: Center(
          child: isHeard
              ? Icon(
                  FluentIcons.checkmark_circle_24_filled,
                  color: colors.primary,
                )
              : isCurrent
              ? PlayingBuilder(
                  builder: (_, isPlaying) => MusicBars(
                    color: colors.primary,
                    size: const Size(20, 18),
                    isActive:
                        isPlaying &&
                        audioHandler.currentSong?['ytid'] == chapter['ytid'],
                  ),
                )
              : Text(
                  '${index + 1}',
                  style: TextStyle(color: colors.onSurfaceVariant),
                ),
        ),
      ),
      title: Text(
        '${chapter['title']}',
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: isCurrent ? colors.primary : colors.onSurface,
          fontWeight: isCurrent ? FontWeight.w700 : FontWeight.w500,
        ),
      ),
      trailing: seconds is int
          ? Text(
              formatDuration(seconds),
              style: TextStyle(color: colors.onSurfaceVariant, fontSize: 12.5),
            )
          : null,
      onTap: () => _play(chapters, index),
    );
  }
}

/// A few lines about the book, all of them after a tap.
class _Description extends StatefulWidget {
  const _Description(this.text);

  final String text;

  @override
  State<_Description> createState() => _DescriptionState();
}

class _DescriptionState extends State<_Description> {
  bool _isOpen = false;

  @override
  Widget build(BuildContext context) => InkWell(
    borderRadius: BorderRadius.circular(12),
    onTap: () => setState(() => _isOpen = !_isOpen),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(8, 12, 8, 4),
      child: AnimatedSize(
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOutCubic,
        alignment: Alignment.topCenter,
        child: Text(
          widget.text,
          maxLines: _isOpen ? null : 4,
          overflow: _isOpen ? null : TextOverflow.ellipsis,
          style: TextStyle(
            height: 1.4,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    ),
  );
}
