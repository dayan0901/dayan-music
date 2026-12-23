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
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/widgets/confirmation_dialog.dart';
import 'package:musify/widgets/edit_playlist_dialog.dart';
import 'package:musify/widgets/playlist_artwork.dart';

/// Edits a playlist in one place: name and cover, order, and which songs are
/// in it. Pops with the changed playlist, or null when nothing was saved.
class PlaylistEditorPage extends StatefulWidget {
  const PlaylistEditorPage({super.key, required this.playlist});

  final Map playlist;

  @override
  State<PlaylistEditorPage> createState() => _PlaylistEditorPageState();
}

/// A song with an identity of its own, as a playlist may hold it twice.
class _Entry {
  _Entry(this.song);

  final Map song;
  final key = UniqueKey();
}

class _PlaylistEditorPageState extends State<PlaylistEditorPage> {
  late Map _details = widget.playlist;
  late List<_Entry> _entries = (widget.playlist['list'] as List? ?? const [])
      .whereType<Map>()
      .map(_Entry.new)
      .toList();
  final Set<_Entry> _selected = {};

  /// Earlier versions of the list for the undo button.
  final List<List<_Entry>> _undo = [];
  bool _hasNewDetails = false;

  bool get _hasChanges => _undo.isNotEmpty || _hasNewDetails;

  void _change(void Function(List<_Entry> entries) edit) {
    setState(() {
      _undo.add(_entries);
      _entries = List.of(_entries);
      edit(_entries);
      _selected.retainAll(_entries);
    });
  }

  void _toggle(_Entry entry) {
    setState(() {
      if (!_selected.remove(entry)) _selected.add(entry);
    });
  }

  void _moveSelected({required bool toTop}) {
    final moved = _entries.where(_selected.contains).toList();
    _change((entries) {
      entries
        ..removeWhere(_selected.contains)
        ..insertAll(toTop ? 0 : entries.length, moved);
    });
  }

  Future<void> _editDetails() async {
    final result = await showDialog<Map>(
      context: context,
      builder: (_) => EditPlaylistDialog(playlistData: _details),
    );
    if (result == null || !mounted) return;
    setState(() {
      _details = {..._details, ...result};
      _hasNewDetails = true;
    });
  }

  void _save() => Navigator.pop(context, {
    ..._details,
    'list': [for (final entry in _entries) entry.song],
  });

  Future<void> _confirmDiscard() async {
    final discard = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => ConfirmationDialog(
        confirmationMessage: dialogContext.l10n!.discardChanges,
        submitMessage: dialogContext.l10n!.discard,
        onCancel: () => Navigator.pop(dialogContext, false),
        onSubmit: () => Navigator.pop(dialogContext, true),
      ),
    );
    if ((discard ?? false) && mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n!;
    final colors = Theme.of(context).colorScheme;

    return PopScope(
      canPop: !_hasChanges,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmDiscard();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            icon: const Icon(FluentIcons.dismiss_24_regular),
            tooltip: l10n.cancel,
            onPressed: () => Navigator.maybePop(context),
          ),
          title: Text(l10n.editPlaylist),
          actions: [
            IconButton(
              icon: const Icon(FluentIcons.arrow_undo_24_regular),
              tooltip: l10n.undo,
              onPressed: _undo.isEmpty
                  ? null
                  : () => setState(() {
                      _entries = _undo.removeLast();
                      _selected.retainAll(_entries);
                    }),
            ),
            TextButton(
              onPressed: _hasChanges ? _save : null,
              child: Text(l10n.save),
            ),
            const SizedBox(width: 8),
          ],
        ),
        body: SafeArea(
          child: ReorderableListView.builder(
            padding: const EdgeInsets.only(bottom: 16),
            buildDefaultDragHandles: false,
            header: _buildDetails(colors),
            itemCount: _entries.length,
            onReorderStart: (_) => HapticFeedback.selectionClick(),
            onReorderItem: (from, to) => _change(
              (entries) => entries.insert(to, entries.removeAt(from)),
            ),
            proxyDecorator: (child, _, _) => Material(
              color: colors.surfaceContainerHighest,
              elevation: 8,
              borderRadius: BorderRadius.circular(12),
              child: child,
            ),
            itemBuilder: (context, index) =>
                _buildEntry(_entries[index], index, colors),
          ),
        ),
        bottomNavigationBar: _selected.isEmpty ? null : _buildActions(colors),
      ),
    );
  }

  Widget _buildDetails(ColorScheme colors) {
    return ListTile(
      contentPadding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      onTap: _editDetails,
      leading: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: PlaylistArtwork(
          playlistArtwork: _details['image']?.toString(),
          size: 56,
          iconSize: 24,
        ),
      ),
      title: Text(
        _details['title']?.toString() ?? '',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: colors.onSurface,
          fontSize: 18,
          fontWeight: FontWeight.w700,
        ),
      ),
      subtitle: Text(
        context.l10n!.editorHint,
        style: TextStyle(color: colors.onSurfaceVariant),
      ),
      trailing: Icon(FluentIcons.edit_24_regular, color: colors.primary),
    );
  }

  Widget _buildEntry(_Entry entry, int index, ColorScheme colors) {
    final song = entry.song;
    final isSelected = _selected.contains(entry);
    final image = [song['lowResImage'], song['image']]
        .map((value) => value?.toString() ?? '')
        .firstWhere((value) => value.isNotEmpty, orElse: () => '');

    return Dismissible(
      key: entry.key,
      direction: DismissDirection.endToStart,
      onDismissed: (_) => _change((entries) => entries.remove(entry)),
      background: Container(
        color: colors.errorContainer,
        alignment: AlignmentDirectional.centerEnd,
        padding: const EdgeInsetsDirectional.only(end: 24),
        child: Icon(
          FluentIcons.delete_24_regular,
          color: colors.onErrorContainer,
        ),
      ),
      child: ListTile(
        selected: isSelected,
        selectedTileColor: colors.primaryContainer,
        contentPadding: const EdgeInsetsDirectional.only(start: 16),
        onTap: () => _toggle(entry),
        leading: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: Stack(
            alignment: Alignment.center,
            children: [
              PlaylistArtwork(
                playlistArtwork: image.isEmpty ? null : image,
                cubeIcon: FluentIcons.music_note_1_24_regular,
                size: 46,
                iconSize: 20,
              ),
              if (isSelected)
                Container(
                  width: 46,
                  height: 46,
                  color: colors.primary.withValues(alpha: 0.85),
                  child: Icon(
                    FluentIcons.checkmark_24_filled,
                    color: colors.onPrimary,
                  ),
                ),
            ],
          ),
        ),
        title: Text(
          song['title']?.toString() ?? '',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: colors.onSurface,
            fontWeight: FontWeight.w600,
          ),
        ),
        subtitle: Text(
          song['artist']?.toString() ?? '',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: colors.onSurfaceVariant),
        ),
        trailing: ReorderableDragStartListener(
          index: index,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Icon(
              FluentIcons.re_order_dots_vertical_24_regular,
              color: colors.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildActions(ColorScheme colors) {
    final l10n = context.l10n!;
    return Material(
      color: colors.surfaceContainerHigh,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: Row(
            children: [
              const SizedBox(width: 8),
              Text(
                '${_selected.length}',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              const Spacer(),
              IconButton(
                icon: const Icon(FluentIcons.arrow_upload_24_regular),
                tooltip: l10n.moveToTop,
                onPressed: () => _moveSelected(toTop: true),
              ),
              IconButton(
                icon: const Icon(FluentIcons.arrow_download_24_regular),
                tooltip: l10n.moveToBottom,
                onPressed: () => _moveSelected(toTop: false),
              ),
              TextButton.icon(
                icon: const Icon(FluentIcons.delete_24_regular),
                label: Text(l10n.remove),
                style: TextButton.styleFrom(foregroundColor: colors.error),
                onPressed: () {
                  final removed = Set.of(_selected);
                  _change((entries) => entries.removeWhere(removed.contains));
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}
