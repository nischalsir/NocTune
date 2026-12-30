// From Mornye (lib/services/auto_backup.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder. Changed for NocTune:
// NocTune's file names, and only folders picked on Android.

import 'dart:async';

import 'package:flutter/services.dart';

import '../../core/app_log.dart';
import '../../core/tr.dart';

/// How many automatic backups a folder keeps; older ones are deleted.
const autoBackupKeep = 3;

const autoBackupRetryDelay = Duration(hours: 1);

enum AutoBackupFrequency { daily, weekly }

final _autoBackupName = RegExp(r'^NocTune-auto-\d{4}-\d{2}-\d{2}-\d{4}\.json$');

String _two(int value) => value.toString().padLeft(2, '0');

/// The file name of an automatic backup made at [time], such as
/// `NocTune-auto-2026-12-09-0815.json`. Names sort in time order.
String autoBackupFileName(DateTime time) => tr(
  'NocTune-auto-{year}-{two}-'
  '{two2}-{two3}{two4}.json',
  {
    'year': time.year.toString().padLeft(4, '0'),
    'two': _two(time.month),
    'two2': _two(time.day),
    'two3': _two(time.hour),
    'two4': _two(time.minute),
  },
);

/// Whether [name] is an automatic backup's file name. Only these files are
/// ever deleted from the folder.
bool isAutoBackupFileName(String name) => _autoBackupName.hasMatch(name);

/// The automatic backups among [names] beyond the newest [keep], oldest
/// first. Every other file is left out.
List<String> autoBackupsToDelete(
  Iterable<String> names, {
  int keep = autoBackupKeep,
}) {
  final ours = names.where(isAutoBackupFileName).toSet().toList()..sort();
  if (ours.length <= keep) return const [];
  return ours.sublist(0, ours.length - keep);
}

/// Whether an automatic backup is due at [now]: daily once the calendar day
/// changed since [lastSuccess], weekly after seven days. A failed attempt
/// after the last success waits [autoBackupRetryDelay].
bool autoBackupDue({
  required AutoBackupFrequency frequency,
  required DateTime now,
  DateTime? lastSuccess,
  DateTime? lastAttempt,
}) {
  if (lastAttempt != null &&
      (lastSuccess == null || lastAttempt.isAfter(lastSuccess)) &&
      !now.isBefore(lastAttempt) &&
      now.difference(lastAttempt) < autoBackupRetryDelay) {
    return false;
  }
  if (lastSuccess == null) return true;
  // Calendar days from local dates; UTC midnights avoid daylight saving gaps.
  final days = DateTime.utc(now.year, now.month, now.day)
      .difference(
        DateTime.utc(lastSuccess.year, lastSuccess.month, lastSuccess.day),
      )
      .inDays;
  // A clock set back makes the last backup look newer than now.
  if (days < 0) return true;
  return days >= (frequency == AutoBackupFrequency.weekly ? 7 : 1);
}

/// The folders automatic backups go to, picked with lasting access.
class AutoBackupFolders {
  const AutoBackupFolders();

  static const _channel = MethodChannel('noctune/backup_folder');

  /// Has the user pick a folder. Null if they backed out.
  Future<({String folder, String name})?> pick() async {
    final picked = await _channel.invokeMapMethod<String, String>('pick');
    return picked == null
        ? null
        : (folder: picked['folder']!, name: picked['name']!);
  }

  /// The names of the files directly in [folder].
  Future<List<String>> list(String folder) async =>
      (await _channel.invokeListMethod<String>('list', {'folder': folder}))!;

  /// Saves [bytes] in [folder] as [name].
  Future<void> put(String folder, String name, Uint8List bytes) => _channel
      .invokeMethod('put', {'folder': folder, 'name': name, 'bytes': bytes});

  /// Deletes the file [name], as listed by [list].
  Future<void> delete(String folder, String name) =>
      _channel.invokeMethod('delete', {'folder': folder, 'name': name});
}

/// What the user chose, and how the last backup went.
class AutoBackupState {
  const AutoBackupState({
    this.enabled = false,
    this.frequency = AutoBackupFrequency.daily,
    this.folder = '',
    this.folderName = '',
    this.lastSuccess,
    this.lastAttempt,
    this.error,
    this.running = false,
  });

  final bool enabled;
  final AutoBackupFrequency frequency;
  final String folder;
  final String folderName;
  final DateTime? lastSuccess;
  final DateTime? lastAttempt;

  /// Why the last attempt failed; null after a success.
  final String? error;
  final bool running;

  /// [error] when the folder itself could not be reached.
  static const folderUnavailable = 'folder_unavailable';
}

/// Saves a backup to the chosen folder when one is due, after startup and
/// on returning to the foreground.
class AutoBackupRunner {
  AutoBackupRunner({
    required this.state,
    required this.finished,
    required this.setRunning,
    required this.writeBackup,
    this.folders = const AutoBackupFolders(),
    this.clock = DateTime.now,
  });

  final AutoBackupState Function() state;

  /// Told when an attempt ended, and why it failed if it did.
  final void Function(DateTime at, String? error) finished;
  final void Function(bool running) setRunning;
  final Future<Uint8List> Function() writeBackup;
  final AutoBackupFolders folders;
  final DateTime Function() clock;

  Future<void>? _running;

  /// Runs a due backup; a run already going is joined, not repeated.
  Future<void> check() =>
      _running ??= _run().whenComplete(() => _running = null);

  Future<void> _run() async {
    final now = state();
    final folder = now.folder;
    final started = clock();
    if (!now.enabled ||
        folder.isEmpty ||
        !autoBackupDue(
          frequency: now.frequency,
          now: started,
          lastSuccess: now.lastSuccess,
          lastAttempt: now.lastAttempt,
        )) {
      return;
    }
    setRunning(true);
    String? failure;
    try {
      // Listing first proves the folder is reachable before writing.
      await folders.list(folder);
      await folders.put(
        folder,
        autoBackupFileName(started),
        await writeBackup(),
      );
      for (final old in autoBackupsToDelete(await folders.list(folder))) {
        await folders.delete(folder, old);
      }
      AppLog.instance.info('Backup', 'Automatic backup saved');
    } catch (error) {
      failure =
          error is PlatformException &&
              error.code == AutoBackupState.folderUnavailable
          ? AutoBackupState.folderUnavailable
          : '$error';
      AppLog.instance.warning('Backup', 'Automatic backup failed: $error');
    }
    finished(started, failure);
  }
}
