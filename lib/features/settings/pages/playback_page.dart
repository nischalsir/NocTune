// From Mornye (lib/screens/settings/playback_settings_page.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune:
// built from NocTune's settings, with its decoder, output rate and wave seek
// bar beside them; what NocTune's player has no use for is left out.

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'kept_rows.dart';
import '../../playback/player_host.dart';
import '../../../core/theme/app_look.dart';
import '../../../core/app_log.dart';
import '../../../core/tr.dart';
import '../../../third_party/mornye/headphone_resume.dart';
import '../../../third_party/mornye/settings_rows.dart';
import '../../../third_party/mornye/spatial_audio.dart';
import '../../../third_party/mornye/track_artwork_folder.dart';
import '../../audio_output/audio_output_controller.dart';
import '../../audio_output/audio_output_settings.dart';
import '../../equalizer/equalizer_controller.dart';
import '../../equalizer/equalizer_screen.dart';
import '../../playback/audio_capabilities.dart';
import '../../playback/gain_sheet.dart';
import '../../playback/playback_options.dart';
import '../../playback/system_volume.dart';
import '../../playback/tempo_sheet.dart';
import '../../playback/volume_leveller.dart';
import '../settings_actions.dart';
import '../settings_controller.dart';
import '../settings_page_frame.dart';
import 'autoplay_rows.dart';
import 'scrobbling_rows.dart';
import 'statistics_page.dart';

/// The decibels and the loudness songs are then brought to.
String _preampLabel(double db) {
  final whole = db.round();
  final target = VolumeLeveller.referenceLoudness.round() + whole;
  return tr('{gain} dB (target {target} LUFS)', {
    'gain': whole > 0 ? '+$whole' : whole,
    'target': target,
  });
}

String _percent(double value) => '${(value * 100).round()}%';

/// How music sounds, what plays next, and how the player looks.
class PlaybackPage extends ConsumerWidget {
  const PlaybackPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final android = defaultTargetPlatform == TargetPlatform.android;
    final outside = ref.watch(
      playbackOptionsProvider.select((options) => options.externalPlayer),
    );
    bool shows(SettingsPart part) => SettingsPartScope.shows(context, part);
    return SettingsPageFrame(
      title: tr('Playback'),
      children: [
        if (android && shows(SettingsPart.controls)) ...[
          SettingsSectionHeader(tr('Player')),
          const _PlayerRows(),
        ],
        if (outside)
          SettingsInfoCard(
            icon: CupertinoIcons.info,
            message: tr(
              'Songs on this phone open in another music app. Songs from the '
              'internet, and songs only NocTune can open, still play here. '
              'Choose Built-in player to bring its settings back.',
            ),
          )
        else ...[
          if (shows(SettingsPart.sound)) ...[
            SettingsSectionHeader(tr('Volume and transitions')),
            _VolumeRows(android: android),
          ],
          if (shows(SettingsPart.upNext)) ...[
            SettingsSectionHeader(tr('Autoplay from your Library')),
            const AutoplayRows(),
            SettingsSectionHeader(tr('Queue')),
            const _QueueRows(),
          ],
          if (android && shows(SettingsPart.controls)) ...[
            SettingsSectionHeader(tr('Automatic playback')),
            const _AutomaticRows(),
          ],
          if (shows(SettingsPart.player)) ...[
            SettingsSectionHeader(tr('Cover art')),
            const _CoverRows(),
            SettingsSectionHeader(tr('Your own artwork')),
            const _OwnArtworkRows(),
          ],
          if (shows(SettingsPart.accounts)) const ScrobblingRows(),
          if (shows(SettingsPart.output)) ...[
            SettingsSectionHeader(tr('Audio output')),
            _OutputRows(android: android),
          ],
          if (shows(SettingsPart.accounts)) ...[
            SettingsSectionHeader(tr('Listening statistics')),
            SettingsGroup(
              children: [
                SettingsItem(
                  title: tr('Listening statistics'),
                  subtitle: tr('What you play most, by week, month and year'),
                  onTap: () =>
                      openSettingsPage(context, const StatisticsPage()),
                ),
              ],
            ),
          ],
        ],
      ],
    );
  }
}

class _PlayerRows extends ConsumerWidget {
  const _PlayerRows();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final outside = ref.watch(
      playbackOptionsProvider.select((options) => options.externalPlayer),
    );
    void choose(bool outside) => ref
        .read(playbackOptionsProvider.notifier)
        .change((options) => options.copyWith(externalPlayer: outside));
    return SettingsGroup(
      children: [
        SettingsChoiceItem(
          title: tr('External player'),
          subtitle: tr('Open tracks in another music app on your device'),
          selected: outside,
          onTap: () => choose(true),
        ),
        SettingsChoiceItem(
          title: tr('Built-in player'),
          subtitle: tr('Play your music right inside NocTune'),
          selected: !outside,
          onTap: () => choose(false),
        ),
      ],
    );
  }
}

class _VolumeRows extends ConsumerWidget {
  const _VolumeRows({required this.android});

  final bool android;

  Future<void> _setFine(BuildContext context, WidgetRef ref, bool on) async {
    if (!on &&
        (ref.read(fineVolumeProvider) ?? 100) < 100 &&
        !await confirmSetting(
          context,
          title: tr('Turn the volume up?'),
          message: [
            tr(
              'Turning this off restores app volume to 100%. Your system '
              'volume stays at its current level.',
            ),
          ],
          confirm: tr('Continue'),
          destructive: false,
        )) {
      return;
    }
    await ref.read(fineVolumeProvider.notifier).set(on ? 100 : null);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final controller = ref.read(settingsProvider.notifier);
    final options = ref.watch(playbackOptionsProvider);
    final change = ref.read(playbackOptionsProvider.notifier).change;
    return SettingsGroup(
      children: [
        SettingsItem(
          title: tr('Equalizer'),
          subtitle: ref.watch(equalizerProvider).summary,
          onTap: () => openSettingsPage(context, const EqualizerScreen()),
        ),
        SettingsItem(
          title: tr('Speed and pitch'),
          subtitle:
              tempoSummary(ref.watch(currentTempoProvider)) ??
              tr('Play songs faster or slower, or in another key'),
          onTap: () => showTempoSheet(context),
        ),
        SettingsItem(
          title: tr('Gain'),
          subtitle: switch (ref.watch(currentGainProvider)) {
            0 => tr('Play quiet songs louder, or loud ones quieter'),
            final gain => gainLabel(gain),
          },
          onTap: () => showGainSheet(context),
        ),
        SettingsSwitchItem(
          title: tr('Volume normalization'),
          subtitle: tr('Play every song at a similar loudness'),
          value: options.levelVolume,
          onChanged: (value) =>
              change((options) => options.copyWith(levelVolume: value)),
        ),
        SettingsReveal(
          visible: options.levelVolume,
          child: SettingsSegmentedRow(
            title: tr('Gain mode'),
            labels: [tr('Track'), tr('Album')],
            selectedIndex: options.levelByAlbum ? 1 : 0,
            onChanged: (index) =>
                change((options) => options.copyWith(levelByAlbum: index == 1)),
          ),
        ),
        SettingsReveal(
          visible: options.levelVolume,
          child: SettingsSliderRow(
            title: tr('Pre-amp'),
            value: options.levelPreampDb,
            valueLabel: _preampLabel,
            min: PlaybackOptions.minLevelPreamp,
            max: PlaybackOptions.maxLevelPreamp,
            divisions: 21,
            description: options.levelBoost
                ? tr('Lower values play quieter.')
                : tr(
                    'Lower values play quieter. Normalization only turns tracks '
                    'down, so it never clips.',
                  ),
            onChanged: (value) => change(
              (options) =>
                  options.copyWith(levelPreampDb: value.roundToDouble()),
            ),
          ),
        ),
        if (android) ...[
          SettingsReveal(
            visible: options.levelVolume,
            child: SettingsSwitchItem(
              title: tr('Turn quiet songs up'),
              subtitle: tr(
                'Songs mastered quieter than the target are raised too. Their '
                'loudest moments may sound squeezed or clip.',
              ),
              value: options.levelBoost,
              onChanged: (value) =>
                  change((options) => options.copyWith(levelBoost: value)),
            ),
          ),
          SettingsSwitchItem(
            title: tr('Fine player volume'),
            subtitle: tr(
              'Adjust app volume in 1% steps. Your phone buttons still control '
              'system volume.',
            ),
            value: ref.watch(fineVolumeProvider) != null,
            onChanged: (value) => _setFine(context, ref, value),
          ),
          SettingsSwitchItem(
            title: tr('Confirm loud volume'),
            subtitle: tr(
              'Ask before the volume bar goes above the level you choose. '
              'Volume buttons are not affected.',
            ),
            value: settings.confirmLoudVolume,
            onChanged: controller.setConfirmLoudVolume,
          ),
          SettingsReveal(
            visible: settings.confirmLoudVolume,
            child: SettingsSegmentedRow(
              title: tr('Ask above'),
              labels: [
                for (final level in AppSettings.loudVolumeLevels) '$level%',
              ],
              selectedIndex: AppSettings.loudVolumeLevels.indexOf(
                settings.loudVolumeLevel,
              ),
              onChanged: (index) => controller.setLoudVolumeLevel(
                AppSettings.loudVolumeLevels[index],
              ),
            ),
          ),
          SettingsSwitchItem(
            title: tr('Music haptics'),
            subtitle: tr(
              'Vibrate along with the beat of downloaded and local songs',
            ),
            value: options.musicHaptics,
            onChanged: (value) =>
                change((options) => options.copyWith(musicHaptics: value)),
          ),
          SettingsReveal(
            visible: options.musicHaptics,
            child: SettingsSliderRow(
              title: tr('Sensitivity'),
              value: options.hapticsSensitivity,
              valueLabel: _percent,
              min: 0,
              max: 1,
              divisions: 20,
              onChanged: (value) => change(
                (options) => options.copyWith(hapticsSensitivity: value),
              ),
            ),
          ),
          SettingsReveal(
            visible: options.musicHaptics,
            child: SettingsSliderRow(
              title: tr('Strength'),
              value: options.hapticsStrength,
              valueLabel: _percent,
              min: 0,
              max: 1,
              divisions: 20,
              onChanged: (value) =>
                  change((options) => options.copyWith(hapticsStrength: value)),
            ),
          ),
        ],
      ],
    );
  }
}

class _QueueRows extends ConsumerWidget {
  const _QueueRows();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final options = ref.watch(playbackOptionsProvider);
    final change = ref.read(playbackOptionsProvider.notifier).change;
    return SettingsGroup(
      children: [
        SettingsSwitchItem(
          title: tr('No duplicates in queue'),
          subtitle: tr(
            'Adding a song that is already coming up moves it instead of '
            'queueing it twice. The playing song and songs already played '
            'stay where they are.',
          ),
          value: options.noDuplicates,
          onChanged: (value) =>
              change((options) => options.copyWith(noDuplicates: value)),
        ),
        SettingsSwitchItem(
          title: tr('Lock queue'),
          subtitle: tr(
            'Stops songs in the queue from being dragged or swiped away. '
            'Adding songs still works. The queue has the same switch.',
          ),
          value: options.queueLocked,
          onChanged: (value) =>
              change((options) => options.copyWith(queueLocked: value)),
        ),
      ],
    );
  }
}

class _AutomaticRows extends ConsumerWidget {
  const _AutomaticRows();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final options = ref.watch(playbackOptionsProvider);
    final change = ref.read(playbackOptionsProvider.notifier).change;
    return SettingsGroup(
      children: [
        SettingsSwitchItem(
          title: tr('Pause when muted'),
          subtitle: tr(
            'Pause at zero media volume and resume when raised. Manual '
            'pauses stay paused. Standard audio output only.',
          ),
          value: options.pauseOnMute,
          onChanged: (value) =>
              change((options) => options.copyWith(pauseOnMute: value)),
        ),
        SettingsSegmentedRow(
          title: tr('Play when headphones or a car connect'),
          subtitle: switch (options.headphoneResume) {
            HeadphoneResume.off => tr(
              'Connecting headphones or a car does not start playback.',
            ),
            HeadphoneResume.reconnect => tr(
              'If headphones, a car or another Bluetooth device disconnect '
              'while music plays, playback resumes when one connects again '
              'within 30 minutes. Songs you paused stay paused. Built-in '
              'player only.',
            ),
            HeadphoneResume.always => tr(
              'Resume the current song when wired or Bluetooth headphones, '
              'or a car over Bluetooth, connect. Disconnecting pauses '
              'playback. Built-in player only.',
            ),
          },
          labels: [tr('Off'), tr('Reconnect'), tr('Always')],
          selectedIndex: options.headphoneResume.index,
          onChanged: (index) => change(
            (options) => options.copyWith(
              headphoneResume: HeadphoneResume.values[index],
            ),
          ),
        ),
        SettingsSwitchItem(
          title: tr('Shuffle Library when nothing is queued'),
          subtitle: tr(
            'When a car, headphones or the system asks to play and there is '
            'no queue to resume, play your Library shuffled. When off, '
            'nothing plays. Voice requests still play. Built-in player '
            'only.',
          ),
          value: options.shuffleWhenEmpty,
          onChanged: (value) =>
              change((options) => options.copyWith(shuffleWhenEmpty: value)),
        ),
        SettingsSwitchItem(
          title: tr('Stop when cleared from recent apps'),
          subtitle: tr(
            'Clearing NocTune from recent apps stops playback and removes the '
            'player notification, whether a song is playing or paused. When '
            'off, music keeps playing. Built-in player only.',
          ),
          value: ref.watch(settingsProvider.select((s) => s.stopWhenCleared)),
          onChanged: ref.read(settingsProvider.notifier).setStopWhenCleared,
        ),
      ],
    );
  }
}

class _CoverRows extends ConsumerWidget {
  const _CoverRows();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final controller = ref.read(settingsProvider.notifier);
    final full = settings.fullScreenCover;
    return SettingsGroup(
      children: [
        SettingsChoiceItem(
          title: tr('Card'),
          subtitle: tr('Artwork as a card above the controls'),
          selected: !full,
          onTap: () => controller.setFullScreenCover(false),
        ),
        SettingsChoiceItem(
          title: tr('Full screen'),
          subtitle: tr(
            'Artwork fills the top of the player and fades into a blur.',
          ),
          selected: full,
          onTap: () => controller.setFullScreenCover(true),
        ),
        SettingsDimmed(
          enabled: !full,
          child: SettingsSliderRow(
            title: tr('Cover size'),
            value: settings.coverSize,
            valueLabel: _percent,
            min: AppSettings.minCoverSize,
            max: 1,
            divisions: 10,
            lowLabel: tr('Smaller'),
            highLabel: tr('Larger'),
            description: tr(
              'How large the card cover is in the player. Interface size '
              'does not change it.',
            ),
            onChanged: controller.setCoverSize,
          ),
        ),
        SettingsDimmed(
          enabled: full,
          child: SettingsSegmentedRow(
            title: tr('Cover fade'),
            subtitle: tr('How far up the full screen cover the blur reaches'),
            labels: [for (final fade in CoverFade.values) fade.label],
            selectedIndex: settings.coverFade.index,
            onChanged: (index) =>
                controller.setCoverFade(CoverFade.values[index]),
          ),
        ),
        SettingsDimmed(
          enabled: full,
          child: SettingsSwitchItem(
            title: tr('Whole cover'),
            subtitle: tr(
              'Keep the sides of a full screen cover. It then ends above '
              'the title',
            ),
            value: settings.wholeCover,
            onChanged: controller.setWholeCover,
          ),
        ),
        SettingsSwitchItem(
          title: tr('Moving background'),
          subtitle: tr(
            'Colours from the cover drift slowly behind the player, lyrics '
            'and queue. They stand still while music is paused.',
          ),
          value: settings.movingBackground,
          onChanged: controller.setMovingBackground,
        ),
        SettingsSwitchItem(
          title: tr('Automatic fullscreen lyrics'),
          subtitle: tr(
            'Hide player controls after 5 seconds while lyrics are open. Turn '
            'off to keep controls visible while idle',
          ),
          value: settings.autoHideLyricsControls,
          onChanged: controller.setAutoHideLyricsControls,
        ),
        // The Material player always has its wave, and layouts of its own.
        if (context.isMaterialLook) ...[
          KeptSwitchItem(
            title: tr('Compact player'),
            subtitle: tr(
              'When lyrics are left alone, shrink the player to a slim bar so '
              'the lyrics get more room. A tap brings the full player back',
            ),
            option: compactPlayerOption,
          ),
          KeptSwitchItem(
            title: tr('Album art beside lyrics'),
            subtitle: tr(
              'On its side, the player shows the cover instead of song '
              'details',
            ),
            option: landscapeLyricsArtworkOption,
          ),
        ] else
          SettingsSwitchItem(
            title: tr('Wave seek bar'),
            subtitle: tr('Moves like a wave while music plays'),
            value: settings.waveSeekBar,
            onChanged: controller.setWaveSeekBar,
          ),
      ],
    );
  }
}

/// Covers from the listener's own files.
class _OwnArtworkRows extends StatelessWidget {
  const _OwnArtworkRows();

  Future<void> _pick(BuildContext context) async {
    try {
      final picked = defaultTargetPlatform == TargetPlatform.android
          ? await TrackArtworkFolder.pick()
          : switch (await FilePicker.getDirectoryPath()) {
              final path? => (path: path, name: path),
              null => null,
            };
      if (picked != null) await TrackArtworkFolder.instance.select(picked);
    } on PlatformException catch (error) {
      AppLog.instance.warning('TrackArtwork', 'Folder picker: $error');
      if (context.mounted) {
        showSettingsMessage(context, tr("The folder can't be opened."));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final artwork = TrackArtworkFolder.instance;
    return ListenableBuilder(
      listenable: artwork,
      builder: (context, _) => SettingsGroup(
        children: [
          SettingsItem(
            title: tr('Track artwork folder'),
            subtitle: [
              ?artwork.folder?.name,
              tr(
                'Match the song filename to a JPG, PNG, GIF or WebP. Use '
                'Artist/Album subfolders for songs with the same name.',
              ),
            ].join('\n'),
            onTap: () => _pick(context),
          ),
          SettingsReveal(
            visible: artwork.enabled,
            child: SettingsItem(
              title: tr('Refresh track artwork'),
              onTap: artwork.refresh,
            ),
          ),
          SettingsReveal(
            visible: artwork.enabled,
            child: SettingsItem(
              title: tr('Stop using this artwork folder'),
              onTap: () => artwork.select(null),
            ),
          ),
        ],
      ),
    );
  }
}

class _OutputRows extends ConsumerWidget {
  const _OutputRows({required this.android});

  final bool android;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final output = ref.watch(audioOutputProvider);
    final controller = ref.read(audioOutputProvider.notifier);
    final options = ref.watch(playbackOptionsProvider);
    final change = ref.read(playbackOptionsProvider.notifier).change;
    final spatial = options.spatialAudio
        ? ref.watch(spatialAudioStatusProvider).value
        : null;
    return SettingsGroup(
      children: [
        if (android) ...[
          SettingsSegmentedRow(
            title: tr('Decoder'),
            subtitle: tr(
              "System uses Android's decoders. FFmpeg decodes inside "
              'NocTune with headroom, so loud files are not clipped.',
            ),
            labels: [tr('System'), tr('FFmpeg')],
            selectedIndex: output.decoder.index,
            onChanged: (index) =>
                controller.setDecoder(AudioDecoder.values[index]),
          ),
          SettingsSegmentedRow(
            title: tr('Output sample rate'),
            subtitle: tr(
              'Android may convert again for your speaker or headphones. '
              'With FFmpeg, any rate but Original gives up its headroom.',
            ),
            labels: [tr('Original'), '48k', '96k', '192k'],
            selectedIndex: AudioOutputSettings.rates.indexOf(
              output.outputRateHz,
            ),
            onChanged: (index) =>
                controller.setOutputRate(AudioOutputSettings.rates[index]),
          ),
          SettingsSwitchItem(
            title: tr('Skip silence'),
            subtitle: tr(
              'Jumps over silent parts of songs. While on, songs are decoded '
              'at 16-bit.',
            ),
            value: options.skipSilence,
            onChanged: (value) =>
                change((options) => options.copyWith(skipSilence: value)),
          ),
          SettingsSwitchItem(
            title: tr('Spatial audio'),
            subtitle: [
              tr(
                'Lets the system spatialize songs on headphones and speakers '
                'that support it. Off plays every song without it.',
              ),
              ?spatial?.label,
            ].join('\n\n'),
            value: options.spatialAudio,
            onChanged: (value) =>
                change((options) => options.copyWith(spatialAudio: value)),
          ),
        ],
        SettingsItem(
          title: tr('Dolby Atmos'),
          subtitle: switch (ref.watch(deviceDecodesAtmosProvider).value) {
            true => tr('Supported. Atmos tracks are labelled in the player.'),
            false => tr('Not supported by this device.'),
            null => tr('Checking what this device can decode…'),
          },
        ),
      ],
    );
  }
}
