// From Mornye (lib/widgets/player_kinds/player_sleep_timer.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune:
// only the phone's list, for songs.

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../third_party/mornye/settings_rows.dart';
import '../settings/settings_page_frame.dart';
import 'sleep_timer.dart';

/// When the sleep timer pauses the music, if it does.
final sleepStateProvider = Provider<SleepState>((ref) {
  final state = ref.watch(audioHandlerProvider).sleepTimer.state;
  state.addListener(ref.invalidateSelf);
  ref.onDispose(() => state.removeListener(ref.invalidateSelf));
  return state.value;
});

/// When a running sleep timer stops the music, or null without one.
String? sleepTimerSummary(BuildContext context, SleepState state) {
  if (state.endOfSong) return 'Ends after this song';
  final endsAt = state.endsAt;
  if (endsAt == null) return null;
  return 'Ends at ${TimeOfDay.fromDateTime(endsAt).format(context)}';
}

const _endOfSong = -1;
const _off = 0;

/// Offers timed stops, the end of the song, and turning a running timer off.
Future<void> showSleepTimerSheet(BuildContext context, WidgetRef ref) async {
  final timer = ref.read(audioHandlerProvider).sleepTimer;
  final state = timer.state.value;
  final chosen = await showSettingsChoices<int>(
    context,
    title: 'Sleep timer',
    selected: state.endOfSong ? _endOfSong : null,
    choices: [
      for (final minutes in const [15, 30, 45, 60])
        (
          value: minutes,
          icon: CupertinoIcons.timer,
          title: '$minutes minutes',
          subtitle: null,
        ),
      // Only Android's player can stop exactly where a song ends.
      if (defaultTargetPlatform == TargetPlatform.android)
        (
          value: _endOfSong,
          icon: CupertinoIcons.music_note,
          title: 'End of song',
          subtitle: null,
        ),
      if (state.active)
        (
          value: _off,
          icon: CupertinoIcons.clear_circled,
          title: 'Turn off sleep timer',
          subtitle: sleepTimerSummary(context, state),
        ),
    ],
  );
  if (chosen == null) return;
  switch (chosen) {
    case _off:
      timer.cancel();
    case _endOfSong:
      timer.startEndOfSong();
    default:
      timer.start(Duration(minutes: chosen));
  }
  if (!context.mounted) return;
  showSettingsMessage(context, switch (chosen) {
    _off => 'Sleep timer turned off',
    _endOfSong => 'Playback pauses when this song ends',
    _ => 'Sleep timer set for $chosen minutes',
  });
}
