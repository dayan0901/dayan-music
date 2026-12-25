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

import 'package:file_picker/file_picker.dart';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/constants/app_constants.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/main.dart';
import 'package:musify/screens/friends/friends_page.dart';
import 'package:musify/screens/time_machine_page.dart';
import 'package:musify/screens/welcome/welcome_page.dart';
import 'package:musify/services/appearance_service.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/services/friends/friends_service.dart';
import 'package:musify/services/listening_stats_service.dart';
import 'package:musify/services/profile_service.dart';
import 'package:musify/utilities/flutter_toast.dart';
import 'package:musify/utilities/listening_stats_utils.dart';
import 'package:musify/widgets/custom_bar.dart';
import 'package:musify/widgets/mini_player_bottom_space.dart';
import 'package:musify/widgets/tv/remote_tap.dart';

Future<void> openProfile(BuildContext context) =>
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const ProfilePage()));

/// The user's own picture, or the first letter of the name.
class ProfileAvatar extends StatelessWidget {
  const ProfileAvatar({super.key, this.radius = 16});

  final double radius;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([profilePicture, userProfile]),
    builder: (context, _) {
      final name = userProfile.value?.name.trim() ?? '';
      final picture = profilePicture.value;
      if (name.isEmpty && picture == null) {
        final colors = Theme.of(context).colorScheme;
        return CircleAvatar(
          radius: radius,
          backgroundColor: colors.primaryContainer,
          child: Icon(
            FluentIcons.person_24_filled,
            size: radius * 1.15,
            color: colors.onPrimaryContainer,
          ),
        );
      }
      return FriendAvatar(name: name, picture: picture, radius: radius);
    },
  );
}

/// The user's name and picture, and a little of what they listen to.
class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key});

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  bool _isBusy = false;

  Future<void> _choosePicture() async {
    if (_isBusy) return;
    final l10n = context.l10n!;
    try {
      final picked = await FilePicker.pickFile(type: FileType.image);
      if (picked == null || !mounted) return;
      setState(() => _isBusy = true);
      final isRead = await setProfilePicture(await picked.readAsBytes());
      if (!isRead && mounted) showToast(context, l10n.pictureNotRead);
    } catch (e, stackTrace) {
      logger.log('Picture not taken over', error: e, stackTrace: stackTrace);
      if (mounted) showToast(context, l10n.pictureNotRead);
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _rename() async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _NameDialog(name: userProfile.value?.name ?? ''),
    );
    if (name != null) await renameProfile(name);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n!;
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.yourProfile)),
      body: ListenableBuilder(
        listenable: Listenable.merge([
          userProfile,
          profilePicture,
          friendsSeePicture,
          friendsService,
          userLikedSongsList,
        ]),
        builder: (context, _) {
          final name = userProfile.value?.name.trim() ?? '';
          final months = listeningStatsService.availableMonthKeys;
          final monthKey = listeningStatsMonthKey(DateTime.now());
          final minutes = months.contains(monthKey)
              ? monthDisplayMinutes(listeningStatsService.monthStats(monthKey))
              : 0;
          return ListView(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            children: [
              const SizedBox(height: 12),
              Center(
                child: RemoteTap(
                  onTap: _choosePicture,
                  child: Semantics(
                    button: true,
                    label: l10n.changePicture,
                    child: Stack(
                      children: [
                        const ProfileAvatar(radius: 68),
                        PositionedDirectional(
                          end: 0,
                          bottom: 0,
                          child: CircleAvatar(
                            radius: 21,
                            backgroundColor: colors.surface,
                            child: CircleAvatar(
                              radius: 18,
                              backgroundColor: colors.primary,
                              child: _isBusy
                                  ? SizedBox.square(
                                      dimension: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2.5,
                                        color: colors.onPrimary,
                                      ),
                                    )
                                  : Icon(
                                      FluentIcons.camera_24_filled,
                                      size: 20,
                                      color: colors.onPrimary,
                                    ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Center(
                child: TextButton.icon(
                  onPressed: _rename,
                  iconAlignment: IconAlignment.end,
                  icon: Icon(
                    FluentIcons.edit_20_regular,
                    color: colors.onSurfaceVariant,
                  ),
                  label: Text(
                    name.isEmpty ? l10n.yourName : name,
                    style: appSkin.value.heading(28, colors.onSurface),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  _Number('$minutes', l10n.profileMinutes),
                  _Number(
                    '${userLikedSongsList.value.length}',
                    l10n.likedSongs,
                  ),
                  _Number('${friendsService.friends.length}', l10n.friends),
                ],
              ),
              const SizedBox(height: 18),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Column(
                  children: [
                    CustomBar(
                      l10n.timeMachine,
                      FluentIcons.clock_24_regular,
                      borderRadius: commonCustomBarRadiusFirst,
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const TimeMachinePage(),
                        ),
                      ),
                    ),
                    if (profilePicture.value != null) ...[
                      CustomBar(
                        l10n.friendsSeePicture,
                        FluentIcons.people_24_regular,
                        description: l10n.friendsSeePictureNote,
                        trailing: Switch(
                          value: friendsSeePicture.value,
                          onChanged: (value) =>
                              unawaited(setFriendsSeePicture(isOn: value)),
                        ),
                      ),
                      CustomBar(
                        l10n.removePicture,
                        FluentIcons.delete_24_regular,
                        onTap: () => unawaited(setProfilePicture(null)),
                      ),
                    ],
                    CustomBar(
                      l10n.aboutYou,
                      FluentIcons.person_24_regular,
                      description: l10n.aboutYouDescription,
                      borderRadius: commonCustomBarRadiusLast,
                      onTap: () => showWelcome(context),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Text(
                l10n.profilePrivate,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: colors.onSurfaceVariant),
              ),
              const MiniPlayerBottomSpace(),
            ],
          );
        },
      ),
    );
  }
}

class _Number extends StatelessWidget {
  const _Number(this.value, this.label);

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Expanded(
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 4),
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 6),
        decoration: BoxDecoration(
          color: colors.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Column(
          children: [
            FittedBox(
              child: Text(
                value,
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                  color: colors.primary,
                ),
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}

class _NameDialog extends StatefulWidget {
  const _NameDialog({required this.name});

  final String name;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _controller = TextEditingController(text: widget.name);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _save() => Navigator.pop(context, _controller.text);

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n!;
    return AlertDialog(
      title: Text(l10n.yourName),
      content: TextField(
        controller: _controller,
        autofocus: true,
        maxLength: 30,
        textCapitalization: TextCapitalization.words,
        onSubmitted: (_) => _save(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.cancel),
        ),
        FilledButton(onPressed: _save, child: Text(l10n.save)),
      ],
    );
  }
}
