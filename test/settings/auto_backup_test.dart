import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/features/settings/auto_backup_controller.dart';
import 'package:noctune/features/settings/backup.dart';
import 'package:noctune/features/settings/pages/backup_page.dart';
import 'package:noctune/third_party/mornye/auto_backup.dart';

import 'harness.dart';

class _Folders implements AutoBackupFolders {
  final files = <String>{'holiday.json'};
  bool gone = false;
  bool backsOut = false;

  @override
  Future<({String folder, String name})?> pick() async =>
      backsOut ? null : (folder: 'content://tree', name: 'Backups');

  @override
  Future<List<String>> list(String folder) async {
    if (gone) throw PlatformException(code: 'folder_unavailable');
    return files.toList();
  }

  @override
  Future<void> put(String folder, String name, Uint8List bytes) async =>
      files.add(name);

  @override
  Future<void> delete(String folder, String name) async => files.remove(name);
}

class _Backups extends Fake implements BackupService {
  @override
  Future<Uint8List> write(Set<BackupPart> parts, {bool secrets = false}) async {
    expect(parts, BackupPart.values.toSet());
    expect(secrets, isFalse);
    return Uint8List(3);
  }
}

void main() {
  test('is due on a new day, after a week, and an hour after failing', () {
    final now = DateTime(2026, 12, 29, 9);
    bool due(AutoBackupFrequency frequency, {DateTime? ok, DateTime? tried}) =>
        autoBackupDue(
          frequency: frequency,
          now: now,
          lastSuccess: ok,
          lastAttempt: tried,
        );
    const daily = AutoBackupFrequency.daily;
    const weekly = AutoBackupFrequency.weekly;
    expect(due(daily), isTrue);
    expect(due(daily, ok: DateTime(2026, 12, 29, 0, 5)), isFalse);
    expect(due(daily, ok: DateTime(2026, 12, 28, 23, 55)), isTrue);
    expect(due(weekly, ok: DateTime(2026, 12, 23)), isFalse);
    expect(due(weekly, ok: DateTime(2026, 12, 22)), isTrue);
    expect(due(daily, tried: DateTime(2026, 12, 29, 8, 30)), isFalse);
    expect(due(daily, tried: DateTime(2026, 12, 29, 7, 30)), isTrue);
    // The clock was set back.
    expect(due(weekly, ok: DateTime(2027)), isTrue);
  });

  test('only its own old files are ever deleted', () {
    expect(
      autoBackupsToDelete([
        'NocTune-auto-2026-12-01-0900.json',
        'NocTune-auto-2026-12-04-0900.json',
        'NocTune-auto-2026-12-03-0900.json',
        'NocTune-auto-2026-12-02-0900.json',
        'NocTune-backup-2026-01-01.json',
        'NocTune-auto-2026-11-01-0900 (1).json',
        'song.flac',
      ]),
      ['NocTune-auto-2026-12-01-0900.json'],
    );
  });

  testWidgets(
    'saves one as it is turned on, and says when the folder is gone',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final app = SettingsHarness();
      final folders = _Folders();
      await app.pump(
        tester,
        const BackupPage(),
        overrides: [
          autoBackupFoldersProvider.overrideWithValue(folders),
          backupServiceProvider.overrideWithValue(_Backups()),
        ],
      );
      AutoBackupState state() => app.container.read(autoBackupProvider);

      folders.backsOut = true;
      await tapText(tester, 'Back up automatically');
      expect(state().enabled, isFalse);

      folders.backsOut = false;
      await tapText(tester, 'Back up automatically');
      expect(state().enabled, isTrue);
      expect(folders.files, hasLength(2));
      expect(folders.files.where(isAutoBackupFileName), hasLength(1));
      expect(state().lastSuccess, isNotNull);
      await reveal(tester, find.text('Backups'));

      folders.gone = true;
      await tapText(tester, 'Backup folder');
      expect(state().error, AutoBackupState.folderUnavailable);
      await reveal(tester, find.textContaining('could not be reached'));
      debugDefaultTargetPlatformOverride = null;
    },
  );
}
