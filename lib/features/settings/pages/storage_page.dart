import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/app_log.dart';
import '../../../core/tr.dart';
import '../../../core/widgets/pill_button.dart';
import '../../../third_party/mornye/settings_rows.dart';
import '../../extensions/extension_controller.dart';
import '../../home/home_shelves.dart';
import '../../library/scan/scan_banner.dart';
import '../../library/scan/scan_controller.dart';
import '../../search/search_history.dart';
import '../settings_actions.dart';
import '../settings_page_frame.dart';
import '../storage.dart';

/// How much the app keeps for itself, and ways to get rid of it.
///
/// The page is as in Mornye (lib/screens/settings/cache_management_page.dart),
/// https://github.com/zarzet/Mornye, Copyright 2026 zarzet, LGPL-3.0-only. See
/// lib/third_party/mornye/LICENSE. Changed for NocTune's own caches.
class StoragePage extends ConsumerStatefulWidget {
  const StoragePage({super.key});

  @override
  ConsumerState<StoragePage> createState() => _StoragePageState();
}

class _StoragePageState extends ConsumerState<StoragePage> {
  static String get _cleanUp => tr('Cleanup unused data');
  static String get _all => tr('Clear all cache');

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
      message = tr('That didn’t finish. Try again.');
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
        tr('A download is using these files. Try again when it is finished.'),
      );
      return;
    }
    final confirmed = await confirmSetting(
      context,
      title: tr('Clear cache?'),
      message: [
        tr(
          'This will clear cached data for {kind}. Downloaded music '
          'files will not be deleted.',
          {'kind': kind.title},
        ),
      ],
      confirm: tr('Clear'),
    );
    if (!confirmed) return;
    await _do(kind.title, () async {
      await service.clear(kind);
      return tr('Cleared: {kind}', {'kind': kind.title});
    });
  }

  Future<void> _clearSearches() async {
    final confirmed = await confirmSetting(
      context,
      title: tr('Clear search history?'),
      message: [tr('The searches shown under the search field go away.')],
      confirm: tr('Clear'),
    );
    if (!confirmed || !mounted) return;
    ref.read(searchHistoryProvider.notifier).clear();
    showSettingsMessage(context, tr('Cleared: Search history'));
  }

  Future<void> _clearAll() async {
    final service = ref.read(storageServiceProvider);
    final confirmed = await confirmSetting(
      context,
      title: tr('Clear all cache?'),
      message: [
        tr(
          'This will clear all cache categories on this page. Downloaded music '
          'files will not be deleted.',
        ),
      ],
      confirm: tr('Clear'),
    );
    if (!confirmed) return;
    await _do(_all, () async {
      final downloading = service.downloading;
      for (final kind in CacheKind.values) {
        await service.clear(kind);
      }
      return downloading
          ? tr('Cleared, except the files of a download that is running.')
          : tr('Cleared: {all}', {'all': _all});
    });
  }

  /// Downloads and library entries whose file is gone, and pictures nothing
  /// uses any more.
  Future<void> _cleanUnused() => _do(_cleanUp, () async {
    final downloads = await ref
        .read(extensionControllerProvider.notifier)
        .cleanUpDownloads();
    await ref.read(scanControllerProvider.notifier).scan();
    final songs = switch (ref.read(scanControllerProvider)) {
      ScanIdle(:final lastScan?) => lastScan.removed,
      _ => 0,
    };
    final pictures = await ref.read(storageServiceProvider).removeUnused();
    if (downloads + songs + pictures == 0) {
      return tr(
        'Nothing to clean up. Every download and Library song still has '
        'its file.',
      );
    }
    return tr(
      'Cleanup completed: {downloads, plural, =1{1 orphaned download} other{{downloads} orphaned downloads}}, {songs, plural, =1{1 missing library entry} other{{songs} missing library entries}}, {pictures, plural, =1{1 unused picture} other{{pictures} unused pictures}}',
      {'downloads': downloads, 'songs': songs, 'pictures': pictures},
    );
  });

  static String _size(({int files, int bytes}) use) => use.bytes == 0
      ? tr('No cached data')
      : tr(
          '{count, plural, =1{{size} in 1 file} other{{size} in {count} files}}',
          {'count': use.files, 'size': formatBytes(use.bytes)},
        );

  @override
  Widget build(BuildContext context) {
    final read = ref.watch(storageUseProvider);
    final use = read.value;
    final scanning = ref.watch(scanControllerProvider) is ScanRunning;
    final searches = ref.watch(searchHistoryProvider).length;
    final stored = use?.values.fold(0, (sum, kind) => sum + kind.bytes);
    final refresh = read.isLoading || _busy != null
        ? null
        : () => ref.invalidate(storageUseProvider);

    Widget clear(VoidCallback? onTap) => TextButton(
      onPressed: _busy == null ? onTap : null,
      child: Text(tr('Clear')),
    );

    return SettingsPageFrame(
      title: tr('Storage & Cache'),
      actions: [
        HomeRoundButton(
          CupertinoIcons.arrow_clockwise,
          label: tr('Refresh'),
          onTap: refresh ?? () {},
        ),
      ],
      onRefresh: () => ref.refresh(storageUseProvider.future),
      children: [
        if (read.hasError)
          SettingsInfoCard(
            icon: CupertinoIcons.exclamationmark_circle,
            tone: SettingsInfoTone.error,
            title: tr("Couldn't read the cache sizes"),
            message: tr('You can still clear it below.'),
            action: PillButton(
              label: tr('Try again'),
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
                  : '…',
              onClearAll: _busy == null && !scanning ? _clearAll : null,
              onRefresh: refresh,
            ),
          ],
        ),
        SettingsSectionHeader(tr('Cached Data')),
        SettingsGroup(
          children: [
            for (final kind in CacheKind.values)
              SettingsItem(
                title: kind.title,
                subtitle: [
                  kind.about,
                  if (use?[kind] case final kept?) _size(kept),
                ].join('\n'),
                busy: _busy == kind.title,
                trailing: clear(
                  // A scan writes covers as this would delete them.
                  use?[kind]?.bytes == 0 || scanning && kind == CacheKind.covers
                      ? null
                      : () => _clear(kind),
                ),
              ),
            SettingsItem(
              title: tr('Search history'),
              subtitle: switch (searches) {
                0 => tr('No searches are remembered'),
                _ => tr(
                  '{count, plural, =1{1 search} other{{count} searches}}',
                  {'count': searches},
                ),
              },
              trailing: clear(searches == 0 ? null : _clearSearches),
            ),
          ],
        ),
        SettingsSectionHeader(tr('Maintenance')),
        SettingsGroup(
          children: [
            SettingsItem(
              title: tr('Repair missing artwork'),
              subtitle: tr(
                'Fill missing covers using your music files. Existing covers '
                'and audio files stay unchanged.',
              ),
              showChevron: false,
              busy: scanning && _busy == null,
              onTap: scanning
                  ? null
                  : ref.read(scanControllerProvider.notifier).scan,
            ),
            SettingsItem(
              title: _cleanUp,
              subtitle: tr(
                'Remove orphaned download history, library entries for '
                'missing files and pictures nothing uses.',
              ),
              showChevron: false,
              busy: _busy == _cleanUp,
              trailing: clear(scanning ? null : _cleanUnused),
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
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            tr('Cache overview'),
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            tr('Estimated cache usage: {size}', {'size': size}),
            style: theme.textTheme.bodyLarge,
          ),
          const SizedBox(height: 2),
          Text(
            tr('Clearing cache will not remove downloaded music files.'),
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              PillButton(
                icon: CupertinoIcons.trash,
                label: tr('Clear all cache'),
                onTap: onClearAll,
              ),
              PillButton(
                icon: CupertinoIcons.arrow_clockwise,
                label: tr('Refresh stats'),
                onTap: onRefresh,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
