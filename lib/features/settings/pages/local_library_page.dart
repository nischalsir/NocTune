// From Mornye (lib/screens/settings/library_settings_page.dart and
// library_settings_page_widgets.dart), https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune: its library, its
// scanner and its shared rows; no connections over the network.

import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart'
    show CupertinoActivityIndicator, CupertinoIcons;
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:path/path.dart' as p;

import '../../../app/providers.dart';
import '../../../core/kept_options.dart';
import '../../../core/theme/mornye_text_theme.dart';
import '../../../core/tr.dart';
import '../../../data/models/track.dart';
import '../../../data/repositories/library_repository.dart';
import '../../../third_party/mornye/glass_sheet.dart';
import '../../../third_party/mornye/material/look_icon.dart';
import '../../../third_party/mornye/settings_rows.dart';
import '../../../third_party/mornye/switch.dart';
import '../../extensions/extension_controller.dart';
import '../../extensions/extension_models.dart';
import '../../extensions/metadata_sources.dart';
import '../../library/artwork_finder.dart';
import '../../library/duplicates_screen.dart';
import '../../library/library_folders.dart';
import '../../library/library_options.dart';
import '../../library/library_view.dart';
import '../../library/re_enrich.dart';
import '../../library/scan/scan_banner.dart';
import '../../library/scan/scan_controller.dart';
import '../settings_actions.dart';
import '../settings_controller.dart';
import '../settings_page_frame.dart';

/// What the library holds, how it looks, and how it is kept up to date.
class LocalLibraryPage extends ConsumerWidget {
  const LocalLibraryPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final options = ref.watch(keptOptionsProvider);
    final keep = ref.read(keptOptionsProvider.notifier);
    final scan = ref.watch(scanControllerProvider);
    final scanner = ref.read(scanControllerProvider.notifier);
    final running = scan is ScanRunning ? scan : null;
    final busy = running != null;
    final autoScan = ref.watch(settingsProvider.select((s) => s.autoScan));
    final artwork = ref.watch(artworkFinderProvider);
    final count = ref.watch(libraryStatsProvider).value?.trackCount ?? 0;
    final songs = ref.watch(allTracksProvider).value ?? const <Track>[];
    // Online sources are extensions, which only Android runs.
    final android = defaultTargetPlatform == TargetPlatform.android;

    final start = options.of(LibraryOptions.startSection);
    final quality = options.named(LibraryOptions.quality, QualityLabel.values);
    final time = options.named(LibraryOptions.albumTime, AlbumTrackTime.values);
    final grouping = ref.watch(artistGroupingProvider);
    final details = options.of(LibraryOptions.tapOpensDetails);

    Future<void> choose<T extends Object>(
      String title,
      T selected,
      List<SettingsChoice<T>> choices,
      void Function(T value) onChosen,
    ) async {
      final chosen = await showSettingsChoices<T>(
        context,
        title: title,
        selected: selected,
        choices: choices,
      );
      if (chosen != null) onChosen(chosen);
    }

    return SettingsPageFrame(
      title: tr('Local Library'),
      children: [
        // A place of Settings has a picture of its own.
        if (SettingsPartScope.maybeOf(context) == null)
          _HeroCard(
            count: count,
            scan: running,
            lastScannedAt: scanner.lastScanAt,
          ),
        SettingsGroup(
          children: [
            SettingsItem(
              title: tr('Default view'),
              subtitle: _startLabel(start),
              onTap: () => choose(tr('Default view'), start, [
                (
                  value: '',
                  icon: CupertinoIcons.square_stack_3d_up,
                  title: _startLabel(''),
                  subtitle: null,
                ),
                (
                  value: LibraryOptions.lastUsed,
                  icon: CupertinoIcons.clock,
                  title: _startLabel(LibraryOptions.lastUsed),
                  subtitle: null,
                ),
                for (final section in LibrarySection.values)
                  if (android || section != LibrarySection.downloads)
                    (
                      value: section.name,
                      icon: section.icon,
                      title: _startLabel(section.name),
                      subtitle: null,
                    ),
              ], (value) => keep.set(LibraryOptions.startSection, value)),
            ),
            SettingsItem(
              title: tr('Audio quality'),
              subtitle: quality.label,
              onTap: () => choose(tr('Audio quality'), quality, [
                for (final (label, icon) in const [
                  (QualityLabel.bitrate, CupertinoIcons.gauge),
                  (QualityLabel.bitDepth, CupertinoIcons.waveform),
                  (QualityLabel.bitDepthRate, Icons.show_chart),
                  (
                    QualityLabel.bitDepthBitrate,
                    CupertinoIcons.slider_horizontal_3,
                  ),
                  (QualityLabel.format, CupertinoIcons.music_note),
                  (QualityLabel.simple, Icons.high_quality_outlined),
                ])
                  (
                    value: label,
                    icon: icon,
                    title: label.label,
                    subtitle: label == QualityLabel.simple
                        ? tr("Lossless, Hi-Res or the format's name")
                        : null,
                  ),
              ], (value) => keep.set(LibraryOptions.quality, value.name)),
            ),
            SettingsSwitchItem(
              title: tr('Show file format in albums'),
              value: options.of(LibraryOptions.albumFormat),
              onChanged: (on) => keep.set(LibraryOptions.albumFormat, on),
            ),
            SettingsSegmentedRow(
              title: tr('Track duration in albums'),
              labels: ['3:46', '03:46', tr('Off')],
              selectedIndex: time.index,
              onChanged: (index) => keep.set(
                LibraryOptions.albumTime,
                AlbumTrackTime.values[index].name,
              ),
            ),
            SettingsItem(
              title: tr('Artist grouping'),
              subtitle: _groupingLabel(grouping),
              onTap: () => choose(
                tr('Artist grouping'),
                grouping,
                [
                  for (final (value, icon) in const [
                    (ArtistGrouping.album, CupertinoIcons.square_stack),
                    (ArtistGrouping.track, CupertinoIcons.person),
                    (ArtistGrouping.all, Icons.groups_outlined),
                  ])
                    (
                      value: value,
                      icon: icon,
                      title: _groupingLabel(value),
                      subtitle: null,
                    ),
                ],
                (value) => keep.set(LibraryOptions.artistGrouping, value.name),
              ),
            ),
            if (android)
              SettingsSwitchItem(
                title: tr('Find artist pictures'),
                subtitle: tr(
                  'Look up a picture for each artist in your Library by name, '
                  'through your extensions, as you browse. Only an artist '
                  'with exactly the same name counts, so another artist with '
                  'that name can show up. A picture you choose yourself '
                  'always shows.',
                ),
                value: options.of(LibraryOptions.artistPictures),
                onChanged: (on) => keep.set(LibraryOptions.artistPictures, on),
              ),
            SettingsSwitchItem(
              title: tr('Swipe songs to queue'),
              subtitle: tr(
                'Swipe a song one way to play it next and the other way to '
                'add it to the queue',
              ),
              value: options.of(LibraryOptions.swipeToQueue),
              onChanged: (on) => keep.set(LibraryOptions.swipeToQueue, on),
            ),
            SettingsSegmentedRow(
              title: tr('Tapping a song'),
              labels: [tr('Open details'), tr('Play song')],
              selectedIndex: details ? 0 : 1,
              footer: details
                  ? tr("A tap opens the song's details.")
                  : tr('A tap plays the song.'),
              onChanged: (index) =>
                  keep.set(LibraryOptions.tapOpensDetails, index == 0),
            ),
          ],
        ),
        SettingsSectionHeader(tr('Scan Settings')),
        SettingsGroup(
          children: [
            for (final folder in ref.watch(libraryFoldersProvider))
              _FolderRow(folder: folder, songs: songs, scan: running),
            if (android)
              SettingsItem(
                title: tr('Add library folder'),
                subtitle: tr(
                  'Internal storage, SD card, SSD, or another external drive',
                ),
                onTap: busy ? null : () => _addFolder(context, ref),
              ),
            SettingsItem(
              title: tr('Add music files'),
              subtitle: tr('Copies files you pick into NocTune'),
              showChevron: false,
              busy: busy,
              onTap: scanner.importFiles,
            ),
            if (android)
              SettingsSwitchItem(
                title: tr('Show Duplicate Indicator'),
                subtitle: tr('Show when searching for existing tracks'),
                value: options.of(LibraryOptions.showDuplicates),
                onChanged: (on) => keep.set(LibraryOptions.showDuplicates, on),
              ),
            SettingsItem(
              title: tr('Review duplicates'),
              subtitle: tr('Find songs stored more than once'),
              onTap: () => openSettingsPage(context, const DuplicatesScreen()),
            ),
            SettingsItem(
              title: tr('Auto Scan'),
              subtitle: tr(autoScan.label),
              onTap: () => choose(tr('Auto Scan'), autoScan, [
                for (final (value, icon) in const [
                  (AutoScan.off, Icons.block),
                  (AutoScan.everyOpen, CupertinoIcons.arrow_up_right_square),
                  (AutoScan.daily, CupertinoIcons.calendar),
                  (AutoScan.weekly, CupertinoIcons.calendar),
                ])
                  (
                    value: value,
                    icon: icon,
                    title: tr(value.label),
                    subtitle: null,
                  ),
              ], ref.read(settingsProvider.notifier).setAutoScan),
            ),
          ],
        ),
        SettingsSectionHeader(tr('Actions')),
        if (scan case ScanNeedsPermission() || ScanFailed()) const ScanBanner(),
        if (scan case ScanIdle(:final lastScan?) when lastScan.cancelled)
          _CancelledBanner(onRetry: scanner.scan),
        SettingsGroup(
          children: [
            if (running != null)
              _ScanProgressTile(scan: running)
            else ...[
              SettingsItem(
                title: tr('Scan Library'),
                subtitle: tr('Scan for audio files'),
                showChevron: false,
                onTap: scanner.scan,
              ),
              SettingsItem(
                title: tr('Force Full Scan'),
                subtitle: tr('Rescan all files, ignoring cache'),
                showChevron: false,
                onTap: () => scanner.scan(full: true),
              ),
            ],
            if (android) ...[
              SettingsItem(
                title: tr('Re-enrich All Songs'),
                subtitle: tr(
                  'Look up and fill in metadata for every song in your '
                  'Library, then review the changes',
                ),
                onTap: () => reEnrichLibrary(context, ref),
              ),
              if (artwork != null)
                _ProgressTile(
                  icon: Icons.image_search,
                  title: tr('Finding artwork...'),
                  status: artwork.stopping
                      ? tr('Stopping...')
                      : tr('{done} of {total} albums', {
                          'done': artwork.done,
                          'total': artwork.total,
                        }),
                  value: artwork.total == 0
                      ? null
                      : artwork.done / artwork.total,
                  actions: [
                    (
                      label: tr('Stop'),
                      onTap: artwork.stopping
                          ? null
                          : ref.read(artworkFinderProvider.notifier).stop,
                    ),
                  ],
                )
              else
                SettingsItem(
                  title: tr('Find Missing Artwork'),
                  subtitle: tr(
                    'Look up covers for albums without one. Your music files '
                    'stay unchanged.',
                  ),
                  showChevron: false,
                  onTap: () => _findArtwork(context, ref),
                ),
              SettingsItem(
                title: tr('Find Moved Downloads'),
                subtitle: tr(
                  'Relink downloads you moved into the current download '
                  'folder, without removing anything',
                ),
                showChevron: false,
                onTap: () => _findMoved(context, ref),
              ),
              SettingsItem(
                title: tr('Cleanup Missing Files'),
                subtitle: tr(
                  'Find songs whose file is gone, then download them again '
                  'or remove them',
                ),
                showChevron: false,
                onTap: () => _cleanUp(context, ref),
              ),
            ],
            SettingsItem(
              title: tr('Clear Library'),
              titleColor: Theme.of(context).colorScheme.error,
              subtitle: tr('Remove all scanned songs'),
              showChevron: false,
              onTap: busy ? null : () => _clear(context, ref),
            ),
          ],
        ),
        SettingsInfoCard(
          title: tr('About Local Library'),
          message: tr(
            'Your music stays where it is: a scan only reads it. Tags and '
            'covers come from the files themselves.',
          ),
        ),
      ],
    );
  }

  static String _startLabel(String start) => start == LibraryOptions.lastUsed
      ? tr('Last used')
      : tr(LibrarySection.values.asNameMap()[start]?.label ?? 'All sections');

  static String _groupingLabel(ArtistGrouping grouping) =>
      tr(switch (grouping) {
        ArtistGrouping.album => 'Album artist',
        ArtistGrouping.track => 'Track artist',
        ArtistGrouping.all => 'All artists',
      });

  Future<void> _addFolder(BuildContext context, WidgetRef ref) async {
    final folders = ref.read(libraryFoldersProvider.notifier);
    final scanner = ref.read(scanControllerProvider.notifier);
    final path = await FilePicker.getDirectoryPath();
    if (path == null) return;
    // What Android gives for a place it won't let apps list.
    if (path == '/') {
      if (context.mounted) {
        showSettingsMessage(context, tr('This folder cannot be read.'));
      }
      return;
    }
    if (await folders.add(path)) await scanner.scan(folder: p.normalize(path));
  }

  Future<void> _findArtwork(BuildContext context, WidgetRef ref) async {
    if (ref.read(metadataSourcesProvider).isEmpty) {
      return showSettingsMessage(
        context,
        tr('Enable a metadata extension to look up artwork.'),
      );
    }
    final result = await ref.read(artworkFinderProvider.notifier).findMissing();
    if (result == null || !context.mounted) return;
    showSettingsMessage(
      context,
      result.albums == 0
          ? tr('No missing covers for this search.')
          : tr(
              '{covers, plural, =0{No new covers} =1{Found 1 cover} '
              'other{Found {covers} covers}}{motion, plural, =0{} '
              '=1{ · 1 animated cover} other{ · {motion} animated covers}}'
              '{failed, plural, =0{} =1{ · 1 album not checked} '
              'other{ · {failed} albums not checked}}',
              {'covers': result.covers, 'motion': 0, 'failed': result.failed},
            ),
    );
  }

  Future<void> _findMoved(BuildContext context, WidgetRef ref) async {
    final downloads = ref.read(extensionControllerProvider.notifier);
    final any = ref
        .read(extensionControllerProvider)
        .downloadQueue
        .any((item) => item.status == ExtensionDownloadStatus.completed);
    final result = any ? await downloads.relinkDownloads() : null;
    if (!context.mounted) return;
    showSettingsMessage(
      context,
      result == null
          ? tr('No downloads to look for yet')
          : tr(
              '{relinked, plural, =0{No moved downloads found} '
              '=1{Relinked 1 download} other{Relinked {relinked} downloads}}'
              '{missing, plural, =0{} =1{ · 1 file still missing} '
              'other{ · {missing} files still missing}}',
              {'relinked': result.relinked, 'missing': result.missing},
            ),
    );
  }

  Future<void> _cleanUp(BuildContext context, WidgetRef ref) async {
    final downloads = ref.read(extensionControllerProvider.notifier);
    final gone = await downloads.goneDownloads();
    if (!context.mounted) return;
    if (gone.isEmpty) {
      return showSettingsMessage(context, tr('No missing files found'));
    }
    final again = await showSettingsChoices<bool>(
      context,
      title: tr('Cleanup Missing Files'),
      choices: [
        (
          value: true,
          icon: CupertinoIcons.arrow_down_circle,
          title: tr('Download again'),
          subtitle: tr(
            '{count, plural, =1{Look up the song online and download it '
            'again} other{Look up the {count} songs online and download them '
            'again}}',
            {'count': gone.length},
          ),
        ),
        (
          value: false,
          icon: CupertinoIcons.trash,
          title: tr('Remove from Library'),
          subtitle: tr(
            '{count, plural, =1{Remove the entry of 1 song whose file is '
            'gone} other{Remove the entries of {count} songs whose files are '
            'gone}}',
            {'count': gone.length},
          ),
        ),
      ],
    );
    if (again == null) return;
    await downloads.cleanUpDownloads();
    if (again) {
      for (final item in gone) {
        // What goes wrong is on its row in Downloads.
        downloads.downloadTrack(item.track).ignore();
      }
    } else if (context.mounted) {
      showSettingsMessage(
        context,
        tr(
          '{count, plural, =1{Removed 1 missing file from library} '
          'other{Removed {count} missing files from library}}',
          {'count': gone.length},
        ),
      );
    }
  }

  Future<void> _clear(BuildContext context, WidgetRef ref) async {
    final library = ref.read(libraryRepositoryProvider);
    final scanner = ref.read(scanControllerProvider.notifier);
    final sure = await confirmSetting(
      context,
      title: tr('Clear Library'),
      message: [
        tr(
          'This will remove all scanned songs from your library. Your actual '
          'music files will not be deleted.',
        ),
      ],
      confirm: tr('Clear'),
    );
    if (!sure) return;
    // Only out of sight: a later scan brings them back with their playlists,
    // hearts and history.
    await library.showOnly((_) => false);
    await scanner.forgetLastScan();
    if (context.mounted) showSettingsMessage(context, tr('Library cleared'));
  }
}

/// How long ago [at] was, in words.
String _ago(DateTime? at) {
  if (at == null) return tr('Never');
  final since = DateTime.now().difference(at);
  if (since.inMinutes < 1) return tr('Just now');
  if (since.inHours < 1) {
    return tr('{count, plural, =1{1 minute ago} other{{count} minutes ago}}', {
      'count': since.inMinutes,
    });
  }
  if (since.inDays < 1) {
    return tr('{count, plural, =1{1 hour ago} other{{count} hours ago}}', {
      'count': since.inHours,
    });
  }
  if (since.inDays < 7) {
    return tr('{count, plural, =1{1 day ago} other{{count} days ago}}', {
      'count': since.inDays,
    });
  }
  return DateFormat.yMMMd(dateLanguage).format(at);
}

String _scanStatus(ScanRunning scan) => switch (scan.progress) {
  final progress? => tr('{progress}% of {total} files', {
    'progress': (progress * 100).toStringAsFixed(0),
    'total': scan.total,
  }),
  _ when scan.paused => tr('Scan paused'),
  _ => tr('Scanning...'),
};

/// The bar of a [scan]; one that is held stays where it was.
double? _barValue(ScanRunning scan) =>
    scan.paused || scan.processed > 0 ? scan.progress ?? 0 : null;

/// How many songs the library has, or how far a scan is.
class _HeroCard extends StatelessWidget {
  const _HeroCard({
    required this.count,
    required this.scan,
    required this.lastScannedAt,
  });

  final int count;
  final ScanRunning? scan;
  final DateTime? lastScannedAt;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final scan = this.scan;
    final shown = scan?.processed ?? count;
    TextStyle note(double alpha) => TextStyle(
      fontSize: 12,
      color: colors.onSurfaceVariant.withValues(alpha: alpha),
    );
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      constraints: const BoxConstraints(minHeight: 220),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(28),
        boxShadow: [
          if (!dark)
            BoxShadow(
              color: colors.shadow.withValues(alpha: 0.05),
              blurRadius: 20,
              offset: const Offset(0, 4),
            ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          PositionedDirectional(
            end: -20,
            top: -20,
            child: LookIcon(
              CupertinoIcons.music_note_list,
              size: 200,
              color: colors.primary.withValues(alpha: 0.05),
            ),
          ),
          PositionedDirectional(
            start: -40,
            bottom: -40,
            child: Container(
              width: 150,
              height: 150,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: colors.secondaryContainer.withValues(alpha: 0.3),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: colors.primaryContainer,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: LookIcon(
                        scan == null
                            ? CupertinoIcons.music_note
                            : scan.paused
                            ? CupertinoIcons.pause_fill
                            : CupertinoIcons.arrow_2_circlepath,
                        color: colors.onPrimaryContainer,
                        size: 32,
                      ),
                    ),
                    if (scan != null) ...[
                      const SizedBox(width: 12),
                      Expanded(
                        child: Align(
                          alignment: AlignmentDirectional.topEnd,
                          child: _ScanPill(paused: scan.paused),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 16),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    '$shown',
                    style: TextStyle(
                      fontSize: 48,
                      fontWeight: FontWeight.bold,
                      color: colors.onSurface,
                      height: 1,
                      letterSpacing: -2,
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  tr(
                    scan == null
                        ? '{count, plural, =1{song} other{songs}}'
                        : '{count, plural, =1{file} other{files}}',
                    {'count': shown},
                  ),
                  style: TextStyle(
                    fontSize: 16,
                    color: colors.onSurfaceVariant,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                if (scan != null) ...[
                  const SizedBox(height: 16),
                  LinearProgressIndicator(
                    value: _barValue(scan),
                    color: colors.primary,
                    backgroundColor: colors.onSurface.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  const SizedBox(height: 8),
                  Text(_scanStatus(scan), style: note(0.8)),
                  if (scan.file case final file?) ...[
                    const SizedBox(height: 4),
                    Text(
                      file,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: note(0.7),
                    ),
                  ],
                ] else ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      LookIcon(
                        CupertinoIcons.clock,
                        size: 14,
                        color: colors.onSurfaceVariant.withValues(alpha: 0.7),
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          tr('Last scanned: {time}', {
                            'time': _ago(lastScannedAt),
                          }),
                          style: note(0.7),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ScanPill extends StatelessWidget {
  const _ScanPill({required this.paused});

  final bool paused;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: colors.primary,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox.square(
            dimension: 12,
            child: paused
                ? LookIcon(
                    CupertinoIcons.pause_fill,
                    size: 12,
                    color: colors.onPrimary,
                  )
                : CupertinoActivityIndicator(
                    radius: 6,
                    color: colors.onPrimary,
                  ),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              paused ? tr('Scan paused') : tr('Scanning...'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: colors.onPrimary,
                fontSize: 12,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

enum _FolderAction { scan, fullScan, remove }

/// One place music comes from: a switch for whether its songs are shown, and
/// a tap for what else can be done with it.
class _FolderRow extends ConsumerWidget {
  const _FolderRow({
    required this.folder,
    required this.songs,
    required this.scan,
  });

  final LibraryFolder folder;
  final List<Track> songs;
  final ScanRunning? scan;

  String get _title =>
      folder.isWholeDevice ? tr('This device') : p.basename(folder.path);

  Future<void> _showActions(BuildContext context, WidgetRef ref) async {
    final theme = Theme.of(context);
    final scanner = ref.read(scanControllerProvider.notifier);
    final folders = ref.read(libraryFoldersProvider.notifier);
    final canScan = folder.enabled && scan == null;
    final action = await showMornyeGlassSheet<_FolderAction>(
      context,
      builder: (sheet) {
        Widget option(
          _FolderAction action,
          IconData icon,
          String title, {
          String? subtitle,
          bool enabled = true,
          Color? color,
        }) => SettingsDimmed(
          enabled: enabled,
          child: SettingsItem(
            icon: icon,
            iconColor: color,
            title: title,
            titleColor: color,
            subtitle: subtitle,
            showChevron: false,
            onTap: enabled ? () => Navigator.of(sheet).pop(action) : null,
          ),
        );
        return Theme(
          data: theme,
          child: MornyeType(
            child: MornyeSheetFrame(
              title: _title,
              child: SingleChildScrollView(
                padding: const EdgeInsets.only(bottom: 16),
                child: SettingsGroup(
                  children: [
                    option(
                      _FolderAction.scan,
                      CupertinoIcons.arrow_clockwise,
                      tr('Scan Library'),
                      subtitle: tr('Scan for audio files'),
                      enabled: canScan,
                    ),
                    option(
                      _FolderAction.fullScan,
                      CupertinoIcons.arrow_2_circlepath,
                      tr('Force Full Scan'),
                      subtitle: tr('Rescan all files, ignoring cache'),
                      enabled: canScan,
                    ),
                    if (!folder.isWholeDevice)
                      option(
                        _FolderAction.remove,
                        CupertinoIcons.trash,
                        tr('Remove library folder'),
                        color: theme.colorScheme.error,
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
    if (action == null || !context.mounted) return;
    final path = folder.isWholeDevice ? null : folder.path;
    switch (action) {
      case _FolderAction.scan:
        await scanner.scan(folder: path);
      case _FolderAction.fullScan:
        await scanner.scan(full: true, folder: path);
      case _FolderAction.remove:
        final sure = await confirmSetting(
          context,
          title: tr('Remove library folder'),
          message: [
            tr(
              'Remove this folder from the list? Audio files on the storage '
              'will not be deleted.',
            ),
          ],
          confirm: tr('Remove'),
        );
        if (sure) await folders.remove(folder.path);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scan = this.scan;
    final scanning =
        scan != null &&
        folder.enabled &&
        (scan.folder == null || scan.folder == folder.path);
    final count = folder.isWholeDevice
        ? songs.length
        : songs.where((song) => folder.holds(song.uri)).length;
    final last =
        folder.scannedAt ??
        (folder.isWholeDevice
            ? ref.read(scanControllerProvider.notifier).lastScanAt
            : null);
    return SettingsItem(
      title: _title,
      subtitle: [
        if (!folder.isWholeDevice) folder.path,
        [
          if (!folder.enabled)
            tr('Disabled')
          else ...[
            if (scanning) _scanStatus(scan),
            tr('{count, plural, one{{count} song} other{{count} songs}}', {
              'count': count,
            }),
          ],
          tr('Last scanned: {time}', {'time': _ago(last)}),
        ].join(' · '),
      ].join('\n'),
      onTap: () => _showActions(context, ref),
      trailing: MornyeSwitch(
        semanticLabel: _title,
        value: folder.enabled,
        onChanged: scan != null
            ? null
            : (on) => ref
                  .read(libraryFoldersProvider.notifier)
                  .setEnabled(folder.path, enabled: on),
      ),
    );
  }
}

/// A scan the listener stopped, which can go on.
class _CancelledBanner extends StatelessWidget {
  const _CancelledBanner({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ink = theme.colorScheme.onTertiaryContainer;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.tertiaryContainer.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          LookIcon(CupertinoIcons.info, color: ink),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr('Scan cancelled'),
                  style: theme.textTheme.titleSmall?.copyWith(color: ink),
                ),
                const SizedBox(height: 2),
                Text(
                  tr('You can retry the scan when ready.'),
                  style: theme.textTheme.bodySmall?.copyWith(color: ink),
                ),
              ],
            ),
          ),
          TextButton(onPressed: onRetry, child: Text(tr('Retry'))),
        ],
      ),
    );
  }
}

class _ScanProgressTile extends ConsumerWidget {
  const _ScanProgressTile({required this.scan});

  final ScanRunning scan;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scanner = ref.read(scanControllerProvider.notifier);
    return _ProgressTile(
      icon: scan.paused ? Icons.pause_circle_outline : Icons.scanner,
      title: scan.paused ? tr('Scan paused') : tr('Scanning...'),
      status: _scanStatus(scan),
      value: _barValue(scan),
      note: scan.file,
      actions: [
        (
          label: scan.paused ? tr('Resume') : tr('Pause'),
          onTap: scan.paused ? scanner.resume : scanner.pause,
        ),
        (label: tr('Cancel'), onTap: scanner.cancel),
      ],
    );
  }
}

/// Work that goes on: what it is, how far, and what can be done about it.
class _ProgressTile extends StatelessWidget {
  const _ProgressTile({
    required this.icon,
    required this.title,
    required this.status,
    required this.value,
    this.note,
    required this.actions,
  });

  final IconData icon;
  final String title;
  final String status;

  /// From 0 to 1; null while that can't be told.
  final double? value;
  final String? note;
  final List<({String label, VoidCallback? onTap})> actions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final small = theme.textTheme.bodySmall?.copyWith(
      color: colors.onSurfaceVariant,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              LookIcon(icon, color: colors.primary),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    Text(status, style: small),
                  ],
                ),
              ),
              for (final action in actions)
                TextButton(onPressed: action.onTap, child: Text(action.label)),
            ],
          ),
          const SizedBox(height: 12),
          LinearProgressIndicator(
            value: value,
            borderRadius: BorderRadius.circular(4),
          ),
          if (note case final note?) ...[
            const SizedBox(height: 8),
            Text(
              note,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: small,
            ),
          ],
        ],
      ),
    );
  }
}
