import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/app_log.dart';
import '../../../core/widgets/pill_button.dart';
import '../../../third_party/mornye/settings_rows.dart';
import '../../library/scan/scan_banner.dart';
import '../../library/scan/scan_controller.dart';
import '../../search/search_history.dart';
import '../settings_actions.dart';
import '../settings_page_frame.dart';
import '../storage.dart';

/// How much the app keeps for itself, and ways to get rid of it.
class StoragePage extends ConsumerStatefulWidget {
  const StoragePage({super.key});

  @override
  ConsumerState<StoragePage> createState() => _StoragePageState();
}

class _StoragePageState extends ConsumerState<StoragePage> {
  static const _cleanUp = 'Clean up unused pictures';

  /// What is being done right now, by the title of its row.
  String? _busy;

  /// Runs [work], then measures again and says what it answered.
  Future<void> _do(String what, Future<String> Function() work) async {
    if (_busy != null) return;
    setState(() => _busy = what);
    String message;
    try {
      message = await work();
    } on Exception catch (error) {
      AppLog.instance.error('Storage', '$what: $error');
      message = 'That didn’t finish. Try again.';
    }
    if (!mounted) return;
    setState(() => _busy = null);
    ref.invalidate(storageUseProvider);
    showSettingsMessage(context, message);
  }

  Future<void> _clear(CacheKind kind) async {
    final service = ref.read(storageServiceProvider);
    if (kind == CacheKind.temporary && service.downloading) {
      showSettingsMessage(
        context,
        'A download is using these files. Try again when it is finished.',
      );
      return;
    }
    final confirmed = await confirmSetting(
      context,
      title: 'Clear ${kind.title.toLowerCase()}?',
      message: [kind.about, 'Your music files are not touched.'],
      confirm: 'Clear',
    );
    if (!confirmed) return;
    await _do(kind.title, () async {
      await service.clear(kind);
      return 'Cleared: ${kind.title.toLowerCase()}.';
    });
  }

  Future<void> _clearSearches() async {
    final confirmed = await confirmSetting(
      context,
      title: 'Clear search history?',
      message: const ['The searches shown under the search field go away.'],
      confirm: 'Clear',
    );
    if (!confirmed || !mounted) return;
    ref.read(searchHistoryProvider.notifier).clear();
    showSettingsMessage(context, 'Cleared: search history.');
  }

  Future<void> _clearAll() async {
    final service = ref.read(storageServiceProvider);
    final confirmed = await confirmSetting(
      context,
      title: 'Clear all cache?',
      message: const [
        'Covers, analyses and temporary files are made again when they are '
            'needed. Covers come back with the next scan.',
        'Your music, playlists, history and settings are not touched.',
      ],
      confirm: 'Clear all',
    );
    if (!confirmed) return;
    await _do('Clear all cache', () async {
      final downloading = service.downloading;
      for (final kind in CacheKind.values) {
        await service.clear(kind);
      }
      return downloading
          ? 'Cleared, except the files of a download that is running.'
          : 'Cleared: all cache.';
    });
  }

  Future<void> _removeUnused() => _do(_cleanUp, () async {
    final removed = await ref.read(storageServiceProvider).removeUnused();
    return switch (removed) {
      0 => 'Nothing was left over.',
      1 => 'Removed 1 picture nothing used.',
      _ => 'Removed $removed pictures nothing used.',
    };
  });

  @override
  Widget build(BuildContext context) {
    final read = ref.watch(storageUseProvider);
    final use = read.value;
    final scanning = ref.watch(scanControllerProvider) is ScanRunning;
    final searches = ref.watch(searchHistoryProvider).length;
    final stored = use == null
        ? null
        : [
            for (final MapEntry(:key, :value) in use.bytes.entries)
              if (key != CacheKind.pictures) value,
          ].fold(0, (sum, bytes) => sum + bytes);

    Widget clear(VoidCallback? onTap) => TextButton(
      onPressed: _busy == null ? onTap : null,
      child: const Text('Clear'),
    );

    return SettingsPageFrame(
      title: 'Storage & cache',
      onRefresh: () => ref.refresh(storageUseProvider.future),
      children: [
        if (read.hasError)
          SettingsInfoCard(
            icon: CupertinoIcons.exclamationmark_circle,
            tone: SettingsInfoTone.error,
            title: 'Couldn’t measure the cache',
            message: 'You can still clear it below.',
            action: PillButton(
              label: 'Try again',
              onTap: () => ref.invalidate(storageUseProvider),
            ),
          ),
        SettingsGroup(
          margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          children: [
            _Overview(
              size: stored != null
                  ? formatBytes(stored)
                  : read.hasError
                  ? '—'
                  : 'Measuring…',
              onClearAll: _busy == null && !scanning ? _clearAll : null,
              onRefresh: read.isLoading
                  ? null
                  : () => ref.invalidate(storageUseProvider),
            ),
          ],
        ),
        const SettingsSectionHeader('Cached data'),
        SettingsGroup(
          children: [
            for (final kind in CacheKind.values)
              SettingsItem(
                title: kind.title,
                subtitle: [
                  if (use != null) formatBytes(use.bytes[kind] ?? 0),
                  kind.about,
                ].join(' · '),
                busy: _busy == kind.title,
                trailing: clear(
                  // A scan writes covers as this would delete them.
                  (use?.bytes[kind] ?? 1) == 0 ||
                          scanning && kind == CacheKind.covers
                      ? null
                      : () => _clear(kind),
                ),
              ),
            SettingsItem(
              title: 'Search history',
              subtitle: switch (searches) {
                0 => 'No searches are remembered',
                1 => '1 search',
                _ => '$searches searches',
              },
              trailing: clear(searches == 0 ? null : _clearSearches),
            ),
          ],
        ),
        const SettingsSectionHeader('Maintenance'),
        SettingsGroup(
          children: [
            SettingsItem(
              title: 'Repair missing artwork',
              subtitle:
                  'Reads the songs whose cover has gone missing again. The '
                  'files stay as they are.',
              showChevron: false,
              busy: scanning,
              onTap: ref.read(scanControllerProvider.notifier).scan,
            ),
            SettingsItem(
              title: _cleanUp,
              subtitle:
                  'Deletes covers of songs that are gone and pictures you '
                  'have replaced',
              showChevron: false,
              busy: _busy == _cleanUp,
              onTap: scanning ? null : _removeUnused,
            ),
          ],
        ),
        const ScanBanner(),
      ],
    );
  }
}

class _Overview extends StatelessWidget {
  const _Overview({
    required this.size,
    required this.onClearAll,
    required this.onRefresh,
  });

  final String size;
  final VoidCallback? onClearAll;
  final VoidCallback? onRefresh;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(size, style: theme.textTheme.headlineLarge),
          const SizedBox(height: 2),
          Text(
            'Kept so NocTune is quick. Clearing it never removes music files.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              PillButton(
                icon: CupertinoIcons.trash,
                label: 'Clear all cache',
                onTap: onClearAll,
              ),
              PillButton(
                icon: CupertinoIcons.arrow_clockwise,
                label: 'Refresh',
                onTap: onRefresh,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
