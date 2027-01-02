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

import 'package:app_links/app_links.dart';
import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:just_audio_media_kit/just_audio_media_kit.dart';
import 'package:just_audio_platform_interface/just_audio_platform_interface.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/localization/app_localizations.dart';
import 'package:musify/screens/local_sync_page.dart';
import 'package:musify/services/app_update.dart';
import 'package:musify/services/appearance_service.dart';
import 'package:musify/services/audio_service.dart';
import 'package:musify/services/auto_download_service.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/services/data_manager.dart';
import 'package:musify/services/desktop_media_artwork.dart';
import 'package:musify/services/friends/friend_crypto.dart';
import 'package:musify/services/friends/friends_app.dart';
import 'package:musify/services/friends/invite_links.dart';
import 'package:musify/services/friends/web_friend_files.dart';
import 'package:musify/services/home_widget_service.dart';
import 'package:musify/services/io_service.dart';
import 'package:musify/services/linux_media_controls.dart';
import 'package:musify/services/listening_stats_service.dart';
import 'package:musify/services/local_sync_service.dart';
import 'package:musify/services/logger_service.dart';
import 'package:musify/services/playlist_sharing.dart';
import 'package:musify/services/playlists_manager.dart';
import 'package:musify/services/router_service.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/services/speech_service.dart';
import 'package:musify/services/stored_paths.dart';
import 'package:musify/services/update_manager.dart';
import 'package:musify/services/web/web_bridge.dart';
import 'package:musify/services/web/web_music.dart';
import 'package:musify/services/web/web_player.dart';
import 'package:musify/services/windows_media_controls.dart';
import 'package:musify/services/youtube/engine_repair.dart';
import 'package:musify/services/youtube/fresh_client.dart';
import 'package:musify/services/youtube/song_engine.dart';
import 'package:musify/theme/app_themes.dart';
import 'package:musify/utilities/flutter_toast.dart';
import 'package:musify/utilities/language_utils.dart';
import 'package:musify/utilities/platform_utils.dart';
import 'package:musify/utilities/playlist_utils.dart';
import 'package:musify/utilities/sharing_intent.dart';
import 'package:musify/utilities/tv.dart';
import 'package:musify/widgets/startup_animation.dart';
import 'package:musify/widgets/tv/remote_control.dart';
import 'package:musify/widgets/web/video_slot.dart';
import 'package:path_provider/path_provider.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';

late MusifyAudioHandler audioHandler;
LinuxMediaControls? linuxMediaControls;
WindowsMediaControls? windowsMediaControls;
StreamSubscription<String?>? sharingIntentSubscription;
StreamSubscription<Uri?>? appLinksSubscription;

final logger = Logger();
final appLinks = AppLinks();

/// Marks builds that must not use the GitHub self-updater. Always true here:
/// upstream updates would not contain this fork's features.
bool isFdroidBuild = true;
bool isUpdateChecked = false;

class Musify extends StatefulWidget {
  const Musify({super.key});

  static Future<void> updateAppState(
    BuildContext context, {
    Locale? newLocale,
  }) async {
    context.findAncestorStateOfType<_MusifyState>()!.changeSettings(
      newLocale: newLocale,
    );
  }

  @override
  _MusifyState createState() => _MusifyState();
}

class _MusifyState extends State<Musify> with WidgetsBindingObserver {
  void changeSettings({Locale? newLocale}) {
    setState(() {
      if (newLocale != null) languageSetting = newLocale;
    });
  }

  void _onAppearanceChanged() => setState(() {});

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addObserver(this);

    if (isMobilePlatform) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }

    appSkin.addListener(_onAppearanceChanged);
    activePalette.addListener(_onAppearanceChanged);
    startAlbumColors();
    if (isWeb) startWebPlayer();
    if (isAndroidPlatform) startHomeWidgetUpdates();
    startAutoDownloads();
    // Later than what the user came for.
    Timer(const Duration(seconds: 12), checkForUpdate);
    startSongAnnouncements();
    startFriends();
    if (isWeb) {
      // Loads while the first page is shown.
      unawaited(
        webCatalog.then((catalog) => catalog.warmUp()).catchError((Object e) {
          logger.log('Songs not loaded', error: e);
        }),
      );
      WidgetsBinding.instance.addPostFrameCallback((_) => hideLoadingScreen());
    } else
      unawaited(
        engineRepair.start().then((_) {
          if (offlineMode.value) return;
          unawaited(songEngine.warmUp());
          unawaited(engineRepair.checkRegularly());
        }),
      );
    audioHandler.loadProblems.listen((title) {
      final context = NavigationManager().context;
      showToast(
        context,
        lastStreamRefused
            ? context.l10n!.songRefused(title)
            : context.l10n!.slowConnection(title),
      );
    });

    offlineMode.addListener(_onOfflineModeChanged);
    LocalSyncService.instance.incomingPairingRequest.addListener(
      showIncomingPairingDialog,
    );

    if (isAndroidPlatform) {
      sharingIntentSubscription = ReceiveSharingIntent.getTextStream().listen(
        _playSharedLink,
        onError: (err) {
          logger.log('getTextStream error:', error: err);
        },
      );
      // A link that was shared while the app was closed.
      unawaited(
        ReceiveSharingIntent.getInitialText().then(_playSharedLink).catchError((
          Object error,
        ) {
          logger.log('getInitialText error:', error: error);
        }),
      );
    }

    try {
      LicenseRegistry.addLicense(() async* {
        final license = await rootBundle.loadString(
          'assets/licenses/outfit.txt',
        );
        yield LicenseEntryWithLineBreaks(['Outfit'], license);
      });
    } catch (e, stackTrace) {
      logger.log(
        'License Registration Error',
        error: e,
        stackTrace: stackTrace,
      );
    }

    if (!isFdroidBuild && hasOwnUpdateServer) {
      if (shouldWeCheckUpdates.value == true) {
        if (!isUpdateChecked && kReleaseMode) {
          SchedulerBinding.instance.addPostFrameCallback((_) {
            if (!offlineMode.value) {
              checkAppUpdates();
            }
            isUpdateChecked = true;
          });
        }
      } else {
        if (shouldWeCheckUpdates.value == null) {
          // show dialog that asks user if they want to enable update checks
          SchedulerBinding.instance.addPostFrameCallback((_) {
            showUpdateCheckDialog(NavigationManager().context);
          });
        } else {
          SchedulerBinding.instance.addPostFrameCallback((_) async {
            if (!offlineMode.value) {
              await fetchAnnouncementOnly();
            }
          });
        }
      }
    }
  }

  Future<void> _playSharedLink(String? value) => consumeYoutubeSharedTextIntent(
    value,
    audioHandler: audioHandler,
    onError: (error, stackTrace) {
      logger.log(
        'Error while playing shared song:',
        error: error,
        stackTrace: stackTrace,
      );
    },
  );

  DateTime? _leftAt;

  /// While the app was away the phone may have slept or changed networks,
  /// which leaves dead connections behind.
  void _connectAgain() {
    final leftAt = _leftAt;
    if (leftAt == null || offlineMode.value) return;
    final idle = DateTime.now().difference(leftAt);
    if (idle < const Duration(seconds: 30)) return;
    searchConnection.startFresh();
    if (idle >= const Duration(minutes: 15)) {
      songEngine.clearSession();
    } else {
      songEngine.startFresh();
    }
    unawaited(songEngine.warmUp());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (!isWeb) {
        _connectAgain();
        unawaited(engineRepair.checkRegularly());
        unawaited(checkForUpdate());
        unawaited(LocalSyncService.instance.syncOnResume());
      }
      onFriendsVisibilityChange(isVisible: true);
    } else if (state == AppLifecycleState.paused) {
      _leftAt = DateTime.now();
      onFriendsVisibilityChange(isVisible: false);
    }
    super.didChangeAppLifecycleState(state);
    // Persist listening stats when the app leaves the foreground. This is the
    // reliable moment to snapshot and flush: unlike widget dispose, these
    // callbacks are delivered before the OS suspends or terminates the process.
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      listeningStatsService.recordListeningSessionProgress(
        wasPlaying: audioHandler.audioPlayer.playing,
      );
      unawaited(listeningStatsService.flush());
      audioHandler.rememberSession();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    offlineMode.removeListener(_onOfflineModeChanged);
    appSkin.removeListener(_onAppearanceChanged);
    activePalette.removeListener(_onAppearanceChanged);

    LocalSyncService.instance.incomingPairingRequest.removeListener(
      showIncomingPairingDialog,
    );
    unawaited(LocalSyncService.instance.dispose());
    unawaited(linuxMediaControls?.dispose());
    unawaited(windowsMediaControls?.dispose());
    Hive.close();
    unawaited(sharingIntentSubscription?.cancel());
    unawaited(appLinksSubscription?.cancel());
    super.dispose();
  }

  void _onOfflineModeChanged() {
    // Force rebuild when offline mode changes
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    const iconBrightness = Brightness.light;
    final theme = getAppTheme(
      activePalette.value.toColorScheme(),
      appSkin.value,
    );

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarContrastEnforced: true,
        statusBarBrightness: Brightness.dark,
        statusBarIconBrightness: iconBrightness,
        systemNavigationBarIconBrightness: iconBrightness,
      ),
      child: MaterialApp.router(
        themeMode: ThemeMode.dark,
        darkTheme: theme,
        theme: theme,
        themeAnimationDuration: const Duration(milliseconds: 450),
        localizationsDelegates: [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: appSupportedLocales,
        locale: languageSetting,
        routerConfig: NavigationManager.router,
        builder: (context, child) => isTv
            ? RemoteControl(
                child: StartupAnimation(
                  child: child ?? const SizedBox.shrink(),
                ),
              )
            : isWeb
            ? StartupAnimation(
                child: VideoRoom(child: child ?? const SizedBox.shrink()),
              )
            : StartupAnimation(child: child ?? const SizedBox.shrink()),
      ),
    );
  }
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await detectTv();
  await initialisation();

  runApp(const Musify());
}

Future<void> initialisation() async {
  try {
    if (isWeb) {
      applicationDirPath = '';
      final player = createWebAudio();
      if (player != null) JustAudioPlatform.instance = player;
    } else {
      applicationDirPath =
          '${(await getApplicationDocumentsDirectory()).path}/Musify';
      await FilePaths.ensureDirectoriesExist();

      Hive.init(applicationDirPath);
    }

    await Future.wait([
      Hive.openBox('settings'),
      Hive.openBox('user'),
      Hive.openBox('userNoBackup'),
      Hive.openBox('cache'),
    ]);
    if (isWeb) {
      await WebFriendFiles.open();
      _readWebInvite();
    } else {
      await moveStoredPaths();
    }

    // Nothing else removes cache entries nobody asks for again.
    unawaited(cleanupOldCacheEntries());

    if (!isWeb)
      unawaited(() async {
        try {
          await LocalSyncService.instance.initialise();
        } catch (e, stackTrace) {
          logger.log(
            'Local sync could not start',
            error: e,
            stackTrace: stackTrace,
          );
        }
      }());

    if (isMobilePlatform || isWeb) {
      audioHandler = await AudioService.init(
        builder: MusifyAudioHandler.new,
        config: const AudioServiceConfig(
          androidNotificationChannelId: 'app.lehar.music',
          androidNotificationChannelName: 'Dayan',
          androidNotificationIcon: 'drawable/ic_launcher_foreground',
          androidShowNotificationBadge: true,
          androidStopForegroundOnPause: false,
          // Handed to Android Auto on the browsable root. Without the search
          // flag the car never offers a search box, and without the content
          // style keys it falls back to an undifferentiated list of everything.
          androidBrowsableRootExtras: {
            AndroidContentStyle.supportedKey: true,
            AndroidContentStyle.browsableHintKey:
                AndroidContentStyle.gridItemHintValue,
            AndroidContentStyle.playableHintKey:
                AndroidContentStyle.listItemHintValue,
            'android.media.browse.SEARCH_SUPPORTED': true,
          },
        ),
      );
    } else {
      // Use the desktop audio backend without mobile service plugins.
      JustAudioMediaKit.title = 'Musify';
      JustAudioMediaKit.ensureInitialized();
      audioHandler = MusifyAudioHandler();
    }

    audioHandler.restoreSession();

    if (!isWeb) {
      unawaited(initializeWindowsMediaControls());
      unawaited(initializeLinuxMediaControls());
    }

    // Init router
    NavigationManager.instance;
    if (isWeb) return;

    try {
      // Listen to incoming links while app is running
      appLinksSubscription = appLinks.uriLinkStream.listen(
        handleIncomingLink,
        onError: (err) {
          logger.log('URI link error:', error: err);
        },
      );
    } on PlatformException {
      logger.log('Failed to get initial uri');
    }
  } catch (e, stackTrace) {
    logger.log('Initialization Error', error: e, stackTrace: stackTrace);
  }
}

/// An invitation in the address the app was opened with. The icon on the Home
/// Screen keeps that address, so each code is only used once.
void _readWebInvite() {
  final code = readInviteCode(webStartHash);
  final settings = Hive.box('settings');
  if (code == null || settings.get('usedInvite') == code) return;
  unawaited(settings.put('usedInvite', code));
  pendingInvite.value = code;
}

Future<void> initializeWindowsMediaControls() async {
  if (defaultTargetPlatform != TargetPlatform.windows) return;
  final artwork = DesktopMediaArtwork();
  final controls = WindowsMediaControls(
    canGoNext: () => audioHandler.canSkipToNext,
    canGoPrevious: () => audioHandler.hasPrevious,
    navigationChanges: Listenable.merge([
      repeatNotifier,
      playNextSongAutomatically,
      offlineMode,
    ]),
    resolveArtwork: artwork.resolve,
    onError: (error, stackTrace) => logger.log(
      'Windows media controls error',
      error: error,
      stackTrace: stackTrace,
    ),
  );
  try {
    await controls.start(audioHandler);
    windowsMediaControls = controls;
  } catch (error, stackTrace) {
    logger.log(
      'Could not initialize Windows media controls',
      error: error,
      stackTrace: stackTrace,
    );
  }
}

Future<void> initializeLinuxMediaControls() async {
  if (defaultTargetPlatform != TargetPlatform.linux) return;

  final artwork = DesktopMediaArtwork();
  final controls = LinuxMediaControls(
    handler: audioHandler,
    skipToNext: () => audioHandler.skipToNext(
      playWhenReady: audioHandler.shouldContinuePlayback,
    ),
    skipToPrevious: () => audioHandler.skipToPrevious(
      playWhenReady: audioHandler.shouldContinuePlayback,
    ),
    resolveArtwork: artwork.resolve,
    volume: () => audioHandler.volume,
    volumeStream: audioHandler.volumeStream,
    setVolume: audioHandler.setVolume,
    canGoNext: () => audioHandler.canSkipToNext,
    navigationChanges: Listenable.merge([
      repeatNotifier,
      playNextSongAutomatically,
      offlineMode,
    ]),
    canGoPrevious: () => audioHandler.hasPrevious,
    raise: () =>
        const MethodChannel('musify/window').invokeMethod<void>('raise'),
    position: () => audioHandler.currentPositionData.position,
    onError: (error, stackTrace) => logger.log(
      'Linux media controls error',
      error: error,
      stackTrace: stackTrace,
    ),
  );
  try {
    await controls.start();
    linuxMediaControls = controls;
  } catch (error, stackTrace) {
    logger.log(
      'Could not initialize Linux media controls',
      error: error,
      stackTrace: stackTrace,
    );
  }
}

void handleIncomingLink(Uri? uri) async {
  final friend = uri == null ? null : friendFromLink(uri);
  if (friend != null) {
    pendingChat.value = friend;
    return;
  }
  final invite = uri == null ? null : codeFromLink(uri);
  if (invite != null) {
    pendingInvite.value = invite;
    return;
  }
  if (uri == null || uri.scheme != 'musify' || uri.host != 'playlist') return;

  if (uri.pathSegments.length < 2 || uri.pathSegments[0] != 'custom') return;

  try {
    final encodedPlaylist = uri.pathSegments[1];
    final playlist = await PlaylistSharingService.decodeAndExpandPlaylist(
      encodedPlaylist,
    );

    if (playlist == null) {
      _showPlaylistError();
      return;
    }

    // Ensure the incoming playlist has a unique id so it can be removed later
    if (playlist['ytid'] == null || playlist['ytid'].toString().isEmpty) {
      playlist['ytid'] = PlaylistUtils.generateCustomPlaylistId();
    }

    // Check for duplicate by title and song ytids
    final incomingYtids = (playlist['list'] as List<dynamic>)
        .map((s) => s['ytid'].toString())
        .toList();

    final isDuplicate = PlaylistUtils.playlistExists(
      playlist,
      incomingYtids,
      userCustomPlaylists.value,
    );

    if (isDuplicate) {
      showToast(
        NavigationManager().context,
        NavigationManager().context.l10n!.playlistAlreadyExists,
      );
    } else {
      userCustomPlaylists.value = [...userCustomPlaylists.value, playlist];
      unawaited(
        addOrUpdateData<List>(
          'user',
          'customPlaylists',
          userCustomPlaylists.value,
        ),
      );
      showToast(
        NavigationManager().context,
        '${NavigationManager().context.l10n!.addedSuccess}!',
      );
    }
  } catch (e) {
    _showPlaylistError();
  }
}

void _showPlaylistError() {
  showToast(
    NavigationManager().context,
    NavigationManager().context.l10n!.failedToLoadPlaylist,
  );
}
