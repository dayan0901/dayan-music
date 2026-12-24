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

import 'dart:math' as math;

/// Volume for falling asleep, while [left] goes from 1 to 0. The ear hears a
/// straight line as nothing, nothing, and then gone, so this falls faster at
/// first and lets the end die away.
double sleepFadeVolume(double left) =>
    math.pow(left.clamp(0.0, 1.0), 1.8).toDouble();

/// Volume from 0 to 1 at [position], rising at the start of a song and
/// falling at its end.
double songEdgeVolume({
  required Duration position,
  required Duration duration,
  required Duration fadeIn,
  required Duration fadeOut,
}) {
  final start = position.inMilliseconds / fadeIn.inMilliseconds;
  final end = (duration - position).inMilliseconds / fadeOut.inMilliseconds;
  // Never fully silent, so a missed update cannot leave a song muted.
  return (start < end ? start : end).clamp(0.05, 1.0);
}
