// From Mornye (lib/widgets/playback_tempo_sheet.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune:
// built from NocTune's settings rows, and for songs only.

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/theme/noc_theme.dart' show nocFontFamily;
import '../../core/tr.dart';
import '../../third_party/mornye/action_button.dart';
import '../../third_party/mornye/glass_sheet.dart';
import '../../third_party/mornye/material/choice_group.dart';
import '../../third_party/mornye/material/look_icon.dart';
import '../../third_party/mornye/settings_rows.dart';
import '../../third_party/spotiflac/mornye_chrome.dart';
import 'bpm_controls.dart';
import 'playback_mapping.dart';
import 'playback_options.dart';

const _quickSpeeds = [0.75, 1.0, 1.25, 1.5];

/// [number] without zeros at its end.
String _plain(double number) =>
    number.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');

String speedLabel(double speed) => '${_plain(speed)}x';

/// Semitones with their sign, such as `+2` or `−1`, a real minus sign.
String pitchLabel(double semitones) => switch (semitones) {
  > 0 => '+${_plain(semitones)}',
  < 0 => '−${_plain(-semitones)}',
  _ => '0',
};

/// What [tempo] changes, such as `1.25x, +2 semitones`; null for nothing.
String? tempoSummary(PlaybackTempo tempo) {
  final parts = [
    if (tempo.speed != 1) speedLabel(tempo.speed),
    if (!tempo.keepPitch) tr('Pitch follows speed'),
    if (tempo.pitch != 0)
      '${pitchLabel(tempo.pitch)} '
          '${tempo.pitch.abs() == 1 ? 'semitone' : 'semitones'}',
  ];
  return parts.isEmpty ? null : parts.join(', ');
}

/// The speed and pitch the playing song keeps for itself, if it does.
final ownTempoProvider = Provider<PlaybackTempo?>((ref) {
  final id = ref.watch(currentMediaItemProvider).value?.id;
  return ref.watch(songTemposProvider)[id];
});

/// The speed and pitch of what is playing.
final currentTempoProvider = Provider<PlaybackTempo>(
  (ref) =>
      ref.watch(ownTempoProvider) ??
      ref.watch(playbackOptionsProvider.select((options) => options.tempo)),
);

Future<void> showTempoSheet(BuildContext context) {
  final theme = Theme.of(context);
  return showMornyeGlassSheet<void>(
    context,
    builder: (_) => Theme(
      data: theme,
      child: MornyeSheetFrame(
        title: tr('Speed and pitch'),
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(16, 8, 16, 16),
          child: _TempoControls(),
        ),
      ),
    ),
  );
}

/// Speed, Keep pitch and pitch for every song, or for the playing one while
/// it keeps its own.
class _TempoControls extends ConsumerWidget {
  const _TempoControls();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tempo = ref.watch(currentTempoProvider);
    final own = ref.watch(ownTempoProvider) != null;
    final item = ref.watch(currentMediaItemProvider).value;
    // Where a song from the internet is changes, so it can't be known again.
    final canRemember = item?.extras?[kTrackIdExtra] != null;
    final android = defaultTargetPlatform == TargetPlatform.android;

    void change(PlaybackTempo tempo) => own
        ? ref.read(songTemposProvider.notifier).set(item!.id, tempo)
        : ref
              .read(playbackOptionsProvider.notifier)
              .change((options) => options.copyWith(tempo: tempo));

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        if (canRemember)
          SettingsGroup(
            margin: EdgeInsets.zero,
            children: [
              SettingsSwitchItem(
                title: tr('Remember for this song'),
                subtitle: tr(
                  'Off uses the same speed and pitch for every song',
                ),
                value: own,
                onChanged: (value) => ref
                    .read(songTemposProvider.notifier)
                    .set(item!.id, value ? tempo : null),
              ),
            ],
          ),
        SettingsGroup(
          margin: EdgeInsets.zero,
          children: [
            SettingsSliderRow(
              title: tr('Speed'),
              value: tempo.speed,
              valueLabel: speedLabel,
              min: PlaybackTempo.minSpeed,
              max: PlaybackTempo.maxSpeed,
              divisions: 30,
              onChanged: (value) => change(
                tempo.copyWith(speed: (value * 20).roundToDouble() / 20),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
              child: AppChoiceChipGroup(
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final speed in _quickSpeeds)
                      MornyeFilterChip(
                        label: speedLabel(speed),
                        selected: tempo.speed == speed,
                        glass: false,
                        onTap: () => change(tempo.copyWith(speed: speed)),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
        if (android && canRemember)
          SettingsGroup(
            margin: EdgeInsets.zero,
            children: [
              BpmControls(
                speed: tempo.speed,
                onSpeed: (speed) => change(tempo.copyWith(speed: speed)),
              ),
            ],
          ),
        if (android)
          SettingsGroup(
            margin: EdgeInsets.zero,
            children: [
              SettingsSwitchItem(
                title: tr('Keep pitch'),
                subtitle: tr(
                  'Off lets the pitch follow the speed, like a record '
                  'played faster or slower',
                ),
                value: tempo.keepPitch,
                onChanged: (value) => change(tempo.copyWith(keepPitch: value)),
              ),
              SettingsSliderRow(
                title: tr('Pitch'),
                value: tempo.pitch,
                valueLabel: pitchLabel,
                min: -PlaybackTempo.maxPitch,
                max: PlaybackTempo.maxPitch,
                divisions: 24,
                onChanged: (value) =>
                    change(tempo.copyWith(pitch: value.roundToDouble())),
              ),
            ],
          ),
        MornyeActionButton(
          icon: CupertinoIcons.arrow_counterclockwise,
          label: tr('Reset'),
          onPressed: tempo.isNormal
              ? null
              : () => change(const PlaybackTempo()),
        ),
      ],
    );
  }
}

/// The speed and pitch on the player while either differs from normal, or
/// the song keeps its own, which a pin marks. A tap opens the controls.
class TempoBadge extends ConsumerWidget {
  const TempoBadge({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tempo = ref.watch(currentTempoProvider);
    final own = ref.watch(ownTempoProvider) != null;
    if (tempo.speed == 1 && tempo.pitch == 0 && !own) {
      return const SizedBox.shrink();
    }
    final color = Colors.white.withValues(alpha: 0.80);
    final text = [
      // A song kept at normal speed still names its speed.
      if (tempo.speed != 1 || tempo.pitch == 0) speedLabel(tempo.speed),
      if (tempo.pitch != 0) pitchLabel(tempo.pitch),
    ].join(' · ');
    return Semantics(
      button: true,
      label: [
        tr('Speed and pitch'),
        if (own) tr('Remembered for this song'),
        ?tempoSummary(tempo),
      ].join(', '),
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => showTempoSheet(context),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
          child: Align(
            alignment: Alignment.topCenter,
            widthFactor: 1,
            heightFactor: 1,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 4,
                children: [
                  LookIcon(CupertinoIcons.gauge, size: 13, color: color),
                  Text(
                    text,
                    maxLines: 1,
                    style: TextStyle(
                      fontFamily: nocFontFamily,
                      fontSize: 12,
                      height: 17 / 12,
                      fontWeight: FontWeight.w500,
                      color: color,
                    ),
                  ),
                  if (own) LookIcon(CupertinoIcons.pin, size: 11, color: color),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
