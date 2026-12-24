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

import 'package:just_audio/just_audio.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/main.dart';
import 'package:musify/services/friends/friend_models.dart';
import 'package:musify/services/friends/friends_service.dart';
import 'package:musify/services/friends/listen_together.dart';
import 'package:musify/services/friends/message_alerts.dart';
import 'package:musify/services/native_bridge.dart';
import 'package:musify/services/router_service.dart';
import 'package:musify/utilities/flutter_toast.dart';
import 'package:musify/utilities/mediaitem.dart';
import 'package:musify/utilities/platform_utils.dart';
import 'package:musify/widgets/friends/flying_reactions.dart';
import 'package:rxdart/rxdart.dart';

/// Connects listening together with the player of the app.
final listenTogether = ListenTogether(
  friends: friendsService,
  player: _AppPlayer(),
);

class _AppPlayer implements SharedPlayer {
  @override
  Map? get song {
    final item = audioHandler.mediaItem.value;
    if (item == null ||
        audioHandler.isLoadingSong ||
        item.extras?['isLive'] == true) {
      return null;
    }
    return mediaItemToMap(item);
  }

  @override
  Map? get chosenSong => audioHandler.chosenWhileFollowing;

  @override
  List<Map> get songsAfter => audioHandler.songsAfterCurrent;

  @override
  bool get couldNotLoad => audioHandler.couldNotLoad;

  @override
  Map? get nextSong => audioHandler.upcomingSong;

  @override
  Duration get position => audioHandler.audioPlayer.position;

  @override
  Duration? get duration => audioHandler.audioPlayer.duration;

  @override
  bool get isPlaying => audioHandler.audioPlayer.playing;

  @override
  bool get isStalled =>
      audioHandler.audioPlayer.processingState != ProcessingState.ready;

  /// YouTube's own player in the browser only knows steps of a quarter.
  @override
  bool get canChangePace => !isWeb;

  @override
  Stream<void> get changes => MergeStream<void>([
    audioHandler.mediaItem.map((item) => item?.id).distinct(),
    audioHandler.playbackState
        .map((state) => (state.playing, state.processingState))
        .distinct(),
    audioHandler.audioPlayer.positionDiscontinuityStream.where(
      (event) => event.reason == PositionDiscontinuityReason.seek,
    ),
  ]);

  @override
  Future<void> play(Map song, Duration position) =>
      audioHandler.playWithFriend(song, position);

  @override
  void prepare(Map song) => audioHandler.prepareSong(song);

  @override
  Future<void> resume() => audioHandler.play();

  @override
  Future<void> pause() => audioHandler.pause();

  @override
  Future<void> seek(Duration position) =>
      audioHandler.seek(position, isForFriend: true);

  @override
  Future<void> insert(List<Map> songs) => audioHandler.insertAndPlay(songs);

  @override
  Future<void> enqueue(Map song, {required bool isNext}) => isNext
      ? audioHandler.queueAfterCurrent(song)
      : audioHandler.addToQueue(song);

  @override
  Future<void> skip({required bool isBack}) =>
      audioHandler.skipForFriend(isBack: isBack);

  @override
  Future<void> setPace(double pace) => audioHandler.setFollowingPace(pace);
}

bool _isStarted = false;
Timer? _backgroundTimer;
DateTime? _hiddenAt;
Timer? _alertsTimer;

/// Called once when the app starts.
void startFriends() {
  if (_isStarted) return;
  _isStarted = true;
  listenTogether.addListener(() {
    unawaited(
      audioHandler.setSharedSession(
        isActive: listenTogether.isActive,
        isFollowing: listenTogether.session?.role == ListenRole.guest,
        canAsk: listenTogether.canShareChoice,
      ),
    );
  });
  audioHandler.askFriend = listenTogether.ask;
  listenTogether.deeds.listen((deed) {
    final context = NavigationManager().context;
    final name = friendsService.friend(deed.friendId)?.name ?? '';
    final title = deed.song?['title']?.toString() ?? '';
    final text = switch (deed.wish) {
      Wish.play => context.l10n!.friendChose(name, title),
      Wish.soon || Wish.add => context.l10n!.friendAdded(name, title),
      Wish.next || Wish.back || Wish.seek => null,
    };
    if (text != null) showToast(context, text);
  });
  listenTogether.reactionStream.listen(flyReaction);
  listenTogether.farewells.listen((friendId) {
    final context = NavigationManager().context;
    final name = friendsService.friend(friendId)?.name ?? '';
    showToast(context, context.l10n!.friendLeft(name));
  });
  // Also for the case that the app is closed without a warning.
  friendsService.addListener(() {
    if (_hiddenAt != null || (_alertsTimer?.isActive ?? false)) return;
    _alertsTimer = Timer(const Duration(seconds: 5), () {
      if (_hiddenAt == null) unawaited(updateMessageAlerts());
    });
  });
  friendsService.arrivals.listen((arrival) {
    if (_hiddenAt != null && canAlertMessages) {
      // Music plays while the app is out of sight.
      unawaited(NativeBridge.checkFriendMail().catchError((_) {}));
      return;
    }
    final (friend, message) = arrival;
    final text = switch (message.kind) {
      MessageKind.text => message.text,
      MessageKind.song => '🎵 ${message.songs.firstOrNull?['title'] ?? ''}',
      MessageKind.playlist => '🎶 ${message.text}',
      MessageKind.photo => '📷',
      MessageKind.voice => '🎤',
    };
    showToast(NavigationManager().context, '${friend.name}: $text');
  });
  unawaited(friendsService.start());
}

/// Friends stay connected while the app is visible, and in the background only
/// while listening together, which saves battery and data.
void onFriendsVisibilityChange({required bool isVisible}) {
  _backgroundTimer?.cancel();
  if (isVisible) {
    final away = DateTime.now().difference(_hiddenAt ?? DateTime.now());
    _hiddenAt = null;
    unawaited(
      away > const Duration(seconds: 5)
          ? friendsService.refresh()
          : friendsService.start(),
    );
    return;
  }
  _hiddenAt ??= DateTime.now();
  unawaited(updateMessageAlerts());
  _backgroundTimer = Timer(const Duration(seconds: 45), () {
    if (listenTogether.session == null) unawaited(friendsService.stop());
  });
}
