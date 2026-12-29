// From Mornye (lib/widgets/automix_settings.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune:
// built from NocTune's settings rows and choice sheet.

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

import '../../../third_party/mornye/automix_options.dart';
import '../../../third_party/mornye/settings_rows.dart';
import '../../playback/playback_options.dart';
import '../../playback/tempo_sheet.dart';

String autoMixEffectName(AutoMixEffect effect) => switch (effect) {
  AutoMixEffect.auto => 'Auto',
  AutoMixEffect.crossfade => 'Crossfade',
  AutoMixEffect.muffled => 'Muffled',
  AutoMixEffect.echo => 'Echo',
  AutoMixEffect.pitch => 'Pitch',
  AutoMixEffect.custom => 'Custom',
};

IconData _effectIcon(AutoMixEffect effect) => switch (effect) {
  AutoMixEffect.auto => CupertinoIcons.sparkles,
  AutoMixEffect.crossfade => CupertinoIcons.arrow_right_arrow_left,
  AutoMixEffect.muffled => CupertinoIcons.waveform,
  AutoMixEffect.echo => CupertinoIcons.dot_radiowaves_left_right,
  AutoMixEffect.pitch => CupertinoIcons.music_note,
  AutoMixEffect.custom => CupertinoIcons.slider_horizontal_3,
};

(String, String) _matching(AutoMixMatching matching) => switch (matching) {
  AutoMixMatching.standard => ('Standard', 'Only songs with a clear beat'),
  AutoMixMatching.more => ('More often', 'Also songs with a less clear beat'),
  AutoMixMatching.most => (
    'Most often',
    'As many songs as possible. A mix can sometimes sound off.',
  ),
};

/// How songs are blended, as rows of a settings group.
List<Widget> autoMixRows(
  BuildContext context,
  PlaybackOptions options,
  void Function(PlaybackOptions Function(PlaybackOptions options)) change,
) {
  final mix = options.mix;
  void changeMix(AutoMixOptions mix) =>
      change((options) => options.copyWith(mix: mix));
  final custom = mix.effect == AutoMixEffect.custom;
  return [
    SettingsSwitchItem(
      title: 'Play albums straight through',
      subtitle:
          'The next song of the same album follows without a mix, as on the '
          'album.',
      value: options.albumsStraight,
      onChanged: (value) =>
          change((options) => options.copyWith(albumsStraight: value)),
    ),
    SettingsSwitchItem(
      title: 'Automatic duration',
      value: mix.durationSeconds == 0,
      onChanged: (value) =>
          changeMix(mix.copyWith(durationSeconds: value ? 0 : 5)),
    ),
    if (mix.durationSeconds != 0)
      SettingsSliderRow(
        title: 'Mix duration',
        value: mix.durationSeconds.toDouble(),
        valueLabel: (value) => '${value.round()} s',
        min: 3,
        max: 60,
        divisions: 57,
        onChanged: (value) =>
            changeMix(mix.copyWith(durationSeconds: value.round())),
      ),
    // A Crossfade never mixes on the beat.
    if (mix.effect != AutoMixEffect.crossfade)
      SettingsItem(
        title: 'Beat matching',
        subtitle: _matching(mix.matching).$1,
        onTap: () async {
          final chosen = await showSettingsChoices<AutoMixMatching>(
            context,
            title: 'Beat matching',
            selected: mix.matching,
            choices: [
              for (final matching in AutoMixMatching.values)
                (
                  value: matching,
                  icon: CupertinoIcons.metronome,
                  title: _matching(matching).$1,
                  subtitle: _matching(matching).$2,
                ),
            ],
          );
          if (chosen != null) changeMix(mix.copyWith(matching: chosen));
        },
      ),
    SettingsItem(
      title: 'Transition effect',
      subtitle: autoMixEffectName(mix.effect),
      onTap: () async {
        final chosen = await showSettingsChoices<AutoMixEffect>(
          context,
          title: 'Transition effect',
          selected: mix.effect,
          choices: [
            for (final effect in AutoMixEffect.values)
              (
                value: effect,
                icon: _effectIcon(effect),
                title: autoMixEffectName(effect),
                subtitle: null,
              ),
          ],
        );
        if (chosen != null) changeMix(mix.copyWith(effect: chosen));
      },
    ),
    if (custom || mix.effect == AutoMixEffect.pitch)
      SettingsSliderRow(
        title: 'Pitch (semitones)',
        value: mix.pitchSemitones,
        valueLabel: pitchLabel,
        min: -6,
        max: 6,
        divisions: 24,
        onChanged: (value) =>
            changeMix(mix.copyWith(pitchSemitones: (value * 2).round() / 2)),
      ),
    if (custom) ...[
      SettingsSliderRow(
        title: 'Speed',
        value: mix.speed,
        valueLabel: speedLabel,
        min: 0.8,
        max: 1.2,
        divisions: 40,
        onChanged: (value) =>
            changeMix(mix.copyWith(speed: (value * 100).round() / 100)),
      ),
      SettingsSwitchItem(
        title: 'Echo',
        value: mix.echo,
        onChanged: (value) => changeMix(mix.copyWith(echo: value)),
      ),
      SettingsSwitchItem(
        title: 'Muffled filter',
        value: mix.lowPass,
        onChanged: (value) => changeMix(mix.copyWith(lowPass: value)),
      ),
    ],
  ];
}
