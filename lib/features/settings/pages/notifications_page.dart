// The rows are as in Mornye (lib/screens/settings/outside_settings_page.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune: podcasts are left
// out, and whether Android allows notifications is said.

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../core/tr.dart';
import '../../../third_party/mornye/material/look_icon.dart';
import '../../../third_party/mornye/outside/outside_look.dart';
import '../../../third_party/mornye/settings_rows.dart';
import '../settings_controller.dart';
import '../settings_page_frame.dart';

/// Whether Android lets NocTune show its playback notification. Null when it
/// can't be told.
final notificationAccessProvider = FutureProvider.autoDispose<bool?>((
  ref,
) async {
  try {
    return (await Permission.notification.status).isGranted;
  } on Exception {
    return null;
  }
});

const _screen = OptionalMethodChannel('noctune/screen');

/// How the app looks outside its window, and which notices it sends.
class NotificationsPage extends ConsumerStatefulWidget {
  const NotificationsPage({super.key});

  @override
  ConsumerState<NotificationsPage> createState() => _NotificationsPageState();
}

class _NotificationsPageState extends ConsumerState<NotificationsPage> {
  // Back from Android's settings, where it may have been changed.
  late final _lifecycle = AppLifecycleListener(
    onResume: () => ref.invalidate(notificationAccessProvider),
  );

  @override
  void initState() {
    super.initState();
    _lifecycle;
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _allow() async {
    final status = await Permission.notification.request();
    if (!status.isGranted) await openAppSettings();
    ref.invalidate(notificationAccessProvider);
  }

  @override
  Widget build(BuildContext context) {
    final allowed = ref.watch(notificationAccessProvider).value;
    final look = ref.watch(settingsProvider.select((s) => s.outsideLook));
    final updates = ref.watch(
      settingsProvider.select((s) => s.checkForUpdates),
    );
    final set = ref.read(settingsProvider.notifier).setOutsideLook;
    return SettingsPageFrame(
      title: tr('Notifications and widgets'),
      children: [
        const SizedBox(height: 8),
        SettingsGroup(
          children: [
            SettingsSegmentedRow(
              title: tr('Cover shape'),
              labels: [tr('Shapes'), tr('Rounded'), tr('Circle')],
              selectedIndex: look.cut.index,
              onChanged: (index) =>
                  set(look.copyWith(shape: OutsideShape.values[index])),
            ),
            SettingsSwitchItem(
              title: tr('Colors of the covers'),
              subtitle: tr('Progress takes its colors from the songs'),
              value: look.coverColors,
              onChanged: (on) => set(look.copyWith(coverColors: on)),
            ),
            SettingsSwitchItem(
              title: tr('Covers in notifications'),
              subtitle: tr('Finished downloads show what they saved'),
              value: look.pictures,
              onChanged: (on) => set(look.copyWith(pictures: on)),
            ),
            SettingsSegmentedRow(
              title: tr('Count while downloading'),
              subtitle: tr('In the status bar, from Android 16 on'),
              labels: [tr('Songs'), tr('Percent'), tr('Off')],
              selectedIndex: look.count.index,
              onChanged: (index) =>
                  set(look.copyWith(count: OutsideCount.values[index])),
            ),
          ],
        ),
        SettingsSectionHeader(tr('Notify me about')),
        SettingsGroup(
          children: [
            SettingsSwitchItem(
              title: tr('Finished downloads'),
              value: look.downloads,
              onChanged: (on) => set(look.copyWith(downloads: on)),
            ),
            SettingsSwitchItem(
              title: tr('New songs in the Library'),
              value: look.library,
              onChanged: (on) => set(look.copyWith(library: on)),
            ),
            SettingsSwitchItem(
              title: tr('New versions of NocTune'),
              subtitle: updates
                  ? null
                  : tr('Turn on “Check for Updates” first'),
              value: look.versions && updates,
              onChanged: updates
                  ? (on) => set(look.copyWith(versions: on))
                  : null,
            ),
          ],
        ),
        SettingsSectionHeader(tr('Widgets')),
        SettingsGroup(
          children: [
            SettingsItem(
              title: tr('Customize player widget'),
              subtitle: tr(
                'Change the theme, layout, transparency and artist name on '
                'your home screen',
              ),
              onTap: () => _screen.invokeMethod<void>('setUpWidget', false),
            ),
            SettingsItem(
              title: tr('Customize downloads widget'),
              subtitle: tr('Change the theme, colors and transparency'),
              onTap: () => _screen.invokeMethod<void>('setUpWidget', true),
            ),
          ],
        ),
        SettingsSectionHeader(tr('Android')),
        SettingsGroup(
          children: [
            SettingsItem(
              title: tr('Playback notification'),
              subtitle: switch (allowed) {
                true => tr(
                  'On. Controls show in the shade and on the lock screen.',
                ),
                false => tr('Off. Tap to allow controls in the shade.'),
                null => tr('Android didn’t say whether it is allowed.'),
              },
              trailing: allowed ?? false
                  ? LookIcon(
                      CupertinoIcons.check_mark,
                      size: 20,
                      color: Theme.of(context).colorScheme.primary,
                    )
                  : null,
              onTap: allowed ?? false ? null : _allow,
            ),
            SettingsItem(
              title: tr('Android’s settings for NocTune'),
              subtitle: tr('Notifications and permissions'),
              onTap: openAppSettings,
            ),
          ],
        ),
      ],
    );
  }
}
