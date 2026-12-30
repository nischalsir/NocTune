// From Mornye (lib/screens/settings/download_settings_page.dart,
// download_settings_page_widgets.dart and
// download_fallback_extensions_page.dart), https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune: it keeps the
// choices NocTune's own downloader can follow.

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/audio_format.dart';
import '../../../core/kept_options.dart';
import '../../../core/tr.dart';
import '../../../third_party/mornye/settings_rows.dart';
import '../../extensions/download_format_picker.dart';
import '../../extensions/download_options.dart';
import '../../extensions/extension_controller.dart';
import '../../extensions/extension_models.dart';
import '../../home/home_shelves.dart';
import '../../search/search_screen.dart';
import '../settings_actions.dart';
import '../settings_page_frame.dart';
import 'kept_rows.dart';

/// Where songs are downloaded from, how good, and what happens to them then.
class DownloadPage extends ConsumerWidget {
  const DownloadPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final options = ref.watch(keptOptionsProvider);
    final set = ref.read(keptOptionsProvider.notifier).set;
    final extensions = ref.watch(extensionControllerProvider);
    final services = extensions.enabledDownloadExtensions;
    final service = downloadServiceOf(extensions, options);
    final qualities = service?.qualityOptions ?? const [];
    final quality = service == null
        ? null
        : downloadQualityOf(service, options);
    final ask = options.of(DownloadOptions.ask) || qualities.isEmpty;
    final convert = options.of(DownloadOptions.convert);
    final flac = options.of(DownloadOptions.convertTo) == 'flac';
    final dither = options.of(DownloadOptions.dither);

    return SettingsPageFrame(
      title: tr('Download'),
      children: [
        SettingsSectionHeader(tr('Service')),
        SettingsGroup(
          children: [
            if (services.isEmpty)
              SettingsItem(title: tr('No extensions with download provider'))
            else
              _Chips(
                chips: [
                  for (final extension in services)
                    (
                      icon: CupertinoIcons.square_grid_2x2,
                      label: extension.displayName,
                      selected: extension.id == service?.id,
                      onTap: () => set(DownloadOptions.service, extension.id),
                    ),
                ],
              ),
          ],
        ),
        SettingsSectionHeader(tr('Audio Quality')),
        SettingsGroup(
          children: [
            SettingsDimmed(
              enabled: qualities.isNotEmpty,
              child: SettingsSwitchItem(
                title: tr('Ask Before Download'),
                subtitle: services.isEmpty
                    ? tr('No extensions with download provider')
                    : qualities.isEmpty
                    ? tr(
                        'Select a provider with quality options to enable '
                        'this option',
                      )
                    : tr('Show quality picker for each download'),
                value: ask,
                onChanged: (value) => set(DownloadOptions.ask, value),
              ),
            ),
            for (final option in qualities)
              SettingsReveal(
                visible: !ask,
                child: SettingsChoiceItem(
                  title: tr(option.label),
                  subtitle: option.description.isEmpty
                      ? null
                      : tr(option.description),
                  selected: option.id == quality?.id,
                  onTap: () => set(DownloadOptions.quality, option.id),
                ),
              ),
            _Finds(
              labels: [
                if (!convert) tr('Output format'),
                if (!convert || !flac) ...[
                  tr('Maximum bit depth'),
                  tr('Maximum sample rate'),
                  tr('Smart Dither'),
                ],
                if (!convert || !flac || !dither) tr('Smart Dither type'),
                if (!convert || flac) tr('Output quality'),
              ],
              child: SettingsSwitchItem(
                title: tr('Auto-convert after download'),
                subtitle: tr(
                  'Convert completed downloads or limit FLAC bit depth and '
                  'sample rate. The original is replaced only after '
                  'conversion succeeds.',
                ),
                value: convert,
                onChanged: (value) => set(DownloadOptions.convert, value),
              ),
            ),
            SettingsReveal(
              visible: convert,
              child: KeptChoiceItem(
                option: DownloadOptions.convertTo,
                title: tr('Output format'),
                choices: [
                  (
                    value: 'aac',
                    icon: CupertinoIcons.square_stack,
                    title: tr('AAC (M4A)'),
                    subtitle: tr('Efficient AAC audio in an M4A container'),
                  ),
                  (
                    value: 'flac',
                    icon: CupertinoIcons.music_note,
                    title: tr('FLAC'),
                    subtitle: tr(
                      'Lossless FLAC with quality limits. Lower bit depths '
                      'and sample rates are preserved.',
                    ),
                  ),
                ],
              ),
            ),
            SettingsReveal(
              visible: convert && flac,
              child: KeptChoiceItem(
                option: DownloadOptions.maxBits,
                title: tr('Maximum bit depth'),
                choices: [
                  for (final bits in const [0, 16, 24])
                    (
                      value: bits,
                      icon: Icons.high_quality_outlined,
                      title: bits == 0 ? tr('Original') : '$bits-bit',
                      subtitle: null,
                    ),
                ],
              ),
            ),
            SettingsReveal(
              visible: convert && flac,
              child: KeptChoiceItem(
                option: DownloadOptions.maxRate,
                title: tr('Maximum sample rate'),
                choices: [
                  for (final rate in const [0, 48000, 96000])
                    (
                      value: rate,
                      icon: CupertinoIcons.waveform,
                      title: rate == 0 ? tr('Original') : sampleRateLabel(rate),
                      subtitle: null,
                    ),
                ],
              ),
            ),
            SettingsReveal(
              visible: convert && flac,
              child: SettingsSwitchItem(
                title: tr('Smart Dither'),
                subtitle: tr(
                  'Automatically applies dither only when lowering bit depth.',
                ),
                value: dither,
                onChanged: (value) => set(DownloadOptions.dither, value),
              ),
            ),
            SettingsReveal(
              visible: convert && flac && dither,
              child: SettingsSegmentedRow(
                title: tr('Smart Dither type'),
                labels: [tr('TPDF'), tr('TPDF HP')],
                selectedIndex: options.of(DownloadOptions.ditherHigh) ? 1 : 0,
                onChanged: (index) =>
                    set(DownloadOptions.ditherHigh, index == 1),
                footer: options.of(DownloadOptions.ditherHigh)
                    ? tr(
                        'Smart Dither adds high-pass TPDF, which moves the '
                        'added noise to high frequencies where it is harder '
                        'to hear.',
                      )
                    : tr(
                        'Smart Dither adds plain TPDF, which spreads the '
                        'added noise evenly across all frequencies.',
                      ),
              ),
            ),
            SettingsReveal(
              visible: convert && !flac,
              child: KeptChoiceItem(
                option: DownloadOptions.convertBitrate,
                title: tr('Output quality'),
                choices: [
                  for (final kbps in const [128, 160, 192, 256, 320])
                    (
                      value: kbps,
                      icon: CupertinoIcons.gauge,
                      title: '$kbps kbps',
                      subtitle: null,
                    ),
                ],
              ),
            ),
          ],
        ),
        SettingsSectionHeader(tr('Performance')),
        SettingsGroup(
          children: [
            KeptChoiceItem(
              option: DownloadOptions.wifiOnly,
              title: tr('Download Network'),
              choices: [
                (
                  value: false,
                  icon: CupertinoIcons.antenna_radiowaves_left_right,
                  title: tr('WiFi + Mobile Data'),
                  subtitle: tr('Use WiFi or mobile data'),
                ),
                (
                  value: true,
                  icon: CupertinoIcons.wifi,
                  title: tr('WiFi Only'),
                  subtitle: tr('Downloads pause when on mobile data'),
                ),
              ],
            ),
            KeptChoiceItem(
              option: DownloadOptions.atOnce,
              title: tr('Concurrent downloads'),
              choices: [
                for (final (index, icon) in const [
                  Icons.looks_one_outlined,
                  Icons.looks_two_outlined,
                  Icons.looks_3_outlined,
                ].indexed)
                  (
                    value: index + 1,
                    icon: icon,
                    title: index == 0
                        ? tr('1 track at a time')
                        : tr('Up to {count} tracks at once', {
                            'count': index + 1,
                          }),
                    subtitle: null,
                  ),
              ],
            ),
            KeptSwitchItem(
              option: DownloadOptions.background,
              title: tr('Native download worker'),
              subtitle: tr(
                'Android background service for extension downloads',
              ),
            ),
          ],
        ),
        SettingsSectionHeader(tr('Search Source')),
        SettingsGroup(
          children: [
            _SearchProvider(extensions: extensions.enabledSearchExtensions),
            _Chips(
              title: tr('Default Search Tab'),
              subtitle: tr(
                'Choose which tab opens first for new search results.',
              ),
              chips: [
                for (final (tab, icon) in const [
                  (SearchCategory.all, CupertinoIcons.square_grid_2x2),
                  (SearchCategory.songs, CupertinoIcons.music_note),
                  (SearchCategory.artists, CupertinoIcons.person),
                  (SearchCategory.albums, CupertinoIcons.square_stack),
                  (SearchCategory.playlists, CupertinoIcons.text_badge_plus),
                ])
                  (
                    icon: icon,
                    label: tr(tab.label),
                    selected: options.of(DownloadOptions.searchTab) == tab.name,
                    onTap: () => set(DownloadOptions.searchTab, tab.name),
                  ),
              ],
            ),
            KeptSwitchItem(
              option: DownloadOptions.fallback,
              title: tr('Auto Fallback'),
              subtitle: tr('Try other services if download fails'),
            ),
            SettingsItem(
              title: tr('Fallback Extensions'),
              subtitle: [
                tr('Choose which extensions can be used as fallback'),
                if (!options.of(DownloadOptions.fallback))
                  tr('Used only while Auto Fallback is on.'),
              ].join('\n\n'),
              onTap: () =>
                  openSettingsPage(context, const DownloadFallbackPage()),
            ),
          ],
        ),
        SettingsSectionHeader(tr('Download')),
        SettingsGroup(
          children: [
            KeptSwitchItem(
              option: DownloadOptions.exportFailed,
              title: tr('Auto-export failed downloads'),
              subtitle: tr('Save failed downloads to TXT file automatically'),
            ),
          ],
        ),
      ],
    );
  }
}

/// [child], also found by a search for [labels]: rows it brings that are not
/// there now.
class _Finds extends StatelessWidget {
  const _Finds({required this.labels, required this.child});

  final List<String> labels;
  final Widget child;

  @override
  Widget build(BuildContext context) => labels.fold(
    child,
    (child, label) => SettingsSearchTarget(label: label, child: child),
  );
}

class _SearchProvider extends ConsumerWidget {
  const _SearchProvider({required this.extensions});

  final List<InstalledExtension> extensions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final saved = ref.watch(selectedSearchProviderIdProvider);
    final chosen = extensions.where((it) => it.id == saved).firstOrNull;
    final first = extensions
        .where(
          (it) =>
              it.id == automaticSearchSource(extensions, onlineSupported: true),
        )
        .firstOrNull;
    final provider = ref.read(selectedSearchProviderIdProvider.notifier);
    return _Chips(
      title: tr('Primary Provider'),
      subtitle: chosen != null
          ? tr('Using extension: {extensionName}', {
              'extensionName': chosen.displayName,
            })
          : [
              tr('Service used for searching by track or album name'),
              if (extensions.isEmpty) tr('No extensions with custom search'),
            ].join('\n\n'),
      lit: chosen != null,
      chips: [
        (
          icon: CupertinoIcons.wand_stars,
          label: first == null
              ? tr('Auto')
              : '${tr('Auto')} (${first.displayName})',
          selected: chosen == null,
          onTap: provider.selectAutomatic,
        ),
        for (final extension in extensions)
          (
            icon: CupertinoIcons.square_grid_2x2,
            label: extension.displayName,
            selected: extension.id == chosen?.id,
            onTap: () => provider.select(extension.id),
          ),
      ],
    );
  }
}

typedef _Chip = ({
  IconData icon,
  String label,
  bool selected,
  VoidCallback onTap,
});

/// A row with its choices beside each other.
class _Chips extends StatelessWidget {
  const _Chips({
    this.title,
    this.subtitle,
    this.lit = false,
    required this.chips,
  });

  final String? title, subtitle;

  /// Whether [subtitle] names a choice that isn't the usual one.
  final bool lit;
  final List<_Chip> chips;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final row = Padding(
      padding: EdgeInsets.all(title == null ? 12 : 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title case final title?) ...[
            Text(
              title,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              subtitle!,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: lit
                    ? theme.colorScheme.primary
                    : theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
          ],
          SettingsChoiceGrid(
            children: [
              for (final chip in chips)
                SettingsChoiceChip(
                  icon: chip.icon,
                  label: chip.label,
                  selected: chip.selected,
                  onTap: chip.onTap,
                  stacked: title == null,
                ),
            ],
          ),
        ],
      ),
    );
    return title == null
        ? row
        : SettingsSearchTarget(label: title!, child: row);
  }
}

/// Which extensions are asked when a download fails.
class DownloadFallbackPage extends ConsumerStatefulWidget {
  const DownloadFallbackPage({super.key});

  @override
  ConsumerState<DownloadFallbackPage> createState() =>
      _DownloadFallbackPageState();
}

class _DownloadFallbackPageState extends ConsumerState<DownloadFallbackPage> {
  late final _extensions = ref
      .read(extensionControllerProvider)
      .enabledDownloadExtensions;
  late Set<String> _saved = namesIn(
    ref.read(keptOptionsProvider).of(DownloadOptions.noFallback),
  );
  late Set<String> _off = _saved;

  void _save(BuildContext context) {
    ref
        .read(keptOptionsProvider.notifier)
        .set(DownloadOptions.noFallback, _off.join(','));
    setState(() => _saved = _off);
    showSettingsMessage(context, tr('Provider priority saved'));
  }

  @override
  Widget build(BuildContext context) {
    final changed = !setEquals(_off, _saved);
    Widget note(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
      // In the page's own type scale, which starts below it.
      child: Builder(
        builder: (context) => Text(
          text,
          style: Theme.of(context).textTheme.bodyMedium
              ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      ),
    );
    return PopScope(
      canPop: !changed,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final navigator = Navigator.of(context);
        final discard = await confirmSetting(
          context,
          title: tr('Discard Changes?'),
          message: [tr('You have unsaved changes that will be lost.')],
          confirm: tr('Discard'),
        );
        if (discard && mounted) navigator.pop();
      },
      child: SettingsPageFrame(
        title: tr('Fallback Extensions'),
        actions: [
          if (changed)
            Builder(
              builder: (context) => HomeRoundButton(
                CupertinoIcons.check_mark,
                label: tr('Save'),
                onTap: () => _save(context),
                blurBackdrop: true,
              ),
            ),
        ],
        children: [
          note(
            tr(
              'Choose which installed download extensions can be used during '
              'automatic fallback.',
            ),
          ),
          SettingsGroup(
            children: [
              if (_extensions.isEmpty)
                SettingsItem(title: tr('No extensions with download provider')),
              for (final extension in _extensions)
                SettingsSwitchItem(
                  title: extension.displayName,
                  subtitle: extension.id,
                  value: !_off.contains(extension.id),
                  onChanged: (on) => setState(() {
                    _off = on
                        ? _off.difference({extension.id})
                        : {..._off, extension.id};
                  }),
                ),
            ],
          ),
          if (_extensions.isNotEmpty)
            note(
              tr(
                'Only enabled extensions with download-provider capability '
                'are listed here.',
              ),
            ),
        ],
      ),
    );
  }
}
