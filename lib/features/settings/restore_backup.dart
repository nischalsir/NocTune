// From Mornye (lib/widgets/backup_restore_flow.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for what NocTune keeps.

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/tr.dart';
import '../../core/widgets/noc_dialog.dart';
import '../../core/widgets/pill_button.dart';
import '../../third_party/mornye/material/look_icon.dart';
import '../../third_party/mornye/settings_rows.dart';
import '../extensions/extension_actions.dart';
import 'backup.dart';

/// Asks for a backup and puts what it holds in the app. The outcome in words,
/// or null when it was called off. [before] runs once the answer is yes, and
/// [onRestored] at the end.
Future<String?> restoreBackupFile(
  BuildContext context,
  WidgetRef ref, {
  Future<void> Function()? before,
  VoidCallback? onRestored,
}) async {
  final service = ref.read(backupServiceProvider);
  final bytes = await service.pick();
  if (bytes == null) return null;
  final data = BackupService.read(bytes).data;
  final contents = _contents(data);
  if (contents.isEmpty) return tr('This backup has nothing to restore.');
  if (!context.mounted || !await _confirm(context, contents)) return null;
  if (!context.mounted) return null;
  // A backup with downloads asks how to treat the current ones.
  var replace = false;
  if (data['downloads'] case [_, ...]) {
    final picked = await _chooseHistoryMode(context);
    if (picked == null) return null;
    replace = picked;
  }
  await before?.call();
  final result = await service.restore(data, replaceDownloads: replace);
  onRestored?.call();
  return [
    tr('Backup restored successfully'),
    if (result.missingSongs > 0)
      tr(
        "{count, plural, =1{1 song in it isn't in this library.} other{{count} songs in it aren't in this library.}}",
        {'count': result.missingSongs},
      ),
    if (result.failedExtensions > 0)
      tr(
        '{count, plural, =1{1 extension could not be reinstalled. Install it manually from the repo.} other{{count} extensions could not be reinstalled. Install them manually from the repo.}}',
        {'count': result.failedExtensions},
      ),
  ].join('\n');
}

/// What the backup holds, for the question before restoring it.
List<(IconData, String)> _contents(Map<String, Object?> data) {
  int length(Object? list) => list is List ? list.length : 0;
  final library = data['library'];
  final collections = library is Map && library['playlists'] is List;
  final downloads = length(data['downloads']);
  final extensions = length(data['extensions']);
  return [
    if (data['settings'] is Map) (CupertinoIcons.gear, tr('App settings')),
    if (data['profile'] is Map) (CupertinoIcons.person, tr('Profile')),
    if (downloads > 0)
      (
        CupertinoIcons.clock,
        tr('{count, plural, =1{1 history item} other{{count} history items}}', {
          'count': downloads,
        }),
      ),
    if (collections) ...[
      (
        CupertinoIcons.heart,
        tr('{count, plural, =1{1 liked song} other{{count} liked songs}}', {
          'count': length(library['favourites']),
        }),
      ),
      (
        CupertinoIcons.music_note_list,
        tr('{count, plural, =1{1 playlist} other{{count} playlists}}', {
          'count':
              length(library['playlists']) + length(data['smartPlaylists']),
        }),
      ),
    ],
    if (extensions > 0)
      (CupertinoIcons.square_stack_3d_up, extensionCount(extensions)),
    if (library is Map && library['plays'] is List)
      (CupertinoIcons.sparkles, tr('Listening history and recommendations')),
  ];
}

Future<bool> _confirm(
  BuildContext context,
  List<(IconData, String)> contents,
) async =>
    await showNocDialog<bool>(
      context,
      builder: (context) {
        final theme = Theme.of(context);
        return NocDialogCard(
          title: tr('Restore this backup?'),
          actions: [
            PillButton(
              label: tr('Restore'),
              destructive: true,
              onTap: () => Navigator.of(context).pop(true),
            ),
            PillButton(
              label: tr('Cancel'),
              onTap: () => Navigator.of(context).pop(false),
            ),
          ],
          children: [
            Text(
              tr(
                'Only the categories listed below will be restored. '
                'Categories not included in this backup will stay unchanged. '
                'Restoring can replace existing data and cannot be undone.',
              ),
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 16),
            Text(
              tr('Backup contents'),
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            for (final (icon, label) in contents)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  children: [
                    LookIcon(
                      icon,
                      size: 18,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(label, style: theme.textTheme.bodyMedium),
                    ),
                  ],
                ),
              ),
          ],
        );
      },
    ) ??
    false;

/// False to merge, true to replace, null when it was dismissed.
Future<bool?> _chooseHistoryMode(BuildContext context) => showNocDialog<bool>(
  context,
  builder: (context) => NocDialogCard(
    title: tr('Restore download history'),
    actions: [
      PillButton(label: tr('Cancel'), onTap: () => Navigator.of(context).pop()),
    ],
    children: [
      SettingsGroup(
        margin: EdgeInsets.zero,
        children: [
          SettingsChoiceItem(
            title: tr('Merge with current history'),
            subtitle: tr(
              'Your downloads stay. Entries that are also in the backup '
              "take the backup's details.",
            ),
            selected: true,
            onTap: () => Navigator.of(context).pop(false),
          ),
          SettingsChoiceItem(
            title: tr('Replace current history'),
            subtitle: tr(
              "Your download history is cleared and the backup's takes "
              'its place.',
            ),
            selected: false,
            onTap: () => Navigator.of(context).pop(true),
          ),
        ],
      ),
    ],
  ),
);
