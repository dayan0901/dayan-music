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
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/constants/app_constants.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/main.dart';
import 'package:musify/screens/friends/friends_page.dart';
import 'package:musify/screens/now_playing_page.dart';
import 'package:musify/screens/recap/recap_page.dart';
import 'package:musify/screens/welcome/welcome_page.dart';
import 'package:musify/services/friends/friends_app.dart';
import 'package:musify/services/friends/invite_links.dart';
import 'package:musify/services/monthly_recap.dart';
import 'package:musify/services/profile_service.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/services/support_service.dart';
import 'package:musify/services/usage_counter.dart';
import 'package:musify/services/web/web_player.dart';
import 'package:musify/utilities/flutter_bottom_sheet.dart'
    show closeCurrentBottomSheet;
import 'package:musify/utilities/tv.dart';
import 'package:musify/widgets/friends/listen_banner.dart';
import 'package:musify/widgets/home/coffee_sheet.dart';
import 'package:musify/widgets/home/section_switch.dart';
import 'package:musify/widgets/home/update_notice.dart';
import 'package:musify/widgets/mini_player.dart';
import 'package:musify/widgets/song_artwork.dart';
import 'package:musify/widgets/tour/app_tour.dart';
import 'package:musify/widgets/tv/remote_tap.dart';

class BottomNavigationPage extends StatefulWidget {
  const BottomNavigationPage({required this.child, super.key});

  final StatefulNavigationShell child;

  @override
  State<BottomNavigationPage> createState() => _BottomNavigationPageState();
}

class _BottomNavigationPageState extends State<BottomNavigationPage>
    with WidgetsBindingObserver {
  late final _miniPlayerVisibilityStream = audioHandler.mediaItem
      .map((mediaItem) => (mediaItem != null, isWebVideo(mediaItem)))
      .distinct()
      .map((state) => state.$1);

  bool? _previousOfflineMode;

  /// Track the previously selected shell branch to detect reselects.
  int? _previousShellIndex;

  @override
  void initState() {
    super.initState();
    pendingInvite.addListener(_answerInvite);
    pendingChat.addListener(_openChat);
    WidgetsBinding.instance.addObserver(this);
    // After the startup animation.
    Timer(const Duration(milliseconds: 1900), _welcome);
  }

  @override
  void dispose() {
    pendingInvite.removeListener(_answerInvite);
    pendingChat.removeListener(_openChat);
    WidgetsBinding.instance.removeObserver(this);
    _railFocus.dispose();
    super.dispose();
  }

  bool _isWelcomed = false;

  /// Around the menu at the side; it is never selected itself.
  final _railFocus = FocusNode(canRequestFocus: false, skipTraversal: true);

  /// New users introduce themselves first. A link that opened the app waits
  /// until then, as the friend should see a name.
  Future<void> _welcome() async {
    if (!mounted) return;
    if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.paused &&
        !offlineMode.value) {
      usageCounter.start();
    }
    final isNew = userProfile.value == null;
    if (isNew) await showWelcome(context);
    if (isNew && !isTv && !offlineMode.value && mounted) {
      widget.child.goBranch(0);
      await WidgetsBinding.instance.endOfFrame;
      if (mounted) await showTour(context);
    }
    _isWelcomed = true;
    if (isTv && mounted) {
      _railFocus.descendants
          .where((node) => node.canRequestFocus)
          .firstOrNull
          ?.requestFocus();
    }
    _openChat();
    _answerInvite();
    unawaited(_offerSomething(isNew: isNew));
  }

  /// The recap of the month comes first; one thing at a time is enough.
  Future<void> _offerSomething({bool isNew = false}) async {
    final recap = isNew || isTv ? null : dueRecap();
    if (recap != null &&
        !_isRecapOffered &&
        mounted &&
        (ModalRoute.of(context)?.isCurrent ?? false) &&
        listenTogether.session == null) {
      _isRecapOffered = true;
      await openRecap(context, recap);
      return;
    }
    await _offerCoffee(isNew: isNew);
  }

  bool _isRecapOffered = false;
  DateTime? _leftAt;

  /// The app often stays open for days while it plays, so starting it is not
  /// the only moment to look.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      usageCounter.stop();
      _leftAt = DateTime.now();
    }
    if (state != AppLifecycleState.resumed) return;
    if (!offlineMode.value) usageCounter.start();
    // Whoever comes back later looks for songs, so music is first again.
    final leftAt = _leftAt;
    _leftAt = null;
    if (leftAt != null &&
        DateTime.now().difference(leftAt) > const Duration(minutes: 10)) {
      homeSection.value = null;
    }
    if (_isWelcomed) unawaited(_offerSomething());
  }

  bool _isOfferingCoffee = false;

  Future<void> _offerCoffee({bool isNew = false}) async {
    if (_isOfferingCoffee || offlineMode.value) return;
    _isOfferingCoffee = true;
    try {
      if (!await shouldAskForCoffee(isNew: isNew)) return;
      // Someone who came for something else is not disturbed.
      if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? false)) return;
      await showCoffeeSheet(context, supportReminder);
    } finally {
      _isOfferingCoffee = false;
    }
  }

  void _openChat() {
    final friendId = pendingChat.value;
    if (friendId == null || !_isWelcomed || !mounted) return;
    pendingChat.value = null;
    unawaited(openChat(context, friendId));
  }

  void _answerInvite() {
    final code = pendingInvite.value;
    if (code == null || !_isWelcomed || !mounted) return;
    pendingInvite.value = null;
    unawaited(answerInvite(context, code));
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: widget.child.currentIndex == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;

        final currentIndex = widget.child.currentIndex;
        if (currentIndex != 0) {
          widget.child.goBranch(0);
        } else {
          SystemNavigator.pop();
        }
      },
      child: ValueListenableBuilder<bool>(
        valueListenable: offlineMode,
        builder: (context, isOfflineMode, _) {
          if (_previousOfflineMode != null &&
              _previousOfflineMode != isOfflineMode) {
            SchedulerBinding.instance.addPostFrameCallback((_) {
              _handleOfflineModeChange(isOfflineMode);
            });
          }
          _previousOfflineMode = isOfflineMode;

          return LayoutBuilder(
            builder: (context, constraints) {
              final isLargeScreen = MediaQuery.of(context).size.width >= 600;
              final items = _getNavigationItems(isOfflineMode);

              return Scaffold(
                body: SafeArea(
                  child: Row(
                    children: [
                      if (isLargeScreen)
                        Focus(
                          focusNode: _railFocus,
                          child: NavigationRail(
                            labelType: isTv
                                ? NavigationRailLabelType.all
                                : NavigationRailLabelType.selected,
                            groupAlignment: isTv ? 0 : null,
                            destinations: items
                                .map(
                                  (item) => NavigationRailDestination(
                                    icon: item.show(item.icon),
                                    selectedIcon: item.show(item.selectedIcon),
                                    label: Text(item.label),
                                  ),
                                )
                                .toList(),
                            selectedIndex: _getCurrentIndex(
                              items,
                              isOfflineMode,
                            ),
                            onDestinationSelected: (index) =>
                                _onTabTapped(index, items),
                            unselectedLabelTextStyle: isTv
                                ? const TextStyle(
                                    fontFamily: 'Outfit',
                                    fontSize: 13,
                                  )
                                : null,
                            trailing: isTv ? const _RailPlayer() : null,
                          ),
                        ),
                      Expanded(
                        child: ListenableBuilder(
                          listenable: listenTogether,
                          builder: (context, _) => StreamBuilder<bool>(
                            initialData: audioHandler.mediaItem.value != null,
                            stream: _miniPlayerVisibilityStream,
                            builder: (context, snapshot) {
                              final mediaQuery = MediaQuery.of(context);
                              final bannerHeight =
                                  listenTogether.session == null
                                  ? 0.0
                                  : ListenBanner.height + 8;
                              final isMiniPlayerVisible =
                                  snapshot.data ?? false;
                              final bottomPadding = !isMiniPlayerVisible
                                  ? mediaQuery.padding.bottom + bannerHeight
                                  : mediaQuery.padding.bottom +
                                        miniPlayerTotalHeight +
                                        MiniPlayer.heightNow -
                                        MiniPlayer.playerHeight +
                                        bannerHeight;

                              // Nothing may hide below the small player, as
                              // a remote cannot push the page away.
                              if (isTv) {
                                return Column(
                                  children: [
                                    Expanded(child: widget.child),
                                    const ListenBanner(),
                                    const Padding(
                                      padding: EdgeInsets.fromLTRB(8, 6, 8, 0),
                                      child: MiniPlayer(),
                                    ),
                                  ],
                                );
                              }

                              return Stack(
                                alignment: Alignment.bottomCenter,
                                children: [
                                  MediaQuery(
                                    data: mediaQuery.copyWith(
                                      padding: mediaQuery.padding.copyWith(
                                        bottom: bottomPadding,
                                      ),
                                    ),
                                    child: widget.child,
                                  ),
                                  const Padding(
                                    padding: EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 8,
                                    ),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [ListenBanner(), MiniPlayer()],
                                    ),
                                  ),
                                ],
                              );
                            },
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                bottomNavigationBar: !isLargeScreen
                    ? NavigationBar(
                        selectedIndex: _getCurrentIndex(items, isOfflineMode),
                        labelBehavior: languageSetting == const Locale('en', '')
                            ? NavigationDestinationLabelBehavior
                                  .onlyShowSelected
                            : NavigationDestinationLabelBehavior.alwaysHide,
                        onDestinationSelected: (index) =>
                            _onTabTapped(index, items),
                        destinations: items
                            .map(
                              (item) => NavigationDestination(
                                icon: item.show(item.icon),
                                selectedIcon: item.show(item.selectedIcon),
                                label: item.label,
                              ),
                            )
                            .toList(),
                      )
                    : null,
              );
            },
          );
        },
      ),
    );
  }

  List<_NavigationItem> _getNavigationItems(bool isOfflineMode) {
    final items = <_NavigationItem>[
      _NavigationItem(
        icon: FluentIcons.home_24_regular,
        selectedIcon: FluentIcons.home_24_filled,
        label: context.l10n?.home ?? 'Home',
        shellIndex: 0,
      ),
    ];

    // Only add search tab in online mode
    if (!isOfflineMode) {
      items.add(
        _NavigationItem(
          icon: FluentIcons.search_24_regular,
          selectedIcon: FluentIcons.search_24_filled,
          label: context.l10n?.search ?? 'Search',
          shellIndex: 1,
        ),
      );
    }

    items.addAll([
      _NavigationItem(
        icon: FluentIcons.book_24_regular,
        selectedIcon: FluentIcons.book_24_filled,
        label: context.l10n?.library ?? 'Library',
        shellIndex: 2,
      ),
      _NavigationItem(
        icon: FluentIcons.settings_24_regular,
        selectedIcon: FluentIcons.settings_24_filled,
        label: context.l10n?.settings ?? 'Settings',
        shellIndex: 3,
      ),
    ]);

    return items;
  }

  void _handleOfflineModeChange(bool isOfflineMode) {
    if (!mounted) return;

    final currentRoute = GoRouterState.of(context).matchedLocation;

    // If we're switching to offline mode and currently on search tab
    if (isOfflineMode && currentRoute.startsWith('/search')) {
      // Navigate to home
      widget.child.goBranch(0);
    }
  }

  void _onTabTapped(int index, List<_NavigationItem> items) {
    if (index < items.length) {
      final item = items[index];
      final isReselect = _previousShellIndex == item.shellIndex;

      // Close any open bottom sheet before switching tabs
      closeCurrentBottomSheet();

      // If user taps the same tab again, reset it to initial state.
      // Otherwise, preserve the branch state.
      if (isReselect) {
        widget.child.goBranch(item.shellIndex, initialLocation: true);
      } else {
        widget.child.goBranch(item.shellIndex);
      }

      _previousShellIndex = item.shellIndex;
    }
  }

  int _getCurrentIndex(List<_NavigationItem> items, bool isOfflineMode) {
    final currentShellIndex = widget.child.currentIndex;

    if (items.isEmpty) return 0;

    // Try to find the current shell index in the available items
    final matchedIndex = items.indexWhere(
      (item) => item.shellIndex == currentShellIndex,
    );
    if (matchedIndex != -1) return matchedIndex;

    // If the Search branch (1) is active but Search is hidden in offline mode,
    // fall back to the Home tab.
    if (isOfflineMode && currentShellIndex == 1) return 0;

    // Final fallback: return the first tab to keep UI in a valid state.
    return 0;
  }
}

/// The song that is playing, in the menu of a television. It opens the player
/// from every page.
class _RailPlayer extends StatelessWidget {
  const _RailPlayer();

  @override
  Widget build(BuildContext context) => StreamBuilder<MediaItem?>(
    stream: audioHandler.mediaItem,
    initialData: audioHandler.mediaItem.value,
    builder: (context, snapshot) {
      final item = snapshot.data;
      if (item == null) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(top: 14),
        child: RemoteTap(
          onTap: () => unawaited(openPlayer(context)),
          child: SongArtworkWidget(
            metadata: item,
            size: 52,
            errorWidgetIconSize: 24,
            borderRadius: 14,
          ),
        ),
      );
    },
  );
}

class _NavigationItem {
  const _NavigationItem({
    required this.icon,
    required this.selectedIcon,
    required this.label,
    required this.shellIndex,
  });

  final IconData icon;
  final IconData selectedIcon;
  final String label;
  final int shellIndex;

  /// Settings get a dot while there is a new version.
  Widget show(IconData icon) => switch (shellIndex) {
    3 => UpdateDot(child: Icon(icon)),
    // Only one of the two icons is there at a time, and new users are shown
    // the one that is not selected.
    1 when icon == this.icon => TourTarget(
      spot: TourSpot.search,
      child: Icon(icon),
    ),
    2 when icon == this.icon => TourTarget(
      spot: TourSpot.library,
      child: Icon(icon),
    ),
    _ => Icon(icon),
  };
}
