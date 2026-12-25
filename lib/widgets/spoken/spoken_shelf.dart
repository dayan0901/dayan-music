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
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/main.dart';
import 'package:musify/screens/now_playing_page.dart';
import 'package:musify/screens/spoken/book_page.dart';
import 'package:musify/services/appearance_service.dart';
import 'package:musify/services/spoken/archive_books.dart';
import 'package:musify/services/spoken/spoken_word.dart';
import 'package:musify/utilities/flutter_toast.dart';
import 'package:musify/utilities/tv.dart';
import 'package:musify/widgets/section_header.dart';
import 'package:musify/widgets/skeleton.dart';
import 'package:musify/widgets/spoken/spoken_cover.dart';
import 'package:musify/widgets/tv/remote_tap.dart';

/// Opens a book, or plays an episode and puts the others of [list] behind it.
void openSpoken(BuildContext context, Map item, List<Map> list) {
  if (item['bookId'] != null) {
    unawaited(
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => BookPage(
            book: item['chapter'] == null
                ? Map<String, dynamic>.from(item)
                : bookOfChapter(item),
          ),
        ),
      ),
    );
    return;
  }
  final episodes = [
    for (final other in list)
      if (other['bookId'] == null) other,
  ];
  final index = episodes.indexWhere((other) => other['ytid'] == item['ytid']);
  unawaited(
    audioHandler.addPlaylistToQueue(
      index < 0 ? [item] : episodes.sublist(index),
      replace: true,
      startIndex: 0,
      shuffle: false,
    ),
  );
  if (isTv) unawaited(openPlayer(context));
}

/// Saves [item] or shows less like it.
Future<void> showSpokenMenu(
  BuildContext context,
  Map item, {
  bool isInProgress = false,
}) async {
  final l10n = context.l10n!;
  unawaited(HapticFeedback.mediumImpact());
  final isSaved = spokenLibrary.isSaved(item);
  final choice = await showModalBottomSheet<String>(
    context: context,
    useRootNavigator: true,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: SpokenCover(item: item, width: 48, height: 48, radius: 10),
            title: Text(
              '${item['bookTitle'] ?? item['title']}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text('${item['artist']}', maxLines: 1),
          ),
          for (final (id, icon, label) in [
            (
              'save',
              isSaved
                  ? FluentIcons.bookmark_24_filled
                  : FluentIcons.bookmark_24_regular,
              isSaved ? l10n.removeFromSaved : l10n.saveForLater,
            ),
            if (isInProgress)
              ('forget', FluentIcons.dismiss_24_regular, l10n.remove),
            (
              'hide',
              FluentIcons.thumb_dislike_24_regular,
              l10n.showLessLikeThis,
            ),
          ])
            ListTile(
              leading: Icon(icon),
              title: Text(label),
              onTap: () => Navigator.pop(context, id),
            ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
  if (choice == null) return;
  final entry = item['chapter'] == null ? item : bookOfChapter(item);
  switch (choice) {
    case 'save':
      await spokenLibrary.setSaved(entry, isSaved: !isSaved);
      if (context.mounted && !isSaved) showToast(context, l10n.spokenLiked);
    case 'forget':
      await spokenLibrary.forget(spokenKey(item));
    case 'hide':
      await spokenLibrary.setHidden(entry, isHidden: true);
      if (context.mounted) showToast(context, l10n.spokenDisliked);
  }
}

/// A row of episodes or books that can be moved sideways.
class SpokenShelf extends StatelessWidget {
  const SpokenShelf({
    super.key,
    required this.title,
    required this.icon,
    required this.items,
    this.entries,
    this.onMore,
  });

  final String title;
  final IconData icon;
  final List<Map> items;

  /// How far the user got with each of [items], for what they began.
  final List<SpokenEntry>? entries;
  final VoidCallback? onMore;

  static const _gap = 12.0;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    final width = MediaQuery.sizeOf(context).width;
    final isBooks = items.first['bookId'] != null;
    final cardWidth = isBooks
        ? (width * 0.36).clamp(124.0, 170.0)
        : (width * 0.58).clamp(200.0, 280.0);
    final coverHeight = isBooks ? cardWidth : cardWidth * 9 / 16;
    final scaler = MediaQuery.textScalerOf(context);
    final height =
        coverHeight + 12 + scaler.scale(14) * 1.3 * 2 + scaler.scale(12) * 1.35;

    return Column(
      children: [
        SectionHeader(
          title: title,
          icon: icon,
          actionButton: onMore == null
              ? null
              : TextButton(
                  onPressed: onMore,
                  child: Text(context.l10n!.showAll),
                ),
        ),
        SizedBox(
          height: height + 4,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: items.length,
            separatorBuilder: (_, _) => const SizedBox(width: _gap),
            itemBuilder: (context, index) => SizedBox(
              width: cardWidth,
              child: _SpokenCard(
                item: items[index],
                list: items,
                entry: entries?[index],
                width: cardWidth,
                coverHeight: coverHeight,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _SpokenCard extends StatelessWidget {
  const _SpokenCard({
    required this.item,
    required this.list,
    required this.entry,
    required this.width,
    required this.coverHeight,
  });

  final Map item;
  final List<Map> list;
  final SpokenEntry? entry;
  final double width;
  final double coverHeight;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final length = spokenLength(
      (item['chapter'] == null ? item['duration'] : item['bookSeconds'])
          as int?,
    );
    return RemoteTap(
      onTap: () => openSpoken(context, item, list),
      onLongPress: () =>
          showSpokenMenu(context, item, isInProgress: entry != null),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Stack(
            children: [
              SpokenCover(
                item: item,
                width: width,
                height: coverHeight,
                radius: appSkin.value.coverRadius,
              ),
              if (length.isNotEmpty)
                PositionedDirectional(
                  end: 6,
                  bottom: entry == null ? 6 : 12,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.72),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      length,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              if (entry case final entry?)
                Positioned(
                  left: 8,
                  right: 8,
                  bottom: 5,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(2),
                    child: LinearProgressIndicator(
                      value: entry.share,
                      minHeight: 4,
                      color: colors.primary,
                      backgroundColor: Colors.white.withValues(alpha: 0.35),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '${item['bookTitle'] ?? item['title']}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: colors.onSurface,
              fontSize: 14,
              height: 1.3,
              fontWeight: FontWeight.w600,
            ),
          ),
          Text(
            '${item['artist']}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: colors.onSurfaceVariant,
              fontSize: 12,
              height: 1.35,
            ),
          ),
        ],
      ),
    );
  }
}

/// A shelf that loads when it is about to be seen.
class LoadingSpokenShelf extends StatefulWidget {
  const LoadingSpokenShelf({
    super.key,
    required this.title,
    required this.icon,
    required this.load,
    this.onMore,
    this.emptyText,
  });

  /// Shown in place of an empty shelf.
  final String? emptyText;

  final String title;
  final IconData icon;
  final Future<List<Map<String, dynamic>>> Function() load;
  final void Function(List<Map<String, dynamic>> items)? onMore;

  @override
  State<LoadingSpokenShelf> createState() => _LoadingSpokenShelfState();
}

class _LoadingSpokenShelfState extends State<LoadingSpokenShelf>
    with AutomaticKeepAliveClientMixin {
  late final Future<List<Map<String, dynamic>>> _items = widget.load();

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: _items,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const ShelfSkeleton();
        }
        final items = snapshot.data ?? const <Map<String, dynamic>>[];
        return ListenableBuilder(
          listenable: spokenLibrary,
          builder: (context, _) {
            final visible = [
              for (final item in items)
                if (!spokenLibrary.isHidden(item)) item,
            ];
            if (visible.isEmpty && widget.emptyText != null) {
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Text(widget.emptyText!, textAlign: TextAlign.center),
              );
            }
            return SpokenShelf(
              title: widget.title,
              icon: widget.icon,
              items: visible.take(12).toList(),
              onMore: widget.onMore == null || visible.length < 4
                  ? null
                  : () => widget.onMore!(visible),
            );
          },
        );
      },
    );
  }
}

/// One line in a list of episodes or books.
class SpokenTile extends StatelessWidget {
  const SpokenTile({super.key, required this.item, required this.list});

  final Map item;
  final List<Map> list;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final isBook = item['bookId'] != null;
    final length = spokenLength(item['duration'] as int?);
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      leading: SpokenCover(
        item: item,
        width: isBook ? 58 : 92,
        height: isBook ? 58 : 54,
        radius: 12,
      ),
      title: Text(
        '${item['title']}',
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: colors.onSurface,
          fontWeight: FontWeight.w600,
          fontSize: 15,
        ),
      ),
      subtitle: Text(
        ['${item['artist']}', if (length.isNotEmpty) length].join(' · '),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: colors.onSurfaceVariant, fontSize: 13),
      ),
      trailing: IconButton(
        tooltip: MaterialLocalizations.of(context).moreButtonTooltip,
        icon: const Icon(FluentIcons.more_vertical_24_regular, size: 20),
        onPressed: () => showSpokenMenu(context, item),
      ),
      onTap: () => openSpoken(context, item, list),
      onLongPress: () => showSpokenMenu(context, item),
    );
  }
}
