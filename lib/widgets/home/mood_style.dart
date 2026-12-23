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
import 'package:material_ui/material_ui.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/services/mood_mixes.dart';

/// Name, icon and colours of a mood. Null stands for "Surprise me".
extension MoodStyle on Mood? {
  String label(BuildContext context) {
    final l10n = context.l10n!;
    return switch (this) {
      null => l10n.surpriseMe,
      Mood.romantic => l10n.moodRomantic,
      Mood.party => l10n.moodParty,
      Mood.sad => l10n.moodSad,
      Mood.workout => l10n.moodWorkout,
      Mood.chill => l10n.moodChill,
      Mood.focus => l10n.moodFocus,
      Mood.throwback => l10n.moodThrowback,
    };
  }

  IconData get icon => switch (this) {
    null => FluentIcons.sparkle_24_filled,
    Mood.romantic => FluentIcons.heart_24_filled,
    Mood.party => FluentIcons.music_note_2_24_filled,
    Mood.sad => FluentIcons.weather_rain_24_filled,
    Mood.workout => FluentIcons.flash_24_filled,
    Mood.chill => FluentIcons.leaf_one_24_filled,
    Mood.focus => FluentIcons.headphones_24_filled,
    Mood.throwback => FluentIcons.history_24_filled,
  };

  /// Two deep colours that white text can sit on.
  (Color, Color) get colors => switch (this) {
    null => (const Color(0xFF5A35B5), const Color(0xFF1B6F8F)),
    Mood.romantic => (const Color(0xFFB02A5B), const Color(0xFF6A1B4D)),
    Mood.party => (const Color(0xFF8A2BC2), const Color(0xFFB3305F)),
    Mood.sad => (const Color(0xFF2F4F86), const Color(0xFF1D2B4F)),
    Mood.workout => (const Color(0xFFB5441F), const Color(0xFF7A1F1F)),
    Mood.chill => (const Color(0xFF1F7A63), const Color(0xFF1B4F6B)),
    Mood.focus => (const Color(0xFF34506B), const Color(0xFF243244)),
    Mood.throwback => (const Color(0xFF93601F), const Color(0xFF5B3420)),
  };
}
