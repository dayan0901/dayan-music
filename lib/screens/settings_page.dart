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
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/constants/app_constants.dart';
import 'package:musify/constants/version.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/main.dart';
import 'package:musify/screens/local_sync_page.dart';
import 'package:musify/screens/profile_page.dart';
import 'package:musify/screens/search_page.dart';
import 'package:musify/services/app_update.dart';
import 'package:musify/services/appearance_service.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/services/data_manager.dart';
import 'package:musify/services/listening_stats_service.dart';
import 'package:musify/services/local_sync_service.dart';
import 'package:musify/services/playlist_download_service.dart';
import 'package:musify/services/playlists_manager.dart';
import 'package:musify/services/profile_service.dart';
import 'package:musify/services/recent_searches.dart';
import 'package:musify/services/router_service.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/services/update_manager.dart';
import 'package:musify/services/usage_counter.dart';
import 'package:musify/services/wake_alarm.dart';
import 'package:musify/utilities/flutter_bottom_sheet.dart';
import 'package:musify/utilities/flutter_toast.dart';
import 'package:musify/utilities/language_utils.dart';
import 'package:musify/utilities/platform_utils.dart';
import 'package:musify/utilities/tv.dart';
import 'package:musify/widgets/bottom_sheet_bar.dart';
import 'package:musify/widgets/confirmation_dialog.dart';
import 'package:musify/widgets/custom_bar.dart';
import 'package:musify/widgets/home/update_notice.dart';
import 'package:musify/widgets/mini_player_bottom_space.dart';
import 'package:musify/widgets/now_playing/playback_speed_button.dart';
import 'package:musify/widgets/section_header.dart';
import 'package:musify/widgets/tour/app_tour.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final primaryColor = Theme.of(context).colorScheme.primary;
    final activatedColor = Theme.of(context).colorScheme.secondaryContainer;
    final inactivatedColor = Theme.of(context).colorScheme.surfaceContainerHigh;

    final content = Column(
      children: <Widget>[
        ListenableBuilder(
          listenable: appUpdater,
          builder: (context, _) => switch (appUpdater.update) {
            final update? => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: CustomBar(
                context.l10n!.updateReady(update.version),
                FluentIcons.sparkle_24_filled,
                description: context.l10n!.updateSeeWhatsNew,
                borderRadius: commonCustomBarRadius,
                onTap: () => showUpdateSheet(context),
              ),
            ),
            null => const SizedBox.shrink(),
          },
        ),
        _buildPreferencesSection(
          context,
          primaryColor,
          activatedColor,
          inactivatedColor,
        ),
        if (!offlineMode.value) _buildOnlineFeaturesSection(context),
        if (!isWeb) const LocalSyncSettingsSection(),
        const SizedBox(height: 16),
        // The GPL asks for a visible licence notice in apps that are shared.
        const _UsageCountSwitch(),
        if (isAndroidPlatform)
          CustomBar(
            context.l10n!.updateCheck,
            FluentIcons.arrow_sync_24_regular,
            description: context.l10n!.updateYouHave(dayanVersion),
            onTap: () => unawaited(_checkForUpdate(context)),
          ),
        CustomBar(
          context.l10n!.aboutAndLicence,
          FluentIcons.info_24_regular,
          borderRadius: commonCustomBarRadiusLast,
          onTap: () => context.push('/settings/about'),
        ),
        const SizedBox(height: 20),
        const MiniPlayerBottomSpace(),
      ],
    );

    return Scaffold(
      appBar: AppBar(title: Text(context.l10n!.settings)),
      body: SingleChildScrollView(
        padding: commonSingleChildScrollViewPadding,
        child: isDesktopPlatform
            ? Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 880),
                  child: content,
                ),
              )
            : content,
      ),
    );
  }

  Widget _buildPreferencesSection(
    BuildContext context,
    Color primaryColor,
    Color activatedColor,
    Color inactivatedColor,
  ) {
    final isOffline = offlineMode.value;

    return Column(
      children: [
        SectionHeader(
          title: context.l10n!.preferences,
          icon: FluentIcons.options_24_filled,
        ),
        CustomBar(
          context.l10n!.yourProfile,
          FluentIcons.person_24_regular,
          description: context.l10n!.yourProfileDescription,
          borderRadius: commonCustomBarRadiusFirst,
          onTap: () => openProfile(context),
        ),
        if (!isTv && !isOffline)
          CustomBar(
            context.l10n!.tourAgain,
            FluentIcons.compass_northwest_24_regular,
            description: context.l10n!.tourAgainDescription,
            onTap: () => _showTour(context),
          ),
        ValueListenableBuilder<bool>(
          valueListenable: hideExplicit,
          builder: (context, isHidden, _) => CustomBar(
            context.l10n!.hideExplicit,
            FluentIcons.shield_checkmark_24_regular,
            description: context.l10n!.hideExplicitDescription,
            trailing: Switch(
              value: isHidden,
              onChanged: (value) => setHideExplicit(isHidden: value),
            ),
          ),
        ),
        CustomBar(
          context.l10n!.appearance,
          FluentIcons.color_24_regular,
          description: context.l10n!.appearanceDescription,
          onTap: () => context.push('/settings/appearance'),
        ),
        CustomBar(
          context.l10n!.language,
          FluentIcons.translate_24_regular,
          onTap: () => _showLanguagePicker(context),
        ),
        if (!isWeb)
          CustomBar(
            context.l10n!.audioQuality,
            FluentIcons.music_note_1_24_regular,
            onTap: () => _showAudioQualityPicker(context),
          ),
        CustomBar(
          context.l10n!.playbackSpeed,
          FluentIcons.top_speed_24_regular,
          onTap: () => showPlaybackSpeed(context),
        ),
        if (isAndroidPlatform)
          CustomBar(
            context.l10n!.equalizer,
            FluentIcons.data_histogram_24_regular,
            onTap: () => context.push('/settings/equalizer'),
          ),
        if (isAndroidPlatform) ...[
          _buildSwitch(
            setting: skipSilence,
            storageKey: 'skipSilence',
            title: context.l10n!.skipSilence,
            description: context.l10n!.skipSilenceDescription,
            icon: FluentIcons.cut_24_regular,
            onChanged: (_) => audioHandler.applyAudioOptions(),
          ),
          _buildSwitch(
            setting: volumeLevelling,
            storageKey: 'volumeLevelling',
            title: context.l10n!.volumeLevelling,
            description: context.l10n!.volumeLevellingDescription,
            icon: FluentIcons.speaker_2_24_regular,
            onChanged: (_) => audioHandler.applyAudioOptions(),
          ),
        ],
        if (!isWeb)
          _buildSwitch(
            setting: smoothFade,
            storageKey: 'smoothFade',
            title: context.l10n!.smoothFade,
            description: context.l10n!.smoothFadeDescription,
            icon: FluentIcons.data_trending_24_regular,
            onChanged: (_) => audioHandler.applyAudioOptions(),
          ),
        if (isMobilePlatform || isWeb) ...[
          if (!isWeb)
            _buildSwitch(
              setting: autoDownloadLiked,
              storageKey: 'autoDownloadLiked',
              title: context.l10n!.autoDownloadLiked,
              description: context.l10n!.autoDownloadLikedDescription,
              icon: FluentIcons.cloud_arrow_down_24_regular,
            ),
          ValueListenableBuilder<SpokenAnnouncements>(
            valueListenable: spokenAnnouncements,
            builder: (context, value, _) => CustomBar(
              context.l10n!.spokenAnnouncements,
              FluentIcons.person_voice_24_regular,
              description: _announcementLabel(context, value),
              onTap: () => _showAnnouncementPicker(context),
            ),
          ),
        ],
        if (!isWeb)
          ValueListenableBuilder<bool>(
            valueListenable: showAudioQualityBadge,
            builder: (_, value, __) {
              return CustomBar(
                context.l10n!.audioQualityBadge,
                FluentIcons.badge_24_regular,
                description: context.l10n!.audioQualityBadgeDescription,
                trailing: Switch(
                  value: value,
                  onChanged: (value) =>
                      _toggleAudioQualityBadge(context, value),
                ),
              );
            },
          ),
        ValueListenableBuilder<bool>(
          valueListenable: syncedLyricsEnabled,
          builder: (_, value, __) {
            return CustomBar(
              context.l10n!.syncedLyrics,
              FluentIcons.text_quote_24_regular,
              description: context.l10n!.syncedLyricsDescription,
              trailing: Switch(
                value: value,
                onChanged: (value) => _toggleSyncedLyrics(context, value),
              ),
            );
          },
        ),
        if (!isWeb)
          ValueListenableBuilder<bool>(
            valueListenable: useProxy,
            builder: (_, value, __) {
              return CustomBar(
                context.l10n!.useProxy,
                FluentIcons.shield_24_regular,
                description: context.l10n!.useProxyDescription,
                trailing: Switch(
                  value: value,
                  onChanged: (value) {
                    useProxy.value = value;
                    addOrUpdateData<bool>('settings', 'useProxy', value);
                    showToast(context, context.l10n!.settingChangedMsg);
                  },
                ),
              );
            },
          ),
        ValueListenableBuilder<bool>(
          valueListenable: wrappedEnabled,
          builder: (_, value, __) {
            return CustomBar(
              context.l10n!.listeningStats,
              FluentIcons.clock_24_regular,
              description: context.l10n!.listeningStatsDescription,
              trailing: Switch(
                value: value,
                onChanged: (value) => _toggleWrapped(context, value),
              ),
            );
          },
        ),
        if (!isWeb)
          ValueListenableBuilder<bool>(
            valueListenable: offlineMode,
            builder: (_, value, __) {
              return CustomBar(
                context.l10n!.offlineMode,
                FluentIcons.cloud_off_24_regular,
                description: context.l10n!.offlineModeDescription,
                borderRadius:
                    isOffline && (isFdroidBuild || !hasOwnUpdateServer)
                    ? commonCustomBarRadiusLast
                    : BorderRadius.zero,
                trailing: Switch(
                  value: value,
                  onChanged: (value) => _toggleOfflineMode(context, value),
                ),
              );
            },
          ),
        if (!isFdroidBuild && isMobilePlatform && hasOwnUpdateServer)
          ValueListenableBuilder<bool?>(
            valueListenable: shouldWeCheckUpdates,
            builder: (_, value, __) {
              return CustomBar(
                context.l10n!.automaticUpdateChecks,
                FluentIcons.arrow_sync_24_regular,
                description: context.l10n!.automaticUpdateChecksDescription,
                borderRadius: offlineMode.value
                    ? commonCustomBarRadiusLast
                    : BorderRadius.zero,
                trailing: Switch(
                  value: value ?? false,
                  onChanged: (value) =>
                      _toggleAutomaticUpdateChecks(context, value),
                ),
              );
            },
          ),
      ],
    );
  }

  Future<void> _showTour(BuildContext context) async {
    final navigator = Navigator.of(context, rootNavigator: true);
    context.go('/home');
    await Future<void>.delayed(const Duration(milliseconds: 350));
    if (navigator.mounted) await showTour(navigator.context);
  }

  Widget _buildSwitch({
    required ValueNotifier<bool> setting,
    required String storageKey,
    required String title,
    required String description,
    required IconData icon,
    ValueChanged<bool>? onChanged,
  }) {
    return ValueListenableBuilder<bool>(
      valueListenable: setting,
      builder: (_, value, _) => CustomBar(
        title,
        icon,
        description: description,
        trailing: Switch(
          value: value,
          onChanged: (value) {
            setting.value = value;
            addOrUpdateData<bool>('settings', storageKey, value);
            onChanged?.call(value);
          },
        ),
      ),
    );
  }

  String _announcementLabel(BuildContext context, SpokenAnnouncements value) =>
      switch (value) {
        SpokenAnnouncements.off => context.l10n!.announceOff,
        SpokenAnnouncements.requests => context.l10n!.announceRequests,
        SpokenAnnouncements.everySong => context.l10n!.announceEverySong,
        SpokenAnnouncements.dj => context.l10n!.announceDj,
      };

  void _showAnnouncementPicker(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final value in SpokenAnnouncements.values)
              ListTile(
                title: Text(_announcementLabel(context, value)),
                trailing: value == spokenAnnouncements.value
                    ? const Icon(FluentIcons.checkmark_24_filled)
                    : null,
                onTap: () {
                  spokenAnnouncements.value = value;
                  addOrUpdateData<String>(
                    'settings',
                    'spokenAnnouncements',
                    value.name,
                  );
                  Navigator.pop(sheetContext);
                },
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
              child: Text(
                context.l10n!.voiceHint,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildOnlineFeaturesSection(BuildContext context) {
    return Column(
      children: [
        if (!isWeb)
          ValueListenableBuilder<bool>(
            valueListenable: sponsorBlockSupport,
            builder: (_, value, __) {
              return CustomBar(
                'SponsorBlock',
                FluentIcons.cut_24_regular,
                description: context.l10n!.sponsorBlockDescription,
                trailing: Switch(
                  value: value,
                  onChanged: (value) => _toggleSponsorBlock(context, value),
                ),
              );
            },
          ),
        ValueListenableBuilder<bool>(
          valueListenable: playNextSongAutomatically,
          builder: (_, value, __) {
            return CustomBar(
              context.l10n!.automaticSongPicker,
              FluentIcons.music_note_2_play_20_regular,
              description: context.l10n!.automaticSongPickerDescription,
              trailing: Switch(
                value: value,
                onChanged: (value) {
                  _toggleAutoPlayNext(context, value);
                  showToast(context, context.l10n!.settingChangedMsg);
                },
              ),
            );
          },
        ),
        ValueListenableBuilder<bool>(
          valueListenable: externalRecommendations,
          builder: (_, value, __) {
            return CustomBar(
              context.l10n!.externalRecommendations,
              FluentIcons.channel_share_24_regular,
              description: context.l10n!.externalRecommendationsDescription,
              borderRadius: commonCustomBarRadiusLast,
              trailing: Switch(
                value: value,
                onChanged: (value) =>
                    _toggleExternalRecommendations(context, value),
              ),
            );
          },
        ),

        _buildToolsSection(context),
      ],
    );
  }

  Widget _buildToolsSection(BuildContext context) {
    return Column(
      children: [
        SectionHeader(
          title: context.l10n!.tools,
          icon: FluentIcons.toolbox_24_filled,
        ),
        if (hasAlarm)
          CustomBar(
            context.l10n!.alarm,
            FluentIcons.clock_alarm_24_regular,
            description: context.l10n!.alarmSettings,
            borderRadius: commonCustomBarRadiusFirst,
            onTap: () => context.push('/settings/alarm'),
          ),
        CustomBar(
          context.l10n!.clearCache,
          FluentIcons.broom_24_regular,
          borderRadius: hasAlarm
              ? BorderRadius.zero
              : commonCustomBarRadiusFirst,
          onTap: () async {
            final cleared = await clearCache();
            showToast(
              context,
              cleared ? '${context.l10n!.cacheMsg}!' : context.l10n!.error,
            );
          },
        ),
        CustomBar(
          context.l10n!.clearSearchHistory,
          FluentIcons.history_24_regular,
          onTap: () => _showConfirmationDialog(
            context: context,
            confirmationMessage: context.l10n!.clearSearchHistoryQuestion,
            onSubmit: () {
              searchHistoryNotifier.value = [];
              clearRecentSearchSongs();
              addOrUpdateData('user', 'searchHistory', <dynamic>[]);
              showToast(context, '${context.l10n!.searchHistoryMsg}!');
            },
          ),
        ),
        CustomBar(
          context.l10n!.clearRecentlyPlayed,
          FluentIcons.receipt_play_24_regular,
          onTap: () => _showConfirmationDialog(
            context: context,
            confirmationMessage: context.l10n!.clearRecentlyPlayedQuestion,
            onSubmit: () {
              userRecentlyPlayed.value = [];
              addOrUpdateData('user', 'recentlyPlayedSongs', <dynamic>[]);
              showToast(context, '${context.l10n!.recentlyPlayedMsg}!');
            },
          ),
        ),
        CustomBar(
          context.l10n!.clearListeningStats,
          FluentIcons.clock_24_regular,
          onTap: () => _showConfirmationDialog(
            context: context,
            confirmationMessage: context.l10n!.clearListeningStatsQuestion,
            submitMessage: context.l10n!.delete,
            isDangerous: true,
            onSubmit: () async {
              audioHandler.resetListeningStatsSession(flushStats: false);
              await listeningStatsService.clearStats();
              audioHandler.startListeningStatsSessionIfNeeded();
              if (context.mounted) {
                showToast(context, '${context.l10n!.listeningStatsCleared}!');
              }
            },
          ),
        ),
        if (!isWeb)
          CustomBar(
            context.l10n!.deleteDownloads,
            FluentIcons.delete_24_regular,
            onTap: () => _showConfirmationDialog(
              context: context,
              confirmationMessage: context.l10n!.deleteDownloadsQuestion,
              submitMessage: context.l10n!.delete,
              isDangerous: true,
              onSubmit: () async {
                try {
                  await offlinePlaylistService.deleteAllDownloads();
                  if (context.mounted) {
                    showToast(context, context.l10n!.downloadsDeleted);
                  }
                } catch (e) {
                  if (context.mounted) {
                    showToast(context, context.l10n!.error);
                  }
                }
              },
            ),
          ),
        CustomBar(
          context.l10n!.importSpotifyPlaylist,
          FluentIcons.arrow_upload_24_regular,
          onTap: () => context.push('/settings/import-spotify-playlist'),
        ),
        CustomBar(
          context.l10n!.backupUserData,
          FluentIcons.cloud_sync_24_regular,
          onTap: () => _backupUserData(context),
        ),
        CustomBar(
          context.l10n!.restoreUserData,
          FluentIcons.cloud_add_24_regular,
          borderRadius: isFdroidBuild || !isMobilePlatform
              ? commonCustomBarRadiusLast
              : BorderRadius.zero,
          onTap: () async {
            var storageChanged = false;
            try {
              if (!isWeb) {
                await LocalSyncService.instance.pauseForStorageRestore();
              }
              if (!context.mounted) return;
              final result = await restoreData(
                context,
                onStorageChanged: (changed) => storageChanged = changed,
              );
              if (result.success) {
                reloadSettingsFromStorage();
                reloadSongLibraryStateFromStorage();
                reloadPlaylistLibraryStateFromStorage();
                reloadSearchHistoryFromStorage();
                listeningStatsService.reload();
                await audioHandler.setShuffleMode(
                  shuffleNotifier.value
                      ? AudioServiceShuffleMode.all
                      : AudioServiceShuffleMode.none,
                );
                await audioHandler.setRepeatMode(repeatNotifier.value);
                reloadAppearanceFromStorage();
                reloadProfile();
                await audioHandler.applyAudioOptions();
                if (context.mounted) {
                  await Musify.updateAppState(
                    context,
                    newLocale: languageSetting,
                  );
                  NavigationManager.refreshRouter();
                }
              }
              if (context.mounted) {
                showToast(
                  context,
                  result.message,
                  icon: result.success
                      ? null
                      : FluentIcons.error_circle_24_regular,
                );
              }
            } catch (e, str) {
              logger.log('Error restoring data', error: e, stackTrace: str);
              if (context.mounted) {
                showToast(
                  context,
                  context.l10n!.error,
                  icon: FluentIcons.error_circle_24_regular,
                );
              }
            } finally {
              if (!isWeb) {
                await LocalSyncService.instance.resumeAfterStorageRestore(
                  storageChanged: storageChanged,
                );
              }
            }
          },
        ),
        if (!isFdroidBuild && isMobilePlatform)
          CustomBar(
            context.l10n!.downloadAppUpdate,
            FluentIcons.arrow_download_24_regular,
            borderRadius: commonCustomBarRadiusLast,
            onTap: checkAppUpdates,
          ),
      ],
    );
  }

  // Persistent bottom sheets are not routes, so close them by controller.
  void _closePicker(BuildContext context) {
    if (isDesktopPlatform) {
      Navigator.of(context, rootNavigator: true).pop();
    } else {
      closeCurrentBottomSheet();
    }
  }

  void _showLanguagePicker(BuildContext context) {
    final availableLanguages = appLanguages.toList();
    final activeLanguageCode = Localizations.localeOf(context).languageCode;
    final activeScriptCode = Localizations.localeOf(context).scriptCode;
    final activeLanguageFullCode = activeScriptCode != null
        ? '$activeLanguageCode-$activeScriptCode'
        : activeLanguageCode;

    Widget buildLanguageBar(int index) {
      final language = availableLanguages[index];
      final newLocale = getLocaleFromLanguageCode(language);
      final newLocaleFullCode = newLocale.scriptCode != null
          ? '${newLocale.languageCode}-${newLocale.scriptCode}'
          : newLocale.languageCode;

      return BottomSheetBar(getLanguageDisplayName(context, language), () {
        addOrUpdateData<String>('settings', 'languageCode', newLocaleFullCode);
        Musify.updateAppState(context, newLocale: newLocale);
        showToast(context, context.l10n!.languageMsg);
        _closePicker(context);
      }, activeLanguageFullCode == newLocaleFullCode);
    }

    if (isDesktopPlatform) {
      _showPickerDialog(
        context,
        title: context.l10n!.language,
        height: 460,
        content: ListView.builder(
          padding: commonListViewBottomPadding,
          itemCount: availableLanguages.length,
          itemBuilder: (context, index) => buildLanguageBar(index),
        ),
      );
      return;
    }

    showCustomBottomSheet(
      context,
      ListView.builder(
        shrinkWrap: true,
        physics: const BouncingScrollPhysics(),
        padding: commonListViewBottomPadding,
        itemCount: availableLanguages.length,
        itemBuilder: (context, index) => buildLanguageBar(index),
      ),
    );
  }

  void _showAudioQualityPicker(BuildContext context) {
    final availableQualities = ['auto', 'low', 'medium', 'high'];
    final qualityNames = [
      context.l10n!.audioQualityAuto,
      context.l10n!.audioQualityLow,
      context.l10n!.audioQualityMedium,
      context.l10n!.audioQualityHigh,
    ];
    const qualityIcons = [
      FluentIcons.flash_24_regular,
      FluentIcons.speaker_1_24_regular,
      FluentIcons.speaker_2_24_regular,
      FluentIcons.speaker_2_24_filled,
    ];

    Widget buildQualityBar(int index) {
      final quality = availableQualities[index];

      return BottomSheetBar(
        qualityNames[index],
        () {
          addOrUpdateData<String>('settings', 'audioQuality', quality);
          audioQualitySetting.value = quality;
          showToast(context, context.l10n!.audioQualityMsg);
          _closePicker(context);
        },
        audioQualitySetting.value == quality,
        icon: qualityIcons[index],
      );
    }

    if (isDesktopPlatform) {
      _showPickerDialog(
        context,
        title: context.l10n!.audioQuality,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var index = 0; index < availableQualities.length; index++)
              buildQualityBar(index),
          ],
        ),
      );
      return;
    }

    showCustomBottomSheet(
      context,
      ListView.builder(
        shrinkWrap: true,
        physics: const BouncingScrollPhysics(),
        padding: commonListViewBottomPadding,
        itemCount: availableQualities.length,
        itemBuilder: (context, index) => buildQualityBar(index),
      ),
    );
  }

  void _showPickerDialog(
    BuildContext context, {
    required String title,
    required Widget content,
    double? height,
  }) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(title),
          contentPadding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          content: SizedBox(width: 420, height: height, child: content),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text(
                MaterialLocalizations.of(dialogContext).cancelButtonLabel,
              ),
            ),
          ],
        );
      },
    );
  }

  void _toggleAudioQualityBadge(BuildContext context, bool value) {
    addOrUpdateData<bool>('settings', 'showAudioQualityBadge', value);
    showAudioQualityBadge.value = value;
    showToast(context, context.l10n!.settingChangedMsg);
  }

  void _toggleSyncedLyrics(BuildContext context, bool value) {
    addOrUpdateData<bool>('settings', 'syncedLyricsEnabled', value);
    syncedLyricsEnabled.value = value;
    showToast(context, context.l10n!.settingChangedMsg);
  }

  Future<void> _toggleWrapped(BuildContext context, bool value) async {
    if (!value) {
      audioHandler.resetListeningStatsSession(
        countCurrentTick: true,
        flushStats: false,
      );
      await listeningStatsService.flush();
    }

    await addOrUpdateData<bool>('settings', 'wrappedEnabled', value);
    wrappedEnabled.value = value;
    listeningStatsService.reload();
    if (value) {
      audioHandler.startListeningStatsSessionIfNeeded();
    }
    if (context.mounted) {
      showToast(context, context.l10n!.settingChangedMsg);
    }
  }

  void _toggleOfflineMode(BuildContext context, bool value) {
    addOrUpdateData<bool>('settings', 'offlineMode', value);
    offlineMode.value = value;

    // Trigger router refresh and notify about the change
    NavigationManager.refreshRouter();

    showToast(context, context.l10n!.settingChangedMsg);
  }

  void _toggleSponsorBlock(BuildContext context, bool value) {
    addOrUpdateData<bool>('settings', 'sponsorBlockSupport', value);
    sponsorBlockSupport.value = value;
    showToast(context, context.l10n!.settingChangedMsg);
  }

  void _toggleAutoPlayNext(BuildContext context, bool value) {
    addOrUpdateData<bool>('settings', 'playNextSongAutomatically', value);
    playNextSongAutomatically.value = value;
    showToast(context, context.l10n!.settingChangedMsg);
  }

  void _toggleAutomaticUpdateChecks(BuildContext context, bool value) {
    addOrUpdateData<bool>('settings', 'shouldWeCheckUpdates', value);
    shouldWeCheckUpdates.value = value;
    showToast(context, context.l10n!.settingChangedMsg);
  }

  void _toggleExternalRecommendations(BuildContext context, bool value) {
    addOrUpdateData<bool>('settings', 'externalRecommendations', value);
    externalRecommendations.value = value;
    showToast(context, context.l10n!.settingChangedMsg);
  }

  void _showConfirmationDialog({
    required BuildContext context,
    required String confirmationMessage,
    required VoidCallback onSubmit,
    String? submitMessage,
    bool isDangerous = false,
  }) {
    showDialog(
      context: context,
      builder: (BuildContext context) {
        return ConfirmationDialog(
          submitMessage: submitMessage ?? context.l10n!.clear,
          confirmationMessage: confirmationMessage,
          isDangerous: isDangerous,
          onCancel: () => Navigator.of(context).pop(),
          onSubmit: () {
            Navigator.of(context).pop();
            onSubmit();
          },
        );
      },
    );
  }

  Future<void> _backupUserData(BuildContext context) async {
    try {
      final result = await backupData(context);
      if (context.mounted) {
        showToast(
          context,
          result.message,
          icon: result.success ? null : FluentIcons.error_circle_24_regular,
        );
      }
    } catch (e, stackTrace) {
      logger.log('Error backing up data', error: e, stackTrace: stackTrace);
      if (context.mounted) {
        showToast(
          context,
          context.l10n!.error,
          icon: FluentIcons.error_circle_24_regular,
        );
      }
    }
  }
}

class _UsageCountSwitch extends StatefulWidget {
  const _UsageCountSwitch();

  @override
  State<_UsageCountSwitch> createState() => _UsageCountSwitchState();
}

class _UsageCountSwitchState extends State<_UsageCountSwitch> {
  @override
  Widget build(BuildContext context) => CustomBar(
    context.l10n!.usageCount,
    FluentIcons.people_community_24_regular,
    description: context.l10n!.usageCountDescription,
    borderRadius: commonCustomBarRadiusFirst,
    trailing: Switch(
      value: usageCounter.isOn,
      onChanged: (value) async {
        await usageCounter.setOn(isOn: value);
        if (mounted) setState(() {});
      },
    ),
  );
}

Future<void> _checkForUpdate(BuildContext context) async {
  final l10n = context.l10n!;
  final isAnswered = !offlineMode.value && await appUpdater.check(asked: true);
  if (!context.mounted) return;
  if (!isAnswered) {
    showToast(context, l10n.updateCheckFailed);
  } else if (appUpdater.update != null) {
    await showUpdateSheet(context);
  } else {
    showToast(context, l10n.updateNewest);
  }
}
