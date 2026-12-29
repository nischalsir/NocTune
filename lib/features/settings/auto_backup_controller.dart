import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart' show TargetPlatform;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../third_party/mornye/auto_backup.dart';
import 'backup.dart';

final autoBackupFoldersProvider = Provider<AutoBackupFolders>(
  (ref) => const AutoBackupFolders(),
);

final autoBackupProvider =
    NotifierProvider<AutoBackupController, AutoBackupState>(
      AutoBackupController.new,
    );

/// Keeps the choices for automatic backups. They stay on this phone: the
/// folder is only reachable from here, so no backup holds them.
class AutoBackupController extends Notifier<AutoBackupState> {
  static const _enabledKey = 'auto_backup_enabled';
  static const _weeklyKey = 'auto_backup_weekly';
  static const _folderKey = 'auto_backup_folder';
  static const _folderNameKey = 'auto_backup_folder_name';
  static const _successKey = 'auto_backup_success';
  static const _attemptKey = 'auto_backup_attempt';
  static const _errorKey = 'auto_backup_error';

  late final _runner = AutoBackupRunner(
    state: () => state,
    setRunning: (running) => state = _read(running: running),
    finished: _finished,
    writeBackup: () =>
        ref.read(backupServiceProvider).write(BackupPart.values.toSet()),
    folders: ref.read(autoBackupFoldersProvider),
  );

  @override
  AutoBackupState build() => _read();

  AutoBackupState _read({bool running = false}) {
    final preferences = ref.read(sharedPreferencesProvider);
    DateTime? time(String key) => switch (preferences.getInt(key)) {
      final at? => DateTime.fromMillisecondsSinceEpoch(at),
      null => null,
    };
    return AutoBackupState(
      enabled: preferences.getBool(_enabledKey) ?? false,
      frequency: preferences.getBool(_weeklyKey) ?? false
          ? AutoBackupFrequency.weekly
          : AutoBackupFrequency.daily,
      folder: preferences.getString(_folderKey) ?? '',
      folderName: preferences.getString(_folderNameKey) ?? '',
      lastSuccess: time(_successKey),
      lastAttempt: time(_attemptKey),
      error: preferences.getString(_errorKey),
      running: running,
    );
  }

  /// Saves a backup if one is due.
  Future<void> check() async {
    if (defaultTargetPlatform == TargetPlatform.android) await _runner.check();
  }

  /// Turning on without a folder asks for one first.
  Future<void> setEnabled(bool enabled) async {
    if (enabled && state.folder.isEmpty && !await pickFolder()) return;
    await ref.read(sharedPreferencesProvider).setBool(_enabledKey, enabled);
    state = _read(running: state.running);
    await check();
  }

  Future<void> setFrequency(AutoBackupFrequency frequency) async {
    await ref
        .read(sharedPreferencesProvider)
        .setBool(_weeklyKey, frequency == AutoBackupFrequency.weekly);
    state = _read(running: state.running);
    await check();
  }

  /// Asks for the folder; true once one is chosen. A new folder gets its
  /// first backup right away.
  Future<bool> pickFolder() async {
    final picked = await ref.read(autoBackupFoldersProvider).pick();
    if (picked == null) return false;
    final preferences = ref.read(sharedPreferencesProvider);
    await preferences.setString(_folderKey, picked.folder);
    await preferences.setString(_folderNameKey, picked.name);
    for (final key in [_successKey, _attemptKey, _errorKey]) {
      await preferences.remove(key);
    }
    state = _read(running: state.running);
    await check();
    return true;
  }

  void _finished(DateTime at, String? error) {
    final preferences = ref.read(sharedPreferencesProvider);
    preferences.setInt(_attemptKey, at.millisecondsSinceEpoch);
    if (error == null) {
      preferences
        ..setInt(_successKey, at.millisecondsSinceEpoch)
        ..remove(_errorKey);
    } else {
      preferences.setString(_errorKey, error);
    }
    state = _read();
  }
}
