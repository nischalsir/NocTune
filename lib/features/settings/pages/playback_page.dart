import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../third_party/mornye/headphone_resume.dart';
import '../../../third_party/mornye/settings_rows.dart';
import '../../audio_output/audio_output_controller.dart';
import '../../audio_output/audio_output_settings.dart';
import '../../equalizer/equalizer_controller.dart';
import '../../equalizer/equalizer_screen.dart';
import '../../playback/audio_capabilities.dart';
import '../../playback/gain_sheet.dart';
import '../../playback/playback_options.dart';
import '../../playback/tempo_sheet.dart';
import '../../playback/volume_leveller.dart';
import '../settings_controller.dart';
import '../settings_page_frame.dart';
import 'auto_mix_rows.dart';
import 'autoplay_rows.dart';
import 'statistics_page.dart';

/// The decibels and the loudness songs are then brought to.
String _preampLabel(double db) {
  final whole = db.round();
  final target = VolumeLeveller.referenceLoudness.round() + whole;
  return '${whole > 0 ? '+' : ''}$whole dB ($target LUFS)';
}

/// How music sounds, how the player looks, and what is kept of it.
class PlaybackPage extends ConsumerWidget {
  const PlaybackPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final controller = ref.read(settingsProvider.notifier);
    final output = ref.watch(audioOutputProvider);
    final outputController = ref.read(audioOutputProvider.notifier);
    final options = ref.watch(playbackOptionsProvider);
    final change = ref.read(playbackOptionsProvider.notifier).change;
    final android = defaultTargetPlatform == TargetPlatform.android;
    return SettingsPageFrame(
      title: 'Playback',
      children: [
        const SettingsSectionHeader('Sound'),
        SettingsGroup(
          children: [
            SettingsItem(
              title: 'Equaliser',
              subtitle: ref.watch(equalizerProvider).summary,
              onTap: () => openSettingsPage(context, const EqualizerScreen()),
            ),
            if (android) ...[
              SettingsSegmentedRow(
                title: 'Decoder',
                subtitle:
                    "System uses Android's decoders. FFmpeg decodes inside "
                    'NocTune with headroom, so loud files are not clipped.',
                labels: const ['System', 'FFmpeg'],
                selectedIndex: output.decoder.index,
                onChanged: (index) =>
                    outputController.setDecoder(AudioDecoder.values[index]),
              ),
              SettingsSegmentedRow(
                title: 'Output sample rate',
                subtitle:
                    'Android may convert again for your speaker or '
                    'headphones. With FFmpeg, any rate but Original gives up '
                    'its headroom.',
                labels: const ['Original', '48k', '96k', '192k'],
                selectedIndex: AudioOutputSettings.rates.indexOf(
                  output.outputRateHz,
                ),
                onChanged: (index) => outputController.setOutputRate(
                  AudioOutputSettings.rates[index],
                ),
              ),
            ],
            SettingsItem(
              title: 'Speed and pitch',
              subtitle:
                  tempoSummary(ref.watch(currentTempoProvider)) ??
                  'Play songs faster or slower, or in another key',
              onTap: () => showTempoSheet(context),
            ),
            SettingsItem(
              title: 'Dolby Atmos',
              subtitle: switch (ref.watch(deviceDecodesAtmosProvider).value) {
                true => 'Supported. Atmos tracks are labelled in the player.',
                false => 'Not supported by this device.',
                null => 'Checking what this device can decode…',
              },
            ),
          ],
        ),
        const SettingsSectionHeader('Volume'),
        SettingsGroup(
          children: [
            SettingsItem(
              title: 'Gain',
              subtitle: switch (ref.watch(currentGainProvider)) {
                0 => 'Play quiet songs louder, or loud ones quieter',
                final gain => gainLabel(gain),
              },
              onTap: () => showGainSheet(context),
            ),
            SettingsSwitchItem(
              title: 'Volume levelling',
              subtitle:
                  'Plays every song at a similar loudness, from its '
                  'ReplayGain tags. A song without them is measured once, '
                  'while it plays or is next. Your files stay as they are.',
              value: options.levelVolume,
              onChanged: (value) =>
                  change((options) => options.copyWith(levelVolume: value)),
            ),
            if (options.levelVolume) ...[
              SettingsSegmentedRow(
                title: 'Gain mode',
                subtitle:
                    'Album keeps the differences between the songs of an '
                    'album, where its files have album gain.',
                labels: const ['Track', 'Album'],
                selectedIndex: options.levelByAlbum ? 1 : 0,
                onChanged: (index) => change(
                  (options) => options.copyWith(levelByAlbum: index == 1),
                ),
              ),
              SettingsSliderRow(
                title: 'Pre-amp',
                value: options.levelPreampDb,
                valueLabel: _preampLabel,
                min: PlaybackOptions.minLevelPreamp,
                max: PlaybackOptions.maxLevelPreamp,
                divisions: 21,
                description: options.levelBoost
                    ? 'Lower values play quieter.'
                    : 'Lower values play quieter. Levelling only turns songs '
                          'down, so it never clips.',
                onChanged: (value) => change(
                  (options) =>
                      options.copyWith(levelPreampDb: value.roundToDouble()),
                ),
              ),
              if (android)
                SettingsSwitchItem(
                  title: 'Turn quiet songs up',
                  subtitle: 'Raise quiet songs too. Their peaks may clip.',
                  value: options.levelBoost,
                  onChanged: (value) =>
                      change((options) => options.copyWith(levelBoost: value)),
                ),
            ],
          ],
        ),
        const SettingsSectionHeader('Up next'),
        SettingsGroup(
          children: [
            SettingsSwitchItem(
              title: 'Autoplay from your library',
              subtitle:
                  'Continue with related songs from your library when the '
                  'queue ends',
              value: options.autoplay,
              onChanged: (value) =>
                  change((options) => options.copyWith(autoplay: value)),
            ),
            if (android)
              SettingsSwitchItem(
                title: 'AutoMix',
                subtitle:
                    'Blend one song on this phone into the next, on the beat '
                    'where the beats match, else with a crossfade',
                value: options.autoMix,
                onChanged: (value) =>
                    change((options) => options.copyWith(autoMix: value)),
              ),
            SettingsSwitchItem(
              title: 'No duplicates in queue',
              subtitle: 'A song added again moves instead of playing twice',
              value: options.noDuplicates,
              onChanged: (value) =>
                  change((options) => options.copyWith(noDuplicates: value)),
            ),
            SettingsSwitchItem(
              title: 'Lock queue',
              subtitle: 'Songs cannot be dragged or swiped out of the queue',
              value: options.queueLocked,
              onChanged: (value) =>
                  change((options) => options.copyWith(queueLocked: value)),
            ),
          ],
        ),
        const SettingsSectionHeader('Autoplay learning'),
        const AutoplayLearningRows(),
        if (android && options.autoMix) ...[
          const SettingsSectionHeader('Mix transitions'),
          SettingsGroup(children: autoMixRows(context, options, change)),
        ],
        if (android) ...[
          const SettingsSectionHeader('Headphones'),
          SettingsGroup(
            children: [
              SettingsSegmentedRow(
                title: 'Play when headphones or a car connect',
                subtitle: switch (options.headphoneResume) {
                  HeadphoneResume.off =>
                    'Connecting headphones or a car does not start playback.',
                  HeadphoneResume.reconnect =>
                    'Resume if they connect again within 30 minutes. Songs '
                        'you paused stay paused.',
                  HeadphoneResume.always =>
                    'Play when headphones or a car connect, pause when they '
                        'go',
                },
                labels: const ['Off', 'Reconnect', 'Always'],
                selectedIndex: options.headphoneResume.index,
                onChanged: (index) => change(
                  (options) => options.copyWith(
                    headphoneResume: HeadphoneResume.values[index],
                  ),
                ),
              ),
            ],
          ),
        ],
        const SettingsSectionHeader('Player'),
        SettingsGroup(
          children: [
            SettingsSwitchItem(
              title: 'Full screen cover',
              subtitle: 'The cover fills the top of the player',
              value: settings.fullScreenCover,
              onChanged: controller.setFullScreenCover,
            ),
            SettingsSwitchItem(
              title: 'Wave seek bar',
              subtitle: 'Moves like a wave while music plays',
              value: settings.waveSeekBar,
              onChanged: controller.setWaveSeekBar,
            ),
            if (android)
              SettingsSwitchItem(
                title: 'Stop when cleared from recents',
                subtitle:
                    'Swiping NocTune out of the recent apps ends the music '
                    'too. Off, a song that is playing goes on.',
                value: settings.stopWhenCleared,
                onChanged: controller.setStopWhenCleared,
              ),
          ],
        ),
        const SettingsSectionHeader('Listening'),
        SettingsGroup(
          children: [
            SettingsItem(
              title: 'Listening statistics',
              subtitle: 'What you play most, by week, month and year',
              onTap: () => openSettingsPage(context, const StatisticsPage()),
            ),
          ],
        ),
      ],
    );
  }
}
