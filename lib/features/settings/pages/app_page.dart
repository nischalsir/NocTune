// The rows are as in Mornye (lib/screens/settings/app_settings_page.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune.

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/tr.dart';
import '../../../third_party/mornye/settings_rows.dart';
import '../../extensions/extension_controller.dart';
import '../../startup/startup_prompts.dart';
import '../settings_actions.dart';
import '../settings_controller.dart';
import '../settings_page_frame.dart';

/// The tabs the app can open on, in the bar's order.
const _startupTabs = [StartupTab.home, StartupTab.search, StartupTab.library];

/// How the app opens, its updates, the download history, and what leaves the
/// device.
class AppPage extends ConsumerWidget {
  const AppPage({super.key});

  Future<void> _clearHistory(
    BuildContext context,
    WidgetRef ref, {
    bool stopSaving = false,
  }) async {
    final confirmed = await confirmSetting(
      context,
      title: stopSaving
          ? tr('Turn off download history?')
          : tr('Clear download history?'),
      message: [
        stopSaving
            ? tr(
                'Existing history will be cleared. Downloaded files will not '
                'be deleted.',
              )
            : tr(
                'Are you sure you want to clear all download history? This '
                'cannot be undone.',
              ),
      ],
      confirm: stopSaving ? tr('Turn off and clear') : tr('Clear'),
    );
    if (!confirmed || !context.mounted) return;
    ref.read(extensionControllerProvider.notifier).clearDownloadHistory();
    if (stopSaving) {
      ref.read(settingsProvider.notifier).setSaveDownloadHistory(false);
    }
    showSettingsMessage(context, tr('Download history cleared.'));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final controller = ref.read(settingsProvider.notifier);
    final android = defaultTargetPlatform == TargetPlatform.android;
    final updates =
        ref.watch(updateServiceProvider).value?.isConfigured ?? false;
    final hasHistory =
        android &&
        ref.watch(
          extensionControllerProvider.select(
            (state) => state.completedDownloadCount > 0,
          ),
        );
    return SettingsPageFrame(
      title: tr('App'),
      children: [
        SettingsSectionHeader(tr('App')),
        SettingsGroup(
          children: [
            SettingsSegmentedRow(
              title: tr('Startup tab'),
              subtitle: tr('Choose which tab opens when you launch NocTune'),
              labels: [for (final tab in _startupTabs) tab.label],
              selectedIndex: _startupTabs.indexOf(settings.startupTab),
              onChanged: (index) =>
                  controller.setStartupTab(_startupTabs[index]),
            ),
            if (android) ...[
              SettingsSwitchItem(
                title: tr('Extension Repo'),
                subtitle: tr('Show Repo tab in navigation'),
                value: settings.showRepoTab,
                onChanged: controller.setShowRepoTab,
              ),
              SettingsSwitchItem(
                title: tr('Update extensions automatically'),
                subtitle: tr(
                  'Installs updates for enabled extensions in the '
                  'background when no download is running.',
                ),
                value: settings.autoUpdateExtensions,
                onChanged: controller.setAutoUpdateExtensions,
              ),
            ],
            if (updates) ...[
              SettingsSwitchItem(
                title: tr('Check for Updates'),
                subtitle: tr('Notify when new version is available'),
                value: settings.checkForUpdates,
                onChanged: controller.setCheckForUpdates,
              ),
              if (settings.checkForUpdates)
                SettingsSegmentedRow(
                  title: tr('Update Channel'),
                  subtitle: settings.previewUpdates
                      ? tr('Get preview releases')
                      : tr('Stable releases only'),
                  labels: [tr('Stable'), tr('Preview')],
                  selectedIndex: settings.previewUpdates ? 1 : 0,
                  onChanged: (index) =>
                      controller.setPreviewUpdates(index == 1),
                  footer: tr('Preview may contain bugs or incomplete features'),
                ),
              const CheckForUpdatesItem(),
            ],
          ],
        ),
        if (android) ...[
          SettingsSectionHeader(tr('Data')),
          SettingsGroup(
            children: [
              const _CleanupItem(),
              SettingsDimmed(
                enabled: hasHistory,
                child: SettingsItem(
                  title: tr('Clear Download History'),
                  subtitle: hasHistory
                      ? tr('Remove all downloaded tracks from history')
                      : tr('No download history'),
                  onTap: hasHistory ? () => _clearHistory(context, ref) : null,
                ),
              ),
              SettingsSwitchItem(
                title: tr('Save download history'),
                subtitle: tr(
                  'Keep completed downloads in history and library views',
                ),
                value: settings.saveDownloadHistory,
                onChanged: (enabled) {
                  if (!enabled && hasHistory) {
                    _clearHistory(context, ref, stopSaving: true);
                  } else {
                    controller.setSaveDownloadHistory(enabled);
                  }
                },
              ),
            ],
          ),
        ],
        SettingsSectionHeader(tr('Debug')),
        SettingsGroup(
          children: [
            SettingsSwitchItem(
              title: tr('Detailed Logging'),
              subtitle: settings.detailedLogging
                  ? tr('Detailed logs are being recorded')
                  : tr('Enable for bug reports'),
              value: settings.detailedLogging,
              onChanged: controller.setDetailedLogging,
            ),
          ],
        ),
        SettingsSectionHeader(tr('Privacy')),
        SettingsSearchTarget(
          label: tr('Your data'),
          child: SettingsInfoCard(
            icon: CupertinoIcons.lock,
            title: tr('Your data stays on this device'),
            message: tr(
              'No account, no uploads and no tracking. Playback works '
              'offline.',
            ),
          ),
        ),
        SettingsSearchTarget(
          label: tr('Network use'),
          child: SettingsInfoCard(
            icon: CupertinoIcons.globe,
            title: tr('Network use'),
            message: [
              if (updates)
                tr(
                  'The update check, which sends nothing about you or your '
                  'library.',
                ),
              if (android)
                tr(
                  'The extensions you turn on: what you search for or play '
                  'with them, and the lyrics and covers they look up, goes '
                  'to the services they use.',
                )
              else if (!updates)
                tr('None. This build makes no network requests.'),
            ].join('\n\n'),
          ),
        ),
      ],
    );
  }
}

/// Takes the downloads off the history whose files are gone.
class _CleanupItem extends ConsumerStatefulWidget {
  const _CleanupItem();

  @override
  ConsumerState<_CleanupItem> createState() => _CleanupItemState();
}

class _CleanupItemState extends ConsumerState<_CleanupItem> {
  bool _busy = false;

  Future<void> _cleanUp() async {
    setState(() => _busy = true);
    final removed = await ref
        .read(extensionControllerProvider.notifier)
        .cleanUpDownloads();
    if (!mounted) return;
    setState(() => _busy = false);
    showSettingsMessage(context, switch (removed) {
      0 => tr('No orphaned entries found'),
      1 => tr('Removed 1 orphaned entry from history'),
      _ => tr('Removed {removed} orphaned entries from history', {
        'removed': removed,
      }),
    });
  }

  @override
  Widget build(BuildContext context) => SettingsItem(
    title: tr('Cleanup Orphaned Downloads'),
    subtitle: tr('Remove history entries for files that no longer exist'),
    showChevron: false,
    busy: _busy,
    onTap: _cleanUp,
  );
}
