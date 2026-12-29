import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../third_party/mornye/settings_rows.dart';
import '../../startup/startup_prompts.dart';
import '../settings_actions.dart';
import '../settings_controller.dart';
import '../settings_page_frame.dart';

const _screen = OptionalMethodChannel('noctune/screen');

/// How the app opens, its updates, and what leaves the device.
class AppPage extends ConsumerWidget {
  const AppPage({super.key});

  Future<void> _chooseTab(
    BuildContext context,
    WidgetRef ref,
    StartupTab selected,
  ) async {
    final chosen = await showSettingsChoices<StartupTab>(
      context,
      title: 'Open NocTune on',
      selected: selected,
      choices: [
        for (final tab in StartupTab.values)
          (
            value: tab,
            icon: switch (tab) {
              StartupTab.home => CupertinoIcons.house_fill,
              StartupTab.library => CupertinoIcons.square_stack_fill,
              StartupTab.search => CupertinoIcons.search,
            },
            title: tab.label,
            subtitle: null,
          ),
      ],
    );
    if (chosen != null) {
      ref.read(settingsProvider.notifier).setStartupTab(chosen);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final controller = ref.read(settingsProvider.notifier);
    final android = defaultTargetPlatform == TargetPlatform.android;
    final updates =
        ref.watch(updateServiceProvider).value?.isConfigured ?? false;
    return SettingsPageFrame(
      title: 'App',
      children: [
        const SettingsSectionHeader('Navigation'),
        SettingsGroup(
          children: [
            SettingsItem(
              title: 'Open NocTune on',
              subtitle: settings.startupTab.label,
              onTap: () => _chooseTab(context, ref, settings.startupTab),
            ),
            if (android)
              SettingsSwitchItem(
                title: 'Show the Repo tab',
                subtitle:
                    'Extensions stay as they are, and can be opened from '
                    'Settings',
                value: settings.showRepoTab,
                onChanged: controller.setShowRepoTab,
              ),
            if (android)
              SettingsItem(
                title: 'Home screen widget',
                subtitle: 'What plays, and its buttons, on your home screen',
                onTap: () => _screen.invokeMethod<void>('setUpWidget'),
              ),
          ],
        ),
        if (updates) ...[
          const SettingsSectionHeader('Updates'),
          SettingsGroup(
            children: [
              SettingsSwitchItem(
                title: 'Look for updates at launch',
                subtitle: 'NocTune asks before it opens the download page',
                value: settings.checkForUpdates,
                onChanged: controller.setCheckForUpdates,
              ),
              const CheckForUpdatesItem(),
            ],
          ),
        ],
        const SettingsSectionHeader('Privacy'),
        const SettingsSearchTarget(
          label: 'Your data',
          child: SettingsInfoCard(
            icon: CupertinoIcons.lock,
            title: 'Your data stays on this device',
            message:
                'No account, no uploads and no tracking. Playback works '
                'offline.',
          ),
        ),
        SettingsSearchTarget(
          label: 'Network use',
          child: SettingsInfoCard(
            icon: CupertinoIcons.globe,
            title: 'Network use',
            message: [
              if (updates)
                'The update check, which sends nothing about you or your '
                    'library.',
              if (android)
                'The extensions you turn on: what you search for or play '
                    'with them, and the lyrics and covers they look up, goes '
                    'to the services they use.'
              else if (!updates)
                'None. This build makes no network requests.',
            ].join('\n\n'),
          ),
        ),
      ],
    );
  }
}
