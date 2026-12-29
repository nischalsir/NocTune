import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../core/format.dart';
import '../../../data/models/playlist.dart';
import '../../../third_party/mornye/settings_rows.dart';
import '../../library/duplicates_screen.dart';
import '../../library/scan/scan_banner.dart';
import '../../library/scan/scan_controller.dart';
import '../settings_controller.dart';
import '../settings_page_frame.dart';

/// What the library holds, and how it is kept up to date.
class LocalLibraryPage extends ConsumerWidget {
  const LocalLibraryPage({super.key});

  Future<void> _chooseAutoScan(
    BuildContext context,
    WidgetRef ref,
    AutoScan selected,
  ) async {
    final chosen = await showSettingsChoices<AutoScan>(
      context,
      title: 'Scan by itself',
      selected: selected,
      choices: [
        for (final choice in AutoScan.values)
          (
            value: choice,
            icon: switch (choice) {
              AutoScan.off => CupertinoIcons.hand_raised,
              AutoScan.everyOpen => CupertinoIcons.arrow_clockwise,
              AutoScan.daily => CupertinoIcons.sun_max,
              AutoScan.weekly => CupertinoIcons.calendar,
            },
            title: choice.label,
            subtitle: choice == AutoScan.off
                ? 'Only when you rescan yourself'
                : null,
          ),
      ],
    );
    if (chosen != null) {
      ref.read(settingsProvider.notifier).setAutoScan(chosen);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stats = ref.watch(libraryStatsProvider).value;
    final autoScan = ref.watch(settingsProvider.select((s) => s.autoScan));
    final scan = ref.watch(scanControllerProvider);
    final scanner = ref.read(scanControllerProvider.notifier);
    final busy = scan is ScanRunning;
    final last = scanner.lastScanAt;
    final android = defaultTargetPlatform == TargetPlatform.android;
    return SettingsPageFrame(
      title: 'Local library',
      children: [
        if (stats != null)
          SettingsGroup(
            margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            children: [_Stats(stats: stats)],
          ),
        const SettingsSectionHeader('Scanning'),
        SettingsGroup(
          children: [
            SettingsItem(
              title: 'Scan by itself',
              subtitle: autoScan.label,
              onTap: () => _chooseAutoScan(context, ref, autoScan),
            ),
            SettingsItem(
              title: 'Rescan library',
              subtitle: last == null
                  ? 'Finds new, changed and removed files'
                  : 'Finds new, changed and removed files. Last done '
                        '${_when(context, last)}.',
              showChevron: false,
              busy: busy,
              onTap: scanner.scan,
            ),
            SettingsItem(
              title: 'Read every file again',
              subtitle:
                  'Slower. For tags or covers that changed without the file '
                  'looking newer.',
              showChevron: false,
              busy: busy,
              onTap: () => scanner.scan(full: true),
            ),
          ],
        ),
        const ScanBanner(),
        const SettingsSectionHeader('Files'),
        SettingsGroup(
          children: [
            SettingsItem(
              title: 'Add music files',
              subtitle: android
                  ? 'Copies files you pick into NocTune. The originals stay.'
                  : 'Copies files you pick into NocTune’s folder in Files.',
              showChevron: false,
              busy: busy,
              onTap: scanner.importFiles,
            ),
            SettingsItem(
              title: 'Find duplicates',
              subtitle: 'Tracks stored more than once',
              onTap: () => openSettingsPage(context, const DuplicatesScreen()),
            ),
          ],
        ),
      ],
    );
  }

  /// "today at 14:05", "yesterday at …", or the date.
  static String _when(BuildContext context, DateTime at) {
    final words = MaterialLocalizations.of(context);
    final now = DateTime.now();
    final days = DateTime.utc(
      now.year,
      now.month,
      now.day,
    ).difference(DateTime.utc(at.year, at.month, at.day)).inDays;
    final time = words.formatTimeOfDay(
      TimeOfDay.fromDateTime(at),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );
    return switch (days) {
      0 => 'today at $time',
      1 => 'yesterday at $time',
      _ => 'on ${words.formatMediumDate(at)}',
    };
  }
}

/// The library in figures.
class _Stats extends StatelessWidget {
  const _Stats({required this.stats});

  final LibraryStats stats;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final note = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Padding(
      padding: const EdgeInsets.all(20),
      child: MergeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final (count, label) in [
                  (stats.trackCount, 'Tracks'),
                  (stats.albumCount, 'Albums'),
                  (stats.artistCount, 'Artists'),
                ])
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            formatCount(count),
                            style: theme.textTheme.headlineSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                        Text(label, style: note),
                      ],
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              '${formatLongDuration(stats.totalDuration)} of music on this '
              'device',
              style: note,
            ),
          ],
        ),
      ),
    );
  }
}
