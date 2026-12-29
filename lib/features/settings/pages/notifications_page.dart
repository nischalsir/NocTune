import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../third_party/mornye/settings_rows.dart';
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

/// The playback notification, which is the only one NocTune shows.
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
    return SettingsPageFrame(
      title: 'Notifications',
      children: [
        const SettingsSectionHeader('Playback'),
        SettingsGroup(
          children: [
            SettingsItem(
              title: 'Playback notification',
              subtitle: switch (allowed) {
                true =>
                  'On. Controls show in the shade and on the lock screen.',
                false => 'Off. Tap to allow controls in the shade.',
                null => 'Android didn’t say whether it is allowed.',
              },
              trailing: allowed ?? false
                  ? Icon(
                      CupertinoIcons.check_mark,
                      size: 20,
                      color: Theme.of(context).colorScheme.primary,
                    )
                  : null,
              onTap: allowed ?? false ? null : _allow,
            ),
            const SettingsItem(
              title: 'Android’s settings for NocTune',
              subtitle: 'Notifications and permissions',
              onTap: openAppSettings,
            ),
          ],
        ),
        const SettingsInfoCard(
          message:
              'NocTune shows no other notifications. Music plays the same '
              'with this one off.',
        ),
      ],
    );
  }
}
