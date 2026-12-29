import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/app_log.dart';
import '../../../core/widgets/pill_button.dart';
import '../../../third_party/mornye/auto_backup.dart';
import '../../../third_party/mornye/settings_rows.dart';
import '../auto_backup_controller.dart';
import '../backup.dart';
import '../settings_actions.dart';
import '../settings_page_frame.dart';

/// Takes what the user made of the app to another phone, or back.
class BackupPage extends ConsumerStatefulWidget {
  const BackupPage({super.key});

  @override
  ConsumerState<BackupPage> createState() => _BackupPageState();
}

enum _Work { saving, restoring }

class _BackupPageState extends ConsumerState<BackupPage> {
  final _parts = BackupPart.values.toSet();
  _Work? _work;

  Future<void> _during(_Work work, Future<String?> Function() run) async {
    setState(() => _work = work);
    String? message;
    try {
      message = await run();
    } on NotABackupException {
      message = 'That file isn’t a NocTune backup, or a newer NocTune made it.';
    } on Exception catch (error) {
      AppLog.instance.error('Backup', error);
      message = work == _Work.saving
          ? 'The backup couldn’t be saved.'
          : 'The backup couldn’t be restored.';
    }
    if (!mounted) return;
    setState(() => _work = null);
    if (message != null) showSettingsMessage(context, message);
  }

  Future<void> _create() => _during(_Work.saving, () async {
    final service = ref.read(backupServiceProvider);
    return await service.save(await service.write(_parts))
        ? 'Backup saved.'
        : null;
  });

  Future<void> _restore() => _during(_Work.restoring, () async {
    final service = ref.read(backupServiceProvider);
    final bytes = await service.pick();
    if (bytes == null) return null;
    final (:data, :parts) = BackupService.read(bytes);
    if (!mounted) return null;
    final confirmed = await confirmSetting(
      context,
      title: 'Restore this backup?',
      message: [
        'It holds: '
            '${parts.map((part) => part.title.toLowerCase()).join(', ')}.',
        if (parts.contains(BackupPart.settings) ||
            parts.contains(BackupPart.profile))
          'The settings and profile in it take the place of the ones here.',
        if (parts.contains(BackupPart.collections) ||
            parts.contains(BackupPart.history))
          'Favourites, playlists and plays are added to what is here; '
              'nothing is removed.',
      ],
      confirm: 'Restore',
      destructive: false,
    );
    if (!confirmed) return null;
    final missing = await service.restore(data);
    return switch (missing) {
      0 => 'Backup restored.',
      1 => 'Backup restored. 1 song in it isn’t in this library.',
      _ => 'Backup restored. $missing songs in it aren’t in this library.',
    };
  });

  @override
  Widget build(BuildContext context) {
    final idle = _work == null;
    return SettingsPageFrame(
      title: 'Backup & restore',
      children: [
        const SettingsSectionHeader('Create backup'),
        SettingsGroup(
          children: [
            for (final part in BackupPart.values)
              SettingsSwitchItem(
                title: part.title,
                subtitle: part.about,
                value: _parts.contains(part),
                onChanged: idle
                    ? (on) => setState(
                        () => on ? _parts.add(part) : _parts.remove(part),
                      )
                    : null,
              ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: PillButton(
            icon: CupertinoIcons.square_arrow_down,
            label: _work == _Work.saving ? 'Saving…' : 'Create backup file',
            filled: true,
            onTap: idle && _parts.isNotEmpty ? _create : null,
          ),
        ),
        if (_parts.isEmpty)
          const SettingsInfoCard(
            message: 'Choose at least one part to create a backup.',
          ),
        const SettingsInfoCard(
          message:
              'The file is yours: NocTune saves it where you choose and sends '
              'it nowhere. Music files, extensions with their sign-ins, and '
              'pictures you gave to playlists are not in it.',
        ),
        const SettingsSectionHeader('Restore backup'),
        SettingsGroup(
          children: [
            SettingsItem(
              title: 'Restore from a file',
              subtitle:
                  'Scan your music first, so the songs in the backup are found',
              busy: _work == _Work.restoring,
              onTap: idle ? _restore : null,
            ),
          ],
        ),
        if (defaultTargetPlatform == TargetPlatform.android)
          const _AutoBackupSection(),
      ],
    );
  }
}

/// Backups that save themselves to a folder of the user's.
class _AutoBackupSection extends ConsumerWidget {
  const _AutoBackupSection();

  static String _status(AutoBackupState auto) {
    if (auto.running) return 'Saving a backup now';
    final last = auto.lastSuccess == null
        ? null
        : DateFormat.yMMMd().add_jm().format(auto.lastSuccess!);
    final error = switch (auto.error) {
      null => null,
      AutoBackupState.folderUnavailable =>
        'Last try failed: the backup folder could not be reached. Choose it '
            'again.',
      _ => 'Last try failed. The log has the reason.',
    };
    if (error == null) {
      return last ??
          'None yet. A backup is saved when the app is opened and one is due.';
    }
    return last == null ? error : '$error\nPrevious backup: $last';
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
          showSettingsMessage(context, 'That folder can’t be used.');
        }
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SettingsSectionHeader('Automatic backup'),
        SettingsGroup(
          children: [
            SettingsSwitchItem(
              title: 'Back up automatically',
              subtitle:
                  'Saves a backup to a folder you choose. Backups in a folder '
                  'outside the app are kept when the app is removed or '
                  'reinstalled.',
              value: auto.enabled,
              onChanged: (on) => choose(() => controller.setEnabled(on)),
            ),
            if (auto.enabled) ...[
              SettingsItem(
                title: 'Backup folder',
                subtitle: auto.folderName.isEmpty ? 'Chosen' : auto.folderName,
                onTap: () => choose(controller.pickFolder),
              ),
              SettingsSegmentedRow(
                title: 'How often',
                subtitle:
                    'The newest 3 automatic backups are kept and older ones '
                    'deleted. Other files in the folder are never touched.',
                labels: const ['Daily', 'Weekly'],
                selectedIndex: auto.frequency.index,
                onChanged: (index) =>
                    controller.setFrequency(AutoBackupFrequency.values[index]),
              ),
              SettingsItem(
                title: 'Last automatic backup',
                subtitle: _status(auto),
                busy: auto.running,
              ),
            ],
          ],
        ),
      ],
    );
  }
}
