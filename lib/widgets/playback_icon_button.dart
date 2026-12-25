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

import 'package:audio_service/audio_service.dart';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/main.dart';
import 'package:musify/services/appearance_service.dart';
import 'package:musify/theme/skins.dart';
import 'package:musify/widgets/skins/nimi_decor.dart';
import 'package:musify/widgets/skins/worlds.dart';

Widget buildPlaybackIconButton(
  double iconSize,
  Color iconColor,
  Color backgroundColor, {
  EdgeInsets? padding,
  bool autofocus = false,
}) {
  return StreamBuilder<PlaybackState>(
    stream: audioHandler.playbackState.distinct((previous, current) {
      // Only rebuild if relevant state changes
      return previous.playing == current.playing &&
          previous.processingState == current.processingState;
    }),
    builder: (context, snapshot) {
      final playbackState = snapshot.data;
      final processingState = playbackState?.processingState;
      final isPlaying = playbackState?.playing ?? false;

      // Looks without a filled button need an icon that shows on its own.
      final foreground = switch (appSkin.value) {
        AppSkin.neon || AppSkin.minimal => backgroundColor,
        _ => iconColor,
      };

      Widget iconWidget;
      VoidCallback? onPressed;
      String? semanticLabel;

      if (processingState == AudioProcessingState.loading ||
          processingState == AudioProcessingState.buffering) {
        iconWidget = SizedBox(
          width: iconSize,
          height: iconSize,
          child: CircularProgressIndicator(
            strokeWidth: 2.5,
            valueColor: AlwaysStoppedAnimation<Color>(foreground),
          ),
        );
        onPressed = null;
        semanticLabel = context.l10n!.loading;
      } else if (processingState == AudioProcessingState.completed) {
        iconWidget = Icon(
          FluentIcons.arrow_counterclockwise_24_regular,
          color: foreground,
          size: iconSize,
        );
        onPressed = () => audioHandler.playAgain();
        semanticLabel = context.l10n!.replay;
      } else {
        iconWidget = Icon(
          isPlaying ? FluentIcons.pause_24_filled : FluentIcons.play_24_filled,
          color: foreground,
          size: iconSize,
        );
        onPressed = isPlaying ? audioHandler.pause : audioHandler.play;
        semanticLabel = isPlaying ? context.l10n!.pause : context.l10n!.play;
      }

      final skin = appSkin.value;
      final isKey = skin == AppSkin.cassette;
      final isFlower = skin == AppSkin.sakura;

      final button = RawMaterialButton(
        elevation: 0,
        autofocus: autofocus,
        onPressed: onPressed,
        fillColor: switch (skin) {
          AppSkin.neon => backgroundColor.withValues(alpha: 0.12),
          AppSkin.minimal => Colors.transparent,
          _ => backgroundColor,
        },
        splashColor: Colors.transparent,
        // The key is too low for the padding of a round button.
        padding: isKey || isFlower || skin == AppSkin.nimi
            ? EdgeInsets.zero
            : padding ?? EdgeInsets.all(iconSize * 0.35),
        shape: skin == AppSkin.nimi
            ? const HeartBorder()
            : isFlower
            ? const BlossomBorder()
            : isKey
            ? RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))
            : CircleBorder(
                side: skin == AppSkin.neon
                    ? BorderSide(color: backgroundColor, width: 2.5)
                    : BorderSide.none,
              ),
        constraints: BoxConstraints.tightFor(
          width:
              iconSize *
              (isKey || skin == AppSkin.nimi
                  ? 2.5
                  : isFlower
                  ? 2.45
                  : 2),
          height:
              iconSize *
              (isKey
                  ? 1.7
                  : skin == AppSkin.nimi
                  ? 2.25
                  : isFlower
                  ? 2.45
                  : 2),
        ),
        materialTapTargetSize: MaterialTapTargetSize.padded,
        child: Semantics(label: semanticLabel, button: true, child: iconWidget),
      );
      return skin == AppSkin.nimi
          ? Heartbeat(isActive: isPlaying, child: button)
          : button;
    },
  );
}

class PlaybackIconButton extends StatelessWidget {
  const PlaybackIconButton({
    super.key,
    required this.iconSize,
    required this.iconColor,
    required this.backgroundColor,
    this.padding,
    this.autofocus = false,
  });

  final bool autofocus;

  final double iconSize;
  final Color iconColor;
  final Color backgroundColor;
  final EdgeInsets? padding;

  @override
  Widget build(BuildContext context) {
    return buildPlaybackIconButton(
      iconSize,
      iconColor,
      backgroundColor,
      padding: padding,
      autofocus: autofocus,
    );
  }
}
