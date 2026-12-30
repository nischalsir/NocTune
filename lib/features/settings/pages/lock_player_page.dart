// From Mornye (lib/screens/settings/lock_player_settings_page.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune: phones only,
// without moving covers.

import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/tr.dart';
import '../../../third_party/mornye/lock_player/lock_player_look.dart';
import '../../../third_party/mornye/settings_rows.dart';
import '../../lock_player/lock_player_service.dart';
import '../settings_actions.dart';
import '../settings_controller.dart';
import '../settings_page_frame.dart';

/// The player over the phone's lock screen.
class LockPlayerSettingsPage extends ConsumerStatefulWidget {
  const LockPlayerSettingsPage({super.key});

  @override
  ConsumerState<LockPlayerSettingsPage> createState() =>
      _LockPlayerSettingsPageState();
}

class _LockPlayerSettingsPageState extends ConsumerState<LockPlayerSettingsPage>
    with WidgetsBindingObserver {
  LockPlayerPermission? _permission;

  LockPlayerService get _service => ref.read(lockPlayerProvider);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_check());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Back from Android's page, where the permission may have changed.
    if (state == AppLifecycleState.resumed) unawaited(_check());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<LockPlayerPermission> _check() async {
    final permission = await _service.permission();
    if (mounted && permission != _permission) {
      setState(() => _permission = permission);
    }
    return permission;
  }

  void _set(LockPlayerLook look) =>
      ref.read(settingsProvider.notifier).setLockPlayer(look);

  Future<void> _turn(bool on) async {
    if (on && !(await _check()).allowed) {
      if (!mounted) return;
      final goes = await confirmSetting(
        context,
        title: tr('Let NocTune show on the lock screen?'),
        message: [
          tr(
            'Android asks for one permission: “Display over other apps”. On the '
            'next page, find NocTune and turn it on. NocTune uses it only '
            'for this player.',
          ),
        ],
        confirm: tr('Open Settings'),
        destructive: false,
      );
      if (!goes) return;
      unawaited(_service.askPermission());
    }
    if (!mounted) return;
    _set(ref.read(settingsProvider).lockPlayer.copyWith(enabled: on));
  }

  @override
  Widget build(BuildContext context) {
    final look = ref.watch(settingsProvider.select((s) => s.lockPlayer));
    final permission = _permission;

    return SettingsPageFrame(
      title: tr('Lock screen'),
      children: [
        SettingsReveal(
          visible: look.enabled && permission?.allowed == false,
          child: SettingsInfoCard(
            icon: CupertinoIcons.shield,
            tone: SettingsInfoTone.warning,
            title: tr('Permission needed'),
            message: tr(
              'Turn on “Display over other apps” for NocTune. Until then '
              'the player stays off the lock screen.',
            ),
            action: FilledButton.tonal(
              onPressed: _service.askPermission,
              child: Text(tr('Open Settings')),
            ),
          ),
        ),
        const SizedBox(height: 8),
        SettingsGroup(
          children: [
            SettingsSwitchItem(
              title: tr('Show on the lock screen'),
              subtitle: tr(
                "Swipe up to unlock, down for the phone's own lock screen",
              ),
              value: look.enabled,
              onChanged: (on) => unawaited(_turn(on)),
            ),
            SettingsSegmentedRow(
              title: tr('Look'),
              labels: [tr('Clock'), tr('Cover'), tr('Lyrics')],
              selectedIndex: look.style.index,
              onChanged: (index) =>
                  _set(look.copyWith(style: LockPlayerStyle.values[index])),
            ),
            SettingsSwitchItem(
              title: tr('Show while paused'),
              value: look.whilePaused,
              onChanged: (on) => _set(look.copyWith(whilePaused: on)),
            ),
            SettingsSwitchItem(
              title: tr('Skip by swiping'),
              value: look.swipeSkips,
              onChanged: (on) => _set(look.copyWith(swipeSkips: on)),
            ),
          ],
        ),
        // Some makers add a permission of their own that no app can read.
        SettingsReveal(
          visible: look.enabled && (permission?.maker ?? false),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SettingsSectionHeader(tr('Does it not show up?')),
              SettingsGroup(
                children: [
                  SettingsItem(
                    title: tr('Allow “Show on lock screen”'),
                    subtitle: tr(
                      'This phone has one more permission for it, under the '
                      "app's permissions",
                    ),
                    onTap: _service.openAppInfo,
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}
