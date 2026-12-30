// From Mornye (lib/screens/settings/lyrics_settings_page.dart and
// lib/widgets/lyrics_size_setting.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune: built from its own
// rows, with its own places to find lyrics.

import 'dart:ui' show ImageFilter;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/tr.dart';
import '../../../third_party/mornye/lyrics/lyrics_ai_client.dart';
import '../../../third_party/mornye/lyrics/lyrics_ai_words.dart';
import '../../../third_party/mornye/lyrics/lyrics_output_offset_provider.dart';
import '../../../third_party/mornye/lyrics/lyrics_timing_setting.dart';
import '../../../third_party/mornye/lyrics/lyrics_translation_provider.dart';
import '../../../third_party/mornye/settings_rows.dart';
import '../../extensions/extension_controller.dart'
    show extensionChannelProvider;
import '../../lyrics/lyrics_providers.dart';
import '../../lyrics/lyrics_settings.dart';
import '../settings_controller.dart';
import '../settings_page_frame.dart';
import 'lyrics_ai_page.dart';
import 'lyrics_providers_page.dart';

/// How lyrics look and behave, where else they show, and where they are
/// found.
class LyricsPage extends ConsumerWidget {
  const LyricsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(lyricsSettingsProvider);
    final app = ref.watch(settingsProvider);
    final controller = ref.read(settingsProvider.notifier);
    final online = ref.watch(extensionChannelProvider).isSupported;
    final outputs = ref.watch(lyricsOutputOffsetsProvider);
    void set<T extends Object>(LyricsOption<T> option, T value) =>
        ref.read(lyricsSettingsProvider.notifier).set(option, value);

    /// [subtitle] with why an option is greyed, while it is.
    String needs(String subtitle, bool on, String setting) => [
      subtitle,
      if (!on) tr('Used only while {setting} is on.', {'setting': tr(setting)}),
    ].join('\n\n');

    SettingsSwitchItem lockScreenOption(
      LyricsOption<bool> option,
      String title,
      String subtitle,
    ) => SettingsSwitchItem(
      title: tr(title),
      subtitle: needs(
        tr(subtitle),
        settings.lockScreenLyrics,
        tr('Lyrics on lock screen'),
      ),
      value: settings.of(option),
      onChanged: settings.lockScreenLyrics
          ? (value) => set(option, value)
          : null,
    );

    bool shows(SettingsPart part) => SettingsPartScope.shows(context, part);
    return SettingsPageFrame(
      title: tr('Lyrics'),
      children: [
        SettingsSectionHeader(tr('Lyrics')),
        SettingsGroup(
          children: [
            if (shows(SettingsPart.reading)) ...[
              SettingsSliderRow(
                title: tr('Lyrics text size'),
                value: app.lyricsScale,
                valueLabel: _percent,
                min: SettingsController.minLyricsScale,
                max: SettingsController.maxLyricsScale,
                divisions: 16,
                trailing: SettingsResetButton(
                  onPressed: app.lyricsScale == 1
                      ? null
                      : () => controller.setLyricsScale(1),
                ),
                sample: _Sample(scale: app.lyricsScale),
                onChanged: controller.setLyricsScale,
              ),
              SettingsSliderRow(
                title: tr('Lyrics blur'),
                subtitle: tr(
                  'How much the lines around the current one soften',
                ),
                value: settings.lyricsBlur,
                valueLabel: (value) => value == 0 ? tr('Off') : _percent(value),
                min: 0,
                max: LyricsSettings.maxBlur,
                divisions: 6,
                trailing: SettingsResetButton(
                  onPressed: settings.lyricsBlur == 1
                      ? null
                      : () => set(LyricsSettings.blur, 1.0),
                ),
                sample: _Sample(
                  scale: app.lyricsScale,
                  blur: settings.lyricsBlur,
                ),
                onChanged: (value) => set(LyricsSettings.blur, value),
              ),
              SettingsRowLabel(
                label: tr('Lyrics timing'),
                child: const LyricsOffsetSetting(),
              ),
              SettingsSwitchItem(
                title: tr('Keep screen on while viewing lyrics'),
                subtitle: tr(
                  'Prevent screen timeout while lyrics are open, including when playback is paused.',
                ),
                value: app.keepScreenOnLyrics,
                onChanged: controller.setKeepScreenOnLyrics,
              ),
              SettingsSwitchItem(
                title: tr('Hide controls with lyrics'),
                subtitle: tr('After 5 seconds; a tap brings them back'),
                value: app.autoHideLyricsControls,
                onChanged: controller.setAutoHideLyricsControls,
              ),
              SettingsSwitchItem(
                title: tr('Lyrics on lock screen'),
                subtitle: tr(
                  'Show the line being sung in place of the song title while the phone is locked. Cars and watches show it too.',
                ),
                value: settings.lockScreenLyrics,
                onChanged: (value) => set(LyricsSettings.lockScreen, value),
              ),
              SettingsDimmed(
                enabled: settings.lockScreenLyrics,
                child: SettingsItem(
                  title: tr('Preferred lyrics'),
                  subtitle: needs(
                    _version(settings.lockScreenLyricsPreference),
                    settings.lockScreenLyrics,
                    tr('Lyrics on lock screen'),
                  ),
                  onTap: settings.lockScreenLyrics
                      ? () => _chooseVersion(context, ref)
                      : null,
                ),
              ),
              lockScreenOption(
                LyricsSettings.lockScreenKeepTitle,
                tr('Keep the song title'),
                tr("The line takes the artist's place instead"),
              ),
              lockScreenOption(
                LyricsSettings.lockScreenNotification,
                tr('Also in the notification'),
                tr(
                  'Show the line while the phone is unlocked too, and in Android Auto while its screen is off',
                ),
              ),
              lockScreenOption(
                LyricsSettings.lockScreenWidget,
                tr('Also in the widget'),
                tr('Show the line in the player widget on the home screen'),
              ),
              SettingsSwitchItem(
                title: tr('Lyric line in player'),
                subtitle: tr(
                  'Show the line being sung under the song title. Tap it to open the full lyrics.',
                ),
                value: settings.playerShowLyricSnippet,
                onChanged: (value) => set(LyricsSettings.playerLine, value),
              ),
              SettingsSwitchItem(
                title: tr('Translation in lyric line'),
                subtitle: needs(
                  tr(
                    'Show the translation instead of the original line when the song has one.',
                  ),
                  settings.playerShowLyricSnippet,
                  tr('Lyric line in player'),
                ),
                value: settings.playerLyricSnippetTranslation,
                onChanged: settings.playerShowLyricSnippet
                    ? (value) =>
                          set(LyricsSettings.playerLineTranslation, value)
                    : null,
              ),
            ],
            if (shows(SettingsPart.language)) ...[
              SettingsSwitchItem(
                title: tr('Romanize lyrics'),
                subtitle: tr(
                  'Show how Korean, Cyrillic, Hindi, Punjabi, Chinese and Japanese kana lyrics are sung, worked out on this device. AI translation can romanize the rest.',
                ),
                value: settings.lyricsRomanize,
                onChanged: (value) => set(LyricsSettings.romanize, value),
              ),
              SettingsSwitchItem(
                title: tr('Romanization as main line'),
                subtitle: tr(
                  'Show the romanized text in place of each line, with the original under it.',
                ),
                value: settings.lyricsRomanizedMainLine,
                onChanged: (value) =>
                    set(LyricsSettings.romanizedMainLine, value),
              ),
              const _AiTranslationRow(),
            ],
            if (shows(SettingsPart.sources)) ...[
              SettingsSwitchItem(
                title: tr('Embed Lyrics'),
                subtitle: tr(
                  'Save synced lyrics alongside your downloaded tracks',
                ),
                value: settings.embedLyrics,
                onChanged: (value) =>
                    set(LyricsSettings.saveWithDownloads, value),
              ),
              if (settings.embedLyrics)
                SettingsItem(
                  title: tr('Lyrics Mode'),
                  subtitle: tr(_modes[settings.lyricsMode]?.$2 ?? 'Both'),
                  onTap: () => _chooseMode(context, ref),
                ),
              const _ProvidersRow(),
              SettingsSwitchItem(
                title: tr('Best timing first'),
                subtitle: tr(
                  settings.lyricsPreferBestTiming
                      ? 'Word-synced lyrics beat synced lyrics, and synced beat plain text, from any enabled provider. May ask more providers per song.'
                      : 'Provider order only: the first provider with lyrics is used.',
                ),
                value: settings.lyricsPreferBestTiming,
                onChanged: (value) => set(LyricsSettings.bestTiming, value),
              ),
            ],
          ],
        ),
        if (outputs.isNotEmpty && shows(SettingsPart.reading)) ...[
          SettingsSectionHeader(tr('Lyrics timing per output')),
          SettingsGroup(
            children: [
              // The newest first.
              for (final entry in outputs.values.toList().reversed)
                LyricsOutputOffsetItem(entry: entry),
              if (settings.lyricsOffsetMs != 0) const LyricsOtherOutputsItem(),
            ],
          ),
        ],
        if (shows(SettingsPart.sources)) ...[
          const SizedBox(height: 12),
          SettingsSearchTarget(
            label: tr('Where lyrics come from'),
            child: SettingsInfoCard(
              title: tr('Where lyrics come from'),
              message: tr(
                online
                    ? 'First a file you imported, then an .lrc beside the track, then the audio file itself. When none of them has any, NocTune asks the lyrics providers on the internet and keeps what it finds.'
                    : 'First a file you imported, then an .lrc beside the track, then the audio file itself. Nothing is looked up online on this device.',
              ),
            ),
          ),
        ],
      ],
    );
  }

  static String _percent(double value) => '${(value * 100).round()}%';

  static String _version(LockScreenLyricsPreference version) =>
      tr(switch (version) {
        LockScreenLyricsPreference.original => 'Original',
        LockScreenLyricsPreference.romanization => 'Romanization',
        LockScreenLyricsPreference.translation => 'Translation',
      });

  static const _modes = {
    'embed': (
      CupertinoIcons.music_note,
      'Embed in file',
      'Lyrics stored inside FLAC metadata',
    ),
    'external': (
      CupertinoIcons.doc_text,
      'External .lrc file',
      'Separate .lrc file for players like Samsung Music',
    ),
    'both': (
      CupertinoIcons.music_note_list,
      'Both',
      'Embed and save .lrc file',
    ),
  };

  Future<void> _chooseVersion(BuildContext context, WidgetRef ref) async {
    final chosen = await showSettingsChoices(
      context,
      title: tr('Preferred lyrics'),
      selected: ref.read(lyricsSettingsProvider).lockScreenLyricsPreference,
      choices: [
        for (final (version, icon) in const [
          (LockScreenLyricsPreference.original, CupertinoIcons.quote_bubble),
          (LockScreenLyricsPreference.romanization, CupertinoIcons.mic),
          (LockScreenLyricsPreference.translation, CupertinoIcons.globe),
        ])
          (
            value: version,
            icon: icon,
            title: _version(version),
            subtitle: null,
          ),
      ],
    );
    if (chosen == null) return;
    ref
        .read(lyricsSettingsProvider.notifier)
        .set(LyricsSettings.lockScreenVersion, chosen.name);
  }

  Future<void> _chooseMode(BuildContext context, WidgetRef ref) async {
    final chosen = await showSettingsChoices(
      context,
      title: tr('Lyrics Mode'),
      selected: ref.read(lyricsSettingsProvider).lyricsMode,
      choices: [
        for (final MapEntry(key: mode, value: (icon, title, subtitle))
            in _modes.entries)
          (value: mode, icon: icon, title: tr(title), subtitle: tr(subtitle)),
      ],
    );
    if (chosen == null) return;
    ref
        .read(lyricsSettingsProvider.notifier)
        .set(LyricsSettings.saveMode, chosen);
  }
}

class _AiTranslationRow extends ConsumerWidget implements SettingsLabelled {
  const _AiTranslationRow();

  @override
  String get title => tr('AI Translation');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(lyricsSettingsProvider);
    final provider = LyricsAiProvider.fromId(settings.lyricsAiProvider);
    final key = ref.watch(lyricsAiKeyProvider(provider.id)).value ?? '';
    return SettingsItem(
      title: tr('AI Translation'),
      subtitle: lyricsAiReady(settings, key)
          ? lyricsAiProviderName(provider)
          : tr('Not set up'),
      onTap: () => openSettingsPage(context, const LyricsAiPage()),
    );
  }
}

class _ProvidersRow extends ConsumerWidget implements SettingsLabelled {
  const _ProvidersRow();

  @override
  String get title => tr('Lyrics Provider Priority');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asked = ref
        .watch(lyricsProvidersInOrderProvider)
        .where((provider) => provider.enabled);
    return SettingsItem(
      title: tr('Lyrics Provider Priority'),
      subtitle: asked.isEmpty
          ? tr('No providers enabled')
          : asked.map((provider) => provider.name).join(' > '),
      onTap: () => openSettingsPage(context, const LyricsProvidersPage()),
    );
  }
}

/// Lines of lyrics as the settings have them: at the size chosen, or with the
/// line after the one being sung out of focus by [blur].
class _Sample extends StatelessWidget {
  const _Sample({required this.scale, this.blur});

  final double scale;
  final double? blur;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.headlineSmall?.copyWith(
      fontSize: 24 * scale,
      height: 1.25,
    );
    final line = tr('Follow every line of your favorite song');
    final sigma = (blur ?? 0) * 2.4;
    return ExcludeSemantics(
      // The slider is the control for this text.
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(line, style: style),
            if (blur != null)
              ImageFiltered(
                enabled: sigma > 0,
                imageFilter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
                child: Text(
                  line,
                  style: style?.copyWith(
                    color: theme.colorScheme.onSurface.withValues(alpha: 0.5),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
