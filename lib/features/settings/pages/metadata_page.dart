// From Mornye (lib/screens/settings/metadata_settings_page.dart and
// metadata_separator_settings_page.dart), https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune: the providers have
// one order for everything they do.

import 'package:flutter/cupertino.dart' show CupertinoIcons, CupertinoTextField;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/kept_options.dart';
import '../../../core/tags/tag_editor.dart';
import '../../../core/tr.dart';
import '../../../third_party/mornye/action_button.dart';
import '../../../third_party/mornye/download_names.dart';
import '../../../third_party/mornye/glass_sheet.dart';
import '../../../third_party/mornye/settings_rows.dart';
import '../../../third_party/spotiflac/mornye_theme.dart';
import '../../extensions/download_options.dart';
import '../../extensions/extension_priority_page.dart';
import '../settings_page_frame.dart';
import 'kept_rows.dart';

/// What is written into downloads.
class MetadataPage extends ConsumerWidget {
  const MetadataPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final options = ref.watch(keptOptionsProvider);
    final set = ref.read(keptOptionsProvider.notifier).set;
    final embed = options.of(DownloadOptions.embed);
    final leftOut = namesIn(options.of(DownloadOptions.leftOutTags));
    final tags = [
      (TagField.comment, tr('Comment')),
      (TagField.genre, tr('Genre')),
      (TagField.composer, tr('Composer')),
      (TagField.label, tr('Label')),
      (TagField.copyright, tr('Copyright')),
      (TagField.isrc, tr('ISRC')),
      (TagField.upc, tr('UPC / Barcode')),
    ];
    // A search for a row that isn't there now leads to the switch it needs.
    final hidden = [
      if (!embed) ...[
        tr('Artist Tag Mode'),
        tr('Metadata separators'),
        tr('Embedded Cover Size'),
        tr('ReplayGain'),
        for (final (_, title) in tags) title,
      ],
    ];
    return SettingsPageFrame(
      title: tr('Metadata'),
      children: [
        SettingsSectionHeader(tr('Download')),
        SettingsGroup(
          children: [
            hidden.fold<Widget>(
              KeptSwitchItem(
                option: DownloadOptions.embed,
                title: tr('Embed Metadata'),
                subtitle: embed
                    ? tr(
                        'Write metadata, cover art, and embedded lyrics to '
                        'files',
                      )
                    : tr('Disabled: skip all metadata embedding'),
              ),
              (child, label) =>
                  SettingsSearchTarget(label: label, child: child),
            ),
            SettingsReveal(
              visible: embed,
              child: KeptChoiceItem(
                option: DownloadOptions.artistTags,
                title: tr('Artist Tag Mode'),
                choices: [
                  (
                    value: 'joined',
                    icon: CupertinoIcons.text_alignleft,
                    title: tr('Single joined value'),
                    subtitle: tr(
                      'Write one ARTIST value like "Artist A, Artist B" for '
                      'maximum player compatibility.',
                    ),
                  ),
                  (
                    value: 'split',
                    icon: CupertinoIcons.music_note_list,
                    title: tr('Split tags for FLAC'),
                    subtitle: tr(
                      'Write one artist tag per artist for FLAC; MP3 and M4A '
                      'stay joined.',
                    ),
                  ),
                  (
                    value: 'primary',
                    icon: CupertinoIcons.person,
                    title: tr('Primary artist only'),
                    subtitle: tr(
                      'Write only the first artist, like "Artist A", to '
                      'Artist and Album Artist in every format, so players '
                      'list one artist.',
                    ),
                  ),
                ],
              ),
            ),
            SettingsReveal(
              visible: embed,
              child: SettingsItem(
                title: tr('Metadata separators'),
                onTap: () =>
                    openSettingsPage(context, const MetadataSeparatorsPage()),
              ),
            ),
            SettingsReveal(
              visible: embed,
              child: KeptChoiceItem(
                option: DownloadOptions.coverSize,
                title: tr('Embedded Cover Size'),
                choices: coverSizeChoices(),
              ),
            ),
            SettingsReveal(
              visible: embed,
              child: KeptSwitchItem(
                option: DownloadOptions.replayGain,
                title: tr('ReplayGain'),
                subtitle: options.of(DownloadOptions.replayGain)
                    ? tr('Scan loudness and embed ReplayGain tags (EBU R128)')
                    : tr('Disabled: no loudness normalization tags'),
              ),
            ),
          ],
        ),
        SettingsReveal(
          visible: embed,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SettingsSectionHeader(tr('Tags to include in new downloads')),
              SettingsGroup(
                children: [
                  for (final (tag, title) in tags)
                    SettingsSwitchItem(
                      title: title,
                      value: !leftOut.contains(tag.name),
                      onChanged: (on) => set(
                        DownloadOptions.leftOutTags,
                        (on
                                ? leftOut.difference({tag.name})
                                : {...leftOut, tag.name})
                            .join(','),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
        SettingsSectionHeader(tr('Providers')),
        SettingsGroup(
          children: [
            SettingsItem(
              title: tr('Metadata Provider Priority'),
              subtitle: tr('Drag to set search and metadata source order'),
              onTap: () =>
                  openSettingsPage(context, const ExtensionPriorityPage()),
            ),
          ],
        ),
        SettingsSectionHeader(tr('Duplicates')),
        SettingsGroup(
          children: [
            KeptSwitchItem(
              option: DownloadOptions.skipKnown,
              title: tr('Skip Duplicate Downloads'),
              subtitle: !options.of(DownloadOptions.skipKnown)
                  ? tr('All songs will be downloaded regardless of history')
                  : options.of(DownloadOptions.keepQualities)
                  ? tr('Existing files at the selected quality will be skipped')
                  : tr('Already-downloaded songs will be skipped'),
            ),
            KeptSwitchItem(
              option: DownloadOptions.keepQualities,
              title: tr('Allow different quality versions'),
              subtitle: tr(
                'Keep every quality version; add its measured quality to the '
                'filename only when the name is already used',
              ),
            ),
          ],
        ),
      ],
    );
  }
}

const _presets = ['', ', ', '; ', ' / '];

List<String> _presetLabels() => [
  tr('Keep source formatting'),
  tr('Comma (,)'),
  tr('Semicolon (;)'),
  tr('Slash (/)'),
];

/// What stands between the names in one tag.
class MetadataSeparatorsPage extends ConsumerWidget {
  const MetadataSeparatorsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final options = ref.watch(keptOptionsProvider);
    return SettingsPageFrame(
      title: tr('Metadata separators'),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 4, 24, 16),
          // In the page's own type scale, which starts below it.
          child: Builder(
            builder: (context) => Text(
              tr(
                'Choose how comma- or semicolon-separated values are joined '
                'in future downloads. Custom artist separators use a joined '
                'tag; Primary artist only still applies. Names containing & '
                'or / are preserved.',
              ),
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
        SettingsGroup(
          children: [
            for (final (option, label) in [
              (DownloadOptions.artistSeparator, tr('Artist')),
              (DownloadOptions.albumArtistSeparator, tr('Album artist')),
              (DownloadOptions.composerSeparator, tr('Composer')),
              (DownloadOptions.genreSeparator, tr('Genre')),
            ])
              SettingsItem(
                title: label,
                subtitle: options.of(option).isEmpty
                    ? tr('Keep source formatting')
                    : joinNames('$label A, $label B', options.of(option)),
                onTap: () async {
                  final chosen = await _askSeparator(
                    context,
                    label: label,
                    current: options.of(option),
                  );
                  if (chosen != null) {
                    ref.read(keptOptionsProvider.notifier).set(option, chosen);
                  }
                },
              ),
          ],
        ),
      ],
    );
  }
}

Future<String?> _askSeparator(
  BuildContext context, {
  required String label,
  required String current,
}) {
  final theme = Theme.of(context);
  return showMornyeGlassSheet<String>(
    context,
    builder: (context) => Theme(
      data: theme,
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: MornyeSheetFrame(
          title: label,
          child: _SeparatorPicker(label: label, current: current),
        ),
      ),
    ),
  );
}

class _SeparatorPicker extends StatefulWidget {
  const _SeparatorPicker({required this.label, required this.current});

  final String label, current;

  @override
  State<_SeparatorPicker> createState() => _SeparatorPickerState();
}

class _SeparatorPickerState extends State<_SeparatorPicker> {
  /// Null for one that is typed.
  late String? _selected = _presets.contains(widget.current)
      ? widget.current
      : null;
  late final _custom = TextEditingController(
    text: _selected == null ? widget.current : '',
  );

  @override
  void dispose() {
    _custom.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final separator = _selected ?? _custom.text;
    final valid =
        _selected != null ||
        (separator.isNotEmpty && validSeparator(separator) == separator);
    return SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SettingsGroup(
            children: [
              for (final (index, label) in [
                ..._presetLabels(),
                tr('Custom separator'),
              ].indexed)
                SettingsChoiceItem(
                  title: label,
                  selected: _selected == _presets.elementAtOrNull(index),
                  onTap: () => setState(
                    () => _selected = _presets.elementAtOrNull(index),
                  ),
                ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_selected == null) ...[
                  CupertinoTextField(
                    controller: _custom,
                    maxLength: 16,
                    autofocus: widget.current.isEmpty,
                    placeholder: tr('Custom separator'),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: MornyeTheme.controlFill(context),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    style: theme.textTheme.bodyLarge,
                    onChanged: (_) => setState(() {}),
                  ),
                  if (!valid && separator.isNotEmpty)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(
                        start: 4,
                        top: 6,
                      ),
                      child: Text(
                        tr(
                          'Use 1–16 characters without line breaks or control '
                          'characters.',
                        ),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.error,
                        ),
                      ),
                    ),
                  const SizedBox(height: 16),
                ],
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainer,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(tr('Preview'), style: theme.textTheme.labelLarge),
                        const SizedBox(height: 8),
                        Text(
                          joinNames(
                            '${widget.label} A, ${widget.label} B',
                            valid ? separator : '',
                          ),
                          style: theme.textTheme.bodyMedium,
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 24),
                MornyeActionButton(
                  icon: CupertinoIcons.check_mark,
                  label: tr('Save'),
                  onPressed: valid
                      ? () => Navigator.pop(context, separator)
                      : null,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
