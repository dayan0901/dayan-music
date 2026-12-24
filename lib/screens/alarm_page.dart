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
import 'package:musify/services/common_services.dart';
import 'package:musify/services/native_bridge.dart';
import 'package:musify/services/wake_alarm.dart';
import 'package:musify/utilities/flutter_toast.dart';
import 'package:musify/widgets/mini_player_bottom_space.dart';

/// The time and the song to wake up with.
class AlarmPage extends StatefulWidget {
  const AlarmPage({super.key});

  @override
  State<AlarmPage> createState() => _AlarmPageState();
}

class _AlarmPageState extends State<AlarmPage> {
  @override
  void initState() {
    super.initState();
    unawaited(wakeAlarm.read());
  }

  Future<void> _switch({required bool isOn}) async {
    if (isOn && !await NativeBridge.askForNotifications()) {
      if (!mounted) return;
      showToast(context, context.l10n!.messageAlertsBlocked);
      return;
    }
    if (isOn && !wakeAlarm.hasSong) {
      if (!mounted || !await _chooseSong()) return;
    }
    await wakeAlarm.change(isOn: isOn);
  }

  Future<void> _chooseTime() async {
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: wakeAlarm.hour, minute: wakeAlarm.minute),
    );
    if (time == null) return;
    await wakeAlarm.change(hour: time.hour, minute: time.minute);
    if (!wakeAlarm.isOn && mounted) await _switch(isOn: true);
  }

  Future<bool> _chooseSong() async {
    final song = await Navigator.of(context)
        .push<Map>(MaterialPageRoute(builder: (_) => const _SongPicker()));
    if (song == null || !mounted) return false;
    final isThere = await wakeAlarm.choose(song);
    if (!isThere && mounted) showToast(context, context.l10n!.alarmNoSong);
    return isThere;
  }

  String _nextText(BuildContext context) {
    final l10n = context.l10n!;
    final next = wakeAlarm.next;
    if (next == null) return l10n.alarmOff;
    final left = next.difference(DateTime.now()) + const Duration(minutes: 1);
    return left.inHours == 0
        ? l10n.alarmInMinutes(left.inMinutes)
        : l10n.alarmIn(left.inHours, left.inMinutes % 60);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n!;
    final colors = Theme.of(context).colorScheme;
    final material = MaterialLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.alarm)),
      body: ListenableBuilder(
        listenable: wakeAlarm,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          children: [
            _Panel(
              onTap: _chooseTime,
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        FittedBox(
                          child: Text(
                            material.formatTimeOfDay(
                              TimeOfDay(
                                hour: wakeAlarm.hour,
                                minute: wakeAlarm.minute,
                              ),
                              alwaysUse24HourFormat:
                                  MediaQuery.alwaysUse24HourFormatOf(context),
                            ),
                            style: TextStyle(
                              fontSize: 52,
                              height: 1.1,
                              fontWeight: FontWeight.w600,
                              color: wakeAlarm.isOn
                                  ? colors.onSurface
                                  : colors.onSurfaceVariant,
                            ),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          _nextText(context),
                          style: TextStyle(color: colors.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Switch(
                    value: wakeAlarm.isOn,
                    onChanged: (isOn) => _switch(isOn: isOn),
                  ),
                ],
              ),
            ),
            _Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    wakeAlarm.days == 0 ? l10n.alarmOnce : l10n.alarmRepeats,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      for (var day = 0; day < 7; day++)
                        Expanded(child: _day(context, day)),
                    ],
                  ),
                ],
              ),
            ),
            _Panel(
              onTap: wakeAlarm.isLoadingSong ? null : _chooseSong,
              child: Row(
                children: [
                  if (wakeAlarm.isLoadingSong)
                    const SizedBox.square(
                      dimension: 24,
                      child: CircularProgressIndicator(strokeWidth: 2.5),
                    )
                  else
                    Icon(
                      FluentIcons.music_note_2_24_filled,
                      color: colors.primary,
                    ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          wakeAlarm.isLoadingSong
                              ? l10n.alarmLoadingSong
                              : wakeAlarm.hasSong
                              ? wakeAlarm.title
                              : l10n.alarmChooseSong,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        if (wakeAlarm.artist.isNotEmpty)
                          Text(
                            wakeAlarm.artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: colors.onSurfaceVariant),
                          ),
                      ],
                    ),
                  ),
                  const Icon(FluentIcons.chevron_right_24_regular),
                ],
              ),
            ),
            if (wakeAlarm.hasSong)
              Center(
                child: TextButton.icon(
                  onPressed: NativeBridge.testAlarm,
                  icon: const Icon(FluentIcons.play_24_regular),
                  label: Text(l10n.alarmTry),
                ),
              ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                l10n.alarmDescription,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: colors.onSurfaceVariant),
              ),
            ),
            const MiniPlayerBottomSpace(),
          ],
        ),
      ),
    );
  }

  Widget _day(BuildContext context, int day) {
    final colors = Theme.of(context).colorScheme;
    final material = MaterialLocalizations.of(context);
    final isOn = wakeAlarm.days & (1 << day) != 0;
    return Semantics(
      selected: isOn,
      button: true,
      child: InkResponse(
        radius: 24,
        onTap: () => wakeAlarm.change(days: wakeAlarm.days ^ (1 << day)),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          height: 40,
          margin: const EdgeInsets.symmetric(horizontal: 2),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: isOn ? colors.primary : colors.surfaceContainerHighest,
          ),
          child: Text(
            // Counted from Sunday there.
            material.narrowWeekdays[(day + 1) % 7],
            style: TextStyle(
              fontWeight: FontWeight.w600,
              color: isOn ? colors.onPrimary : colors.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({required this.child, this.onTap});

  final Widget child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Material(
      color: Theme.of(context).colorScheme.surfaceContainer,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(padding: const EdgeInsets.all(18), child: child),
      ),
    ),
  );
}

/// Songs the user knows, or any other through the search.
class _SongPicker extends StatefulWidget {
  const _SongPicker();

  @override
  State<_SongPicker> createState() => _SongPickerState();
}

class _SongPickerState extends State<_SongPicker> {
  late List<Map> _songs = _known();
  bool _isSearching = false;
  int _search = 0;

  static List<Map> _known() {
    final seen = <String>{};
    return [
      for (final song in [
        ...userLikedSongsList.value.reversed,
        ...userRecentlyPlayed.value,
      ])
        if (song is Map &&
            song['isLive'] != true &&
            seen.add('${song['ytid']}'))
          song,
    ].take(100).toList();
  }

  Future<void> _find(String text) async {
    final search = ++_search;
    if (text.trim().isEmpty) {
      setState(() {
        _songs = _known();
        _isSearching = false;
      });
      return;
    }
    setState(() => _isSearching = true);
    final found = await fetchSongsList(text.trim());
    if (!mounted || search != _search) return;
    setState(() {
      _songs = found.whereType<Map>().toList();
      _isSearching = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n!;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.alarmChooseSong)),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: TextField(
              textInputAction: TextInputAction.search,
              onSubmitted: _find,
              decoration: InputDecoration(
                hintText: l10n.search,
                prefixIcon: const Icon(FluentIcons.search_24_regular),
              ),
            ),
          ),
          if (_isSearching) const LinearProgressIndicator(minHeight: 2),
          Expanded(
            child: ListView.builder(
              itemCount: _songs.length + 1,
              itemBuilder: (context, index) {
                if (index == _songs.length) {
                  return const MiniPlayerBottomSpace();
                }
                final song = _songs[index];
                return ListTile(
                  leading: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.network(
                      song['lowResImage']?.toString() ?? '',
                      width: 48,
                      height: 48,
                      cacheWidth: 144,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => const SizedBox.square(
                        dimension: 48,
                        child: Icon(FluentIcons.music_note_2_24_regular),
                      ),
                    ),
                  ),
                  title: Text(
                    song['title']?.toString() ?? '',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    song['artist']?.toString() ?? '',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  onTap: () => Navigator.pop(context, song),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
