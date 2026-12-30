// From Mornye (lib/widgets/lyrics_size_setting.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder. Changed for NocTune:
// built from its own rows, for its own timing of a song.

import 'dart:async' show unawaited;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/tr.dart';
import '../../../features/lyrics/lyrics_offset.dart';
import '../../../features/lyrics/lyrics_settings.dart';
import '../glass_sheet.dart';
import '../material/look_icon.dart';
import '../settings_rows.dart';
import 'lyrics_output.dart';
import 'lyrics_output_offset_provider.dart';

/// A lyrics timing offset as the sliders show it, such as `In sync` or
/// `0.5 s later`.
String lyricsOffsetLabel(num value) {
  final ms = value.round();
  if (ms == 0) return tr('In sync');
  final seconds = (ms.abs() / 1000).toStringAsFixed(1);
  return ms > 0
      ? tr('{seconds} s later', {'seconds': seconds})
      : tr('{seconds} s earlier', {'seconds': seconds});
}

/// What lyrics timing calls [output]: its own name, or its kind for the
/// phone's speaker and an output without a name.
String lyricsOutputLabel(LyricsOutput output) =>
    output.builtIn || output.name.trim().isEmpty
    ? tr(switch (output.type) {
        'speaker' => 'Phone speaker',
        'earpiece' => 'Earpiece',
        'wired_headphones' => 'Wired headphones',
        'wired_headset' => 'Wired headset',
        'line' => 'Line out',
        'bluetooth' => 'Bluetooth',
        'bluetooth_le' => 'Bluetooth LE Audio',
        'usb' => 'USB audio',
        'usb_headset' => 'USB headset',
        'hdmi' => 'HDMI',
        'dock' => 'Dock',
        'cast' => 'Cast',
        'hearing_aid' => 'Hearing aid',
        'airplay' => 'AirPlay',
        'car' => 'Car audio',
        _ => 'Other',
      })
    : output.name.trim();

/// How much later (or earlier) synced lyrics follow playback, for audio that
/// reaches the listener late, such as over Bluetooth. It applies to every
/// song. Each audio output keeps its own, named below the title: [brief]
/// names only the output, as the player's sheet does beside This song's
/// title. [title] defaults to the settings page's.
class LyricsOffsetSetting extends ConsumerWidget {
  const LyricsOffsetSetting({super.key, this.title, this.brief = false});

  final String? title;
  final bool brief;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final output = ref.watch(lyricsOutputProvider);
    final name = output == null ? null : lyricsOutputLabel(output);
    return _LyricsOffsetSlider(
      title: title ?? tr('Lyrics timing'),
      subtitle: switch (name) {
        null => tr(
          'Show synced lyrics later or earlier, for example when Bluetooth audio arrives late',
        ),
        _ when brief => tr('On {output}', {'output': name}),
        _ => tr(
          'Show synced lyrics later or earlier on {output}. Each audio output, such as a car or a Bluetooth speaker, keeps its own timing',
          {'output': name},
        ),
      },
      offsetMs: ref.watch(lyricsOutputOffsetMsProvider),
      maxMs: LyricsSettings.maxOffsetMs,
      onChanged: (value) => output == null
          ? ref
                .read(lyricsSettingsProvider.notifier)
                .set(LyricsSettings.offset, value)
          : ref
                .read(lyricsOutputOffsetsProvider.notifier)
                .setOffsetMs(output, value),
    );
  }
}

/// An audio output's own lyrics timing in Settings: the output, its timing,
/// and a button that forgets it, so the output follows the app-wide timing
/// again.
class LyricsOutputOffsetItem extends ConsumerWidget {
  const LyricsOutputOffsetItem({super.key, required this.entry});

  final LyricsOutputOffset entry;

  @override
  Widget build(BuildContext context, WidgetRef ref) => SettingsItem(
    title: lyricsOutputLabel(entry.output),
    subtitle: lyricsOffsetLabel(entry.offsetMs),
    trailing: IconButton(
      tooltip: tr('Remove'),
      onPressed: () => ref
          .read(lyricsOutputOffsetsProvider.notifier)
          .forget(entry.output.key),
      icon: const LookIcon(CupertinoIcons.xmark, size: 20),
    ),
  );
}

/// The app-wide lyrics timing in the per-output list: the timing of every
/// output without its own, with a reset button.
class LyricsOtherOutputsItem extends ConsumerWidget {
  const LyricsOtherOutputsItem({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final offsetMs = ref.watch(
      lyricsSettingsProvider.select((settings) => settings.lyricsOffsetMs),
    );
    return SettingsItem(
      title: tr('Other outputs'),
      subtitle: lyricsOffsetLabel(offsetMs),
      trailing: SettingsResetButton(
        onPressed: offsetMs == 0
            ? null
            : () => ref
                  .read(lyricsSettingsProvider.notifier)
                  .set(LyricsSettings.offset, 0),
      ),
    );
  }
}

/// The playing song's own lyrics timing, for lyrics that are early or late
/// on that song whatever plays it. Added to [LyricsOffsetSetting]'s.
class SongLyricsOffsetSetting extends ConsumerWidget {
  const SongLyricsOffsetSetting({
    super.key,
    required this.trackId,
    this.subtitle,
  });

  final int trackId;

  /// The song's title, so it reads which song this is.
  final String? subtitle;

  @override
  Widget build(BuildContext context, WidgetRef ref) => _LyricsOffsetSlider(
    title: tr('This song'),
    subtitle: subtitle,
    // A song's own correction is kept the other way round: how much earlier.
    offsetMs: -ref.watch(lyricsOffsetOfProvider(trackId)),
    maxMs: kMaxLyricsOffsetMs,
    onChanged: (value) =>
        ref.read(lyricsOffsetProvider.notifier).set(trackId, -value),
  );
}

class _LyricsOffsetSlider extends StatelessWidget {
  const _LyricsOffsetSlider({
    required this.title,
    required this.subtitle,
    required this.offsetMs,
    required this.maxMs,
    required this.onChanged,
  });

  final String title;
  final String? subtitle;
  final int offsetMs;
  final int maxMs;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => SettingsSliderRow(
    title: title,
    subtitle: subtitle,
    value: offsetMs.toDouble(),
    valueLabel: lyricsOffsetLabel,
    min: -maxMs.toDouble(),
    max: maxMs.toDouble(),
    divisions: maxMs ~/ 50,
    centered: true,
    trailing: SettingsResetButton(
      onPressed: offsetMs == 0 ? null : () => onChanged(0),
    ),
    onChanged: (value) => onChanged((value / 100).round() * 100),
  );
}

/// Opens the lyrics timing of the playing song from the player: "This song"
/// above "All songs", which is the playing output's offset.
Future<void> showLyricsTimingSheet(
  BuildContext context, {
  required int trackId,
  required String songTitle,
}) {
  // The output may have changed without a device coming or going.
  unawaited(LyricsOutputWatcher.instance.refresh());
  return showMornyeGlassSheet<void>(
    context,
    builder: (context) => MornyeSheetFrame(
      title: tr('Lyrics timing'),
      child: SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: 16),
        child: SettingsGroup(
          children: [
            SongLyricsOffsetSetting(trackId: trackId, subtitle: songTitle),
            LyricsOffsetSetting(title: tr('All songs'), brief: true),
          ],
        ),
      ),
    ),
  );
}
