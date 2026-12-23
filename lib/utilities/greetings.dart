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

/// Short, cheerful lines for the top of the home screen.
List<String> greetingsFor(DateTime now, {String name = ''}) {
  final isWeekend =
      now.weekday == DateTime.saturday || now.weekday == DateTime.sunday;
  return [
    if (name.isNotEmpty) 'Hey $name!',
    if (now.weekday == DateTime.friday && now.hour >= 15) 'It’s Friyay!',
    if (isWeekend) 'Weekend mood',
    ...switch (now.hour) {
      >= 4 && < 11 => ['Rise & vibe', 'Chai + tunes?', 'Fresh beats?'],
      >= 11 && < 16 => ['Lunch jam?', 'Turn it up', 'Good vibes on'],
      >= 16 && < 20 => ['Golden hour', 'Dance break?', 'Unwind time'],
      >= 20 && < 23 => ['Your stage', 'Sing along?', 'Mood: music'],
      _ => ['Night owl?', 'Still up?', 'Moonlit mix'],
    },
  ];
}
