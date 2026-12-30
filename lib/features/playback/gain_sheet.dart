// From Mornye (lib/widgets/playback_gain_sheet.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune:
// built from NocTune's settings rows and for songs only.

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/tr.dart';
import '../../third_party/mornye/action_button.dart';
import '../../third_party/mornye/glass_sheet.dart';
import '../../third_party/mornye/settings_rows.dart';
import 'playback_mapping.dart';
import 'playback_options.dart';

/// [db] with its sign and unit, such as `+6 dB` or `−3 dB`, a real minus
/// sign.
String gainLabel(double db) {
  final whole = db.round();
  return '${whole > 0
      ? '+'
      : whole < 0
      ? '−'
      : ''}${whole.abs()} dB';
}

/// The volume the playing song keeps for itself, if it does.
final ownGainProvider = Provider<double?>((ref) {
  final id = ref.watch(currentMediaItemProvider).value?.id;
  return ref.watch(songGainsProvider)[id];
});

/// How much louder or quieter what is playing is made.
final currentGainProvider = Provider<double>(
  (ref) =>
      ref.watch(ownGainProvider) ??
      ref.watch(playbackOptionsProvider.select((options) => options.gainDb)),
);

Future<void> showGainSheet(BuildContext context) {
  final theme = Theme.of(context);
  return showMornyeGlassSheet<void>(
    context,
    builder: (_) => Theme(
      data: theme,
      child: MornyeSheetFrame(
        title: tr('Volume'),
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(16, 8, 16, 16),
          child: _GainControls(),
        ),
      ),
    ),
  );
}

/// The gain of every song, or of the playing one while it keeps its own.
class _GainControls extends ConsumerWidget {
  const _GainControls();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final gain = ref.watch(currentGainProvider);
    final own = ref.watch(ownGainProvider) != null;
    final item = ref.watch(currentMediaItemProvider).value;
    // Where a song from the internet is changes, so it can't be known again.
    final canRemember = item?.extras?[kTrackIdExtra] != null;
    final android = defaultTargetPlatform == TargetPlatform.android;

    void change(double db) => own
        ? ref.read(songGainsProvider.notifier).set(item!.id, db)
        : ref
              .read(playbackOptionsProvider.notifier)
              .change((options) => options.copyWith(gainDb: db));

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
                subtitle: tr('Off uses the same volume for every song'),
                value: own,
                onChanged: (value) => ref
                    .read(songGainsProvider.notifier)
                    .set(item!.id, value ? gain : null),
              ),
            ],
          ),
        SettingsGroup(
          margin: EdgeInsets.zero,
          children: [
            SettingsSliderRow(
              title: tr('Gain'),
              value: gain,
              valueLabel: gainLabel,
              min: -PlaybackOptions.maxGain,
              // Only Android can turn a song up past its own level.
              max: android ? PlaybackOptions.maxGain : 0,
              divisions: android ? 24 : 12,
              description: android
                  ? tr(
                      'Above 0 dB, the loudest moments may sound squeezed or '
                      'clip.',
                    )
                  : tr('On this device the gain can only make songs quieter.'),
              onChanged: (value) => change(value.roundToDouble()),
            ),
          ],
        ),
        MornyeActionButton(
          icon: CupertinoIcons.arrow_counterclockwise,
          label: tr('Reset'),
          onPressed: gain == 0 ? null : () => change(0),
        ),
      ],
    );
  }
}
