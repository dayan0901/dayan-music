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

import 'package:material_ui/material_ui.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/main.dart';
import 'package:musify/services/spoken/podcasts.dart';
import 'package:musify/services/spoken/spoken_word.dart';
import 'package:musify/widgets/custom_search_bar.dart';
import 'package:musify/widgets/mini_player_bottom_space.dart';
import 'package:musify/widgets/spinner.dart';
import 'package:musify/widgets/spoken/spoken_shelf.dart';

/// Everything of one shelf below each other.
class SpokenListPage extends StatelessWidget {
  const SpokenListPage({super.key, required this.title, required this.items});

  final String title;
  final List<Map<String, dynamic>> items;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(title)),
    body: _SpokenList(items: items),
  );
}

class _SpokenList extends StatelessWidget {
  const _SpokenList({required this.items});

  final List<Map<String, dynamic>> items;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: spokenLibrary,
    builder: (context, _) {
      final visible = [
        for (final item in items)
          if (!spokenLibrary.isHidden(item)) item,
      ];
      return ListView.builder(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        itemCount: visible.length + 1,
        itemBuilder: (_, index) => index == visible.length
            ? const MiniPlayerBottomSpace()
            : SpokenTile(item: visible[index], list: visible),
      );
    },
  );
}

/// Searches only podcasts or only books, so that no songs get in between.
class SpokenSearchPage extends StatefulWidget {
  const SpokenSearchPage({super.key, required this.kind});

  final SpokenKind kind;

  @override
  State<SpokenSearchPage> createState() => _SpokenSearchPageState();
}

class _SpokenSearchPageState extends State<SpokenSearchPage> {
  final _controller = TextEditingController();
  final _focus = FocusNode();
  Future<List<Map<String, dynamic>>>? _results;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _focus.requestFocus());
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _search(String words) {
    if (words.trim().isEmpty) return;
    _focus.unfocus();
    final results = searchSpoken(widget.kind, words.trim());
    unawaited(
      results.then<void>(
        (_) {},
        onError: (Object e, StackTrace stackTrace) => logger.log(
          'Spoken search failed',
          error: e,
          stackTrace: stackTrace,
        ),
      ),
    );
    setState(() => _results = results);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n!;
    final label = widget.kind == SpokenKind.podcast
        ? l10n.searchPodcasts
        : l10n.searchBooks;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.kind == SpokenKind.podcast ? l10n.podcasts : l10n.audiobooks,
        ),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: CustomSearchBar(
              controller: _controller,
              focusNode: _focus,
              labelText: label,
              onSubmitted: _search,
            ),
          ),
          Expanded(
            child: FutureBuilder<List<Map<String, dynamic>>>(
              future: _results,
              builder: (context, snapshot) {
                if (_results == null) return const SizedBox.shrink();
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: Spinner());
                }
                final items = snapshot.data ?? const <Map<String, dynamic>>[];
                return items.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.all(32),
                        child: Text(
                          l10n.spokenNothingFound,
                          textAlign: TextAlign.center,
                        ),
                      )
                    : _SpokenList(items: items);
              },
            ),
          ),
        ],
      ),
    );
  }
}
