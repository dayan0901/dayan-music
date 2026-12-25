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
import 'package:musify/screens/spoken/spoken_list_page.dart';
import 'package:musify/services/appearance_service.dart';
import 'package:musify/services/spoken/archive_books.dart';
import 'package:musify/services/spoken/podcasts.dart';
import 'package:musify/services/spoken/spoken_word.dart';
import 'package:musify/widgets/mini_player_bottom_space.dart';
import 'package:musify/widgets/spoken/spoken_shelf.dart';

extension PodcastTopicLook on PodcastTopic {
  String label(BuildContext context) {
    final l10n = context.l10n!;
    return switch (this) {
      PodcastTopic.stories => l10n.topicStories,
      PodcastTopic.motivation => l10n.topicMotivation,
      PodcastTopic.urduHindi => l10n.topicUrduHindi,
      PodcastTopic.science => l10n.topicScience,
      PodcastTopic.trueCrime => l10n.topicTrueCrime,
      PodcastTopic.history => l10n.topicHistory,
      PodcastTopic.technology => l10n.topicTechnology,
      PodcastTopic.business => l10n.topicBusiness,
      PodcastTopic.faith => l10n.topicFaith,
      PodcastTopic.health => l10n.topicHealth,
      PodcastTopic.comedy => l10n.topicComedy,
      PodcastTopic.sport => l10n.topicSport,
    };
  }

  IconData get icon => switch (this) {
    PodcastTopic.stories => FluentIcons.chat_24_filled,
    PodcastTopic.motivation => FluentIcons.arrow_trending_24_filled,
    PodcastTopic.urduHindi => FluentIcons.translate_24_filled,
    PodcastTopic.science => FluentIcons.beaker_24_filled,
    PodcastTopic.trueCrime => FluentIcons.search_24_filled,
    PodcastTopic.history => FluentIcons.hourglass_24_filled,
    PodcastTopic.technology => FluentIcons.bot_24_filled,
    PodcastTopic.business => FluentIcons.briefcase_24_filled,
    PodcastTopic.faith => FluentIcons.weather_moon_24_filled,
    PodcastTopic.health => FluentIcons.heart_pulse_24_filled,
    PodcastTopic.comedy => FluentIcons.emoji_laugh_24_filled,
    PodcastTopic.sport => FluentIcons.sport_soccer_24_filled,
  };
}

extension BookGenreLook on BookGenre {
  String label(BuildContext context) {
    final l10n = context.l10n!;
    return switch (this) {
      BookGenre.adventure => l10n.genreAdventure,
      BookGenre.mystery => l10n.genreMystery,
      BookGenre.children => l10n.genreChildren,
      BookGenre.scienceFiction => l10n.genreScienceFiction,
      BookGenre.romance => l10n.genreRomance,
      BookGenre.horror => l10n.genreHorror,
      BookGenre.wisdom => l10n.genreWisdom,
      BookGenre.history => l10n.topicHistory,
      BookGenre.humor => l10n.topicComedy,
      BookGenre.poetry => l10n.genrePoetry,
    };
  }

  IconData get icon => switch (this) {
    BookGenre.adventure => FluentIcons.compass_northwest_24_filled,
    BookGenre.mystery => FluentIcons.search_24_filled,
    BookGenre.children => FluentIcons.balloon_24_filled,
    BookGenre.scienceFiction => FluentIcons.rocket_24_filled,
    BookGenre.romance => FluentIcons.heart_24_filled,
    BookGenre.horror => FluentIcons.weather_moon_24_filled,
    BookGenre.wisdom => FluentIcons.lightbulb_24_filled,
    BookGenre.history => FluentIcons.hourglass_24_filled,
    BookGenre.humor => FluentIcons.emoji_laugh_24_filled,
    BookGenre.poetry => FluentIcons.text_quote_24_filled,
  };
}

/// The podcasts or the audiobooks on the home screen.
class SpokenHome extends StatefulWidget {
  const SpokenHome({super.key, required this.kind});

  final SpokenKind kind;

  @override
  State<SpokenHome> createState() => _SpokenHomeState();
}

class _SpokenHomeState extends State<SpokenHome> {
  /// Counts up to build and load everything again.
  int _round = 0;

  bool get _isPodcasts => widget.kind == SpokenKind.podcast;

  void _showAll(String title, List<Map<String, dynamic>> items) => unawaited(
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SpokenListPage(title: title, items: items),
      ),
    ),
  );

  Widget _shelf(
    String id,
    String title,
    IconData icon,
    Future<List<Map<String, dynamic>>> Function({bool refresh}) load, {
    String? emptyText,
  }) => LoadingSpokenShelf(
    key: ValueKey('$id-$_round'),
    title: title,
    icon: icon,
    emptyText: emptyText,
    load: () => load(refresh: _round > 0),
    onMore: (items) => _showAll(title, items),
  );

  List<Widget> _buildShelves(BuildContext context) {
    final l10n = context.l10n!;
    final language = Localizations.localeOf(context).languageCode;
    return [
      _shelf(
        'you',
        l10n.recommendedForYou,
        FluentIcons.sparkle_24_filled,
        ({refresh = false}) => loadSpokenForYou(widget.kind, refresh: refresh),
        emptyText: l10n.spokenNothingFound,
      ),
      if (_isPodcasts)
        for (final topic in podcastTopics)
          _shelf(
            topic.name,
            topic.label(context),
            topic.icon,
            ({refresh = false}) => loadPodcastTopic(topic, refresh: refresh),
          )
      else ...[
        if (language != 'en' && bookLanguages.containsKey(language))
          _shelf(
            'language',
            l10n.booksInYourLanguage,
            FluentIcons.translate_24_filled,
            ({refresh = false}) => loadBooksIn(language, refresh: refresh),
          ),
        for (final (index, genre) in bookGenres.indexed) ...[
          if (index == 1)
            _shelf(
              'urdu',
              l10n.topicUrduHindi,
              FluentIcons.translate_24_filled,
              loadUrduStories,
            ),
          _shelf(
            genre.name,
            genre.label(context),
            genre.icon,
            ({refresh = false}) => loadBookGenre(genre, refresh: refresh),
          ),
        ],
      ],
    ];
  }

  // Kept, as the order of the topics must not change while one is looking.
  List<Widget>? _shelves;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _shelves = null;
  }

  @override
  void didUpdateWidget(SpokenHome oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.kind != widget.kind) _shelves = null;
  }

  Future<void> _refresh() async {
    setState(() {
      _round++;
      _shelves = null;
    });
    await Future<void>.delayed(const Duration(milliseconds: 700));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n!;
    final colors = Theme.of(context).colorScheme;
    final shelves = _shelves ??= _buildShelves(context);
    final children = <Widget>[
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Material(
          color: colors.surfaceContainerHigh.withValues(alpha: 0.9),
          borderRadius: BorderRadius.circular(appSkin.value.pillRadius),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => unawaited(
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => SpokenSearchPage(kind: widget.kind),
                ),
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
              child: Row(
                children: [
                  Icon(FluentIcons.search_24_regular, color: colors.primary),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      _isPodcasts ? l10n.searchPodcasts : l10n.searchBooks,
                      style: TextStyle(color: colors.onSurfaceVariant),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      ListenableBuilder(
        listenable: spokenLibrary,
        builder: (context, _) {
          final entries = spokenLibrary.toContinue(widget.kind);
          return SpokenShelf(
            title: l10n.continueListening,
            icon: FluentIcons.play_circle_24_filled,
            items: [for (final entry in entries) entry.item],
            entries: entries,
          );
        },
      ),
      shelves.first,
      ListenableBuilder(
        listenable: spokenLibrary,
        builder: (context, _) => SpokenShelf(
          title: l10n.savedForLater,
          icon: FluentIcons.bookmark_24_filled,
          items: spokenLibrary.savedOf(widget.kind),
        ),
      ),
      ...shelves.skip(1),
      if (!_isPodcasts)
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 24, 8, 8),
          child: Text(
            l10n.librivoxNote,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
          ),
        ),
      const MiniPlayerBottomSpace(),
    ];

    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
        itemCount: children.length,
        itemBuilder: (_, index) => children[index],
      ),
    );
  }
}
