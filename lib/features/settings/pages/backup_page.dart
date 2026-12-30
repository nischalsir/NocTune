// From Mornye (lib/screens/settings/backup_restore_page.dart and
// lib/widgets/backup_restore_flow.dart), https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for what NocTune keeps.

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/app_log.dart';
import '../../../core/tr.dart';
import '../../../third_party/mornye/auto_backup.dart';
import '../../../third_party/mornye/settings_rows.dart';
import '../auto_backup_controller.dart';
import '../backup.dart';
import '../restore_backup.dart';
import '../settings_page_frame.dart';

/// Takes what the user made of the app to another phone, or back.
class BackupPage extends ConsumerStatefulWidget {
  const BackupPage({super.key});

  @override
  ConsumerState<BackupPage> createState() => _BackupPageState();
}

enum _Work { saving, restoring }

class _BackupPageState extends ConsumerState<BackupPage> {
  var _parts = BackupPart.values.toSet();
  bool _secrets = false;
  _Work? _work;

  Future<void> _during(_Work work, Future<String?> Function() run) async {
    setState(() => _work = work);
    String? message;
    try {
      message = await run();
    } on NotABackupException {
      message = tr('This file is not a valid NocTune backup');
    } on Exception catch (error) {
      AppLog.instance.error('Backup', error);
      message = work == _Work.saving
          ? tr('Failed to create backup')
          : tr('Failed to restore backup');
    }
    if (!mounted) return;
    setState(() => _work = null);
    if (message != null) showSettingsMessage(context, message);
  }

  Future<void> _create() => _during(_Work.saving, () async {
    final service = ref.read(backupServiceProvider);
    final bytes = await service.write(_parts, secrets: _secrets);
    return await service.save(bytes) ? tr('Backup created') : null;
  });

  Future<void> _restore() =>
      _during(_Work.restoring, () => restoreBackupFile(context, ref));

  Widget _part(String title, String? subtitle, Set<BackupPart> parts) =>
      SettingsSwitchItem(
        title: title,
        subtitle: subtitle,
        value: _parts.containsAll(parts),
        onChanged: _work != null
            ? null
            : (on) => setState(() {
                _parts = on ? _parts.union(parts) : _parts.difference(parts);
                if (!_parts.contains(BackupPart.extensions)) _secrets = false;
              }),
      );

  @override
  Widget build(BuildContext context) {
    final idle = _work == null;
    final android = defaultTargetPlatform == TargetPlatform.android;
    final extensions = _parts.contains(BackupPart.extensions);
    const settings = {BackupPart.settings, BackupPart.profile};
    return SettingsPageFrame(
      title: tr('Backup & Restore'),
      children: [
        SettingsSectionHeader(tr('Create backup')),
        SettingsGroup(
          children: [
            SettingsItem(
              title: tr('Settings only'),
              onTap: idle
                  ? () => setState(() {
                      _parts = settings;
                      _secrets = false;
                    })
                  : null,
            ),
            _part(
              tr('App settings'),
              tr('With your profile, theme, equalizer and lyrics timing'),
              settings,
            ),
            if (android)
              _part(tr('Download history'), null, const {BackupPart.downloads}),
            _part(
              tr('Library collections'),
              tr('Liked songs, wishlist, playlists and playlist covers.'),
              const {BackupPart.collections},
            ),
            _part(
              tr('Listening history and recommendations'),
              tr(
                'Listening statistics and what autoplay, mixes and '
                'recommendations learned from your listening',
              ),
              const {BackupPart.history},
            ),
            if (android) ...[
              _part(tr('Extensions and their settings'), null, const {
                BackupPart.extensions,
              }),
              SettingsSwitchItem(
                title: tr('Include extension credentials'),
                subtitle: [
                  tr(
                    'Tokens and API keys from extensions will be saved into the '
                    'backup file. Keep the file private. When off, you '
                    're-enter them after restoring.',
                  ),
                  if (!extensions)
                    tr('Used only while Extensions and their settings is on.'),
                ].join('\n\n'),
                value: _secrets,
                onChanged: idle && extensions
                    ? (on) => setState(() => _secrets = on)
                    : null,
              ),
            ],
            SettingsDimmed(
              enabled: _parts.isNotEmpty,
              child: SettingsItem(
                title: tr('Create backup file'),
                subtitle: _parts.isEmpty
                    ? tr('Select at least one category to create a backup.')
                    : tr(
                        'Save the selected categories to a backup file. Audio '
                        'files are not included.',
                      ),
                busy: _work == _Work.saving,
                onTap: idle && _parts.isNotEmpty ? _create : null,
              ),
            ),
          ],
        ),
        SettingsSectionHeader(tr('Restore backup')),
        SettingsGroup(
          children: [
            SettingsItem(
              title: tr('Choose backup file'),
              subtitle: tr(
                'Pick a backup file to restore your data. This replaces the '
                'current settings on this device; liked songs, playlists and '
                'plays are added. Scan your music first, so its songs are '
                'found.',
              ),
              busy: _work == _Work.restoring,
              onTap: idle ? _restore : null,
            ),
          ],
        ),
        if (android) const _AutoBackupSection(),
      ],
    );
  }
}

/// Backups that save themselves to a folder of the user's.
class _AutoBackupSection extends ConsumerWidget {
  const _AutoBackupSection();

  static String _status(AutoBackupState auto) {
    if (auto.running) return tr('Saving a backup now');
    final last = auto.lastSuccess == null
        ? null
        : DateFormat.yMMMd().add_jm().format(auto.lastSuccess!);
    final error = switch (auto.error) {
      null => null,
      AutoBackupState.folderUnavailable => tr(
        'Last try failed: the backup folder could not be reached. Choose it '
        'again.',
      ),
      _ => tr('Last try failed. The log has the reason.'),
    };
    if (error == null) {
      return last ??
          tr(
            'None yet. A backup is saved when the app is opened and one is due.',
          );
    }
    return last == null
        ? error
        : tr('{error}\nPrevious backup: {last}', {
            'error': error,
            'last': last,
          });
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auto = ref.watch(autoBackupProvider);
    final controller = ref.read(autoBackupProvider.notifier);
    Future<void> choose(Future<void> Function() change) async {
      try {
        await change();
      } on PlatformException catch (error) {
        AppLog.instance.error('Backup', error);
        if (context.mounted) {
          showSettingsMessage(context, tr('That folder can’t be used.'));
        }
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsSectionHeader(tr('Automatic backup')),
        SettingsGroup(
          children: [
            SettingsSwitchItem(
              title: tr('Back up automatically'),
              subtitle: tr(
                'Saves a backup to a folder you choose. Backups in a folder '
                'outside the app are kept when the app is removed or '
                'reinstalled.',
              ),
              value: auto.enabled,
              onChanged: (on) => choose(() => controller.setEnabled(on)),
            ),
            SettingsReveal(
              visible: auto.enabled,
              child: SettingsItem(
                title: tr('Backup folder'),
                subtitle: auto.folderName.isEmpty
                    ? tr('Not chosen')
                    : auto.folderName,
                onTap: () => choose(controller.pickFolder),
              ),
            ),
            SettingsReveal(
              visible: auto.enabled,
              child: SettingsSegmentedRow(
                title: tr('How often'),
                subtitle: tr(
                  'The newest 3 automatic backups are kept and older ones '
                  'deleted. Other files in the folder are never touched.',
                ),
                labels: [tr('Daily'), tr('Weekly')],
                selectedIndex: auto.frequency.index,
                onChanged: (index) =>
                    controller.setFrequency(AutoBackupFrequency.values[index]),
              ),
            ),
            SettingsReveal(
              visible: auto.enabled,
              child: SettingsItem(
                title: tr('Last automatic backup'),
                subtitle: _status(auto),
                busy: auto.running,
              ),
            ),
          ],
        ),
      ],
    );
  }
}
