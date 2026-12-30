import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../../app/providers.dart';
import '../../../core/app_log.dart';
import '../../../core/tr.dart';
import '../../settings/settings_controller.dart';
import '../library_folders.dart';
import 'discovered_file.dart';
import 'library_permission.dart';
import 'library_scanner.dart';
import 'library_sources.dart';

sealed class ScanState {
  const ScanState();
}

class ScanIdle extends ScanState {
  const ScanIdle([this.lastScan]);

  /// Result of the most recent scan in this session, if there was one.
  final ScanSummary? lastScan;
}

class ScanRunning extends ScanState {
  const ScanRunning(
    this.processed,
    this.total, {
    this.file,
    this.paused = false,
    this.folder,
  });

  final int processed;

  /// Files to read; 0 while the device is still being searched.
  final int total;

  /// The name of the file read last.
  final String? file;
  final bool paused;

  /// The one folder that is looked through, or null for all of them.
  final String? folder;

  /// How far it is, from 0 to 1; null where that can't be told yet.
  double? get progress => total == 0 ? null : processed / total;

  ScanRunning _held(bool paused) =>
      ScanRunning(processed, total, file: file, paused: paused, folder: folder);
}

class ScanNeedsPermission extends ScanState {
  const ScanNeedsPermission({required this.permanentlyDenied});

  final bool permanentlyDenied;
}

class ScanFailed extends ScanState {
  const ScanFailed(this.message);

  final String message;
}

final libraryPermissionProvider = Provider<LibraryPermission>(
  (ref) => const LibraryPermission(),
);

final libraryScannerProvider = Provider<LibraryScanner>((ref) {
  final paths = ref.watch(appPathsProvider);
  return LibraryScanner(
    repository: ref.watch(libraryRepositoryProvider),
    sources: [
      if (Platform.isAndroid) const MediaStoreSource(),
      DirectorySource(Directory(paths.musicDir)),
    ],
    artworkDir: paths.artworkDir,
    shrinkArtwork: shrinkArtworkOnPlatform,
  );
});

/// Runs library scans and file imports, and reports their progress.
class ScanController extends Notifier<ScanState> {
  @override
  ScanState build() => const ScanIdle();

  static const _lastScanKey = 'last_library_scan';

  /// When a scan last went through the whole device, or null.
  DateTime? get lastScanAt {
    final at = ref.read(sharedPreferencesProvider).getInt(_lastScanKey);
    return at == null ? null : DateTime.fromMillisecondsSinceEpoch(at);
  }

  /// Scans the device, asking for storage access first if needed. With
  /// [full], files that haven't changed are read again too. [folder] keeps to
  /// that one folder.
  Future<void> scan({bool full = false, String? folder}) async {
    if (state is ScanRunning) return;
    final access = await ref.read(libraryPermissionProvider).request();
    if (access != LibraryAccess.granted) {
      state = ScanNeedsPermission(
        permanentlyDenied: access == LibraryAccess.permanentlyDenied,
      );
      return;
    }
    await _run(full: full, folder: folder);
  }

  void pause() {
    final running = state;
    if (running is! ScanRunning) return;
    ref.read(libraryScannerProvider).pause();
    state = running._held(true);
  }

  void resume() {
    final running = state;
    if (running is! ScanRunning) return;
    ref.read(libraryScannerProvider).resume();
    state = running._held(false);
  }

  /// Forgets when the device was last looked through.
  Future<void> forgetLastScan() async {
    await ref.read(sharedPreferencesProvider).remove(_lastScanKey);
    if (state is! ScanRunning) state = const ScanIdle();
  }

  /// Picks up new and changed files at launch, as often as the user wants,
  /// but only if access was already granted: the app never opens with a
  /// permission prompt.
  Future<void> refreshIfPermitted() async {
    if (state is ScanRunning) return;
    final autoScan = ref.read(settingsProvider).autoScan;
    if (!autoScan.isDue(lastScanAt, DateTime.now())) return;
    final access = await ref.read(libraryPermissionProvider).check();
    if (access == LibraryAccess.granted) await _run();
  }

  void cancel() => ref.read(libraryScannerProvider).cancel();

  /// Lets the user pick audio files and copies them into the app's music
  /// folder. The originals are left where they are.
  Future<void> importFiles() async {
    if (state is ScanRunning) return;
    final picked = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: kAudioExtensions.toList(),
    );
    if (picked.isEmpty) return;

    final musicDir = Directory(ref.read(appPathsProvider).musicDir)
      ..createSync(recursive: true);
    try {
      for (final file in picked) {
        final source = file.path;
        if (source == null) continue;
        await copyInto(musicDir, File(source), file.name);
      }
    } on FileSystemException catch (error) {
      state = ScanFailed(
        tr("Couldn't import: {error}", {'error': error.message}),
      );
      return;
    }
    await FilePicker.clearTemporaryFiles();
    await _run();
  }

  Future<void> _run({bool full = false, String? folder}) async {
    state = ScanRunning(0, 0, folder: folder);
    final folders = ref.read(libraryFoldersProvider.notifier);
    try {
      final summary = await ref
          .read(libraryScannerProvider)
          .scan(
            full: full,
            within: folder,
            reads: folders.shows,
            onProgress: (progress) => state = ScanRunning(
              progress.processed,
              progress.total,
              file: progress.file,
              paused: switch (state) {
                ScanRunning(:final paused) => paused,
                _ => false,
              },
              folder: folder,
            ),
          );
      await folders.apply();
      if (!summary.cancelled) {
        folders.scanned(folder);
      }
      if (!summary.cancelled && folder == null) {
        await ref
            .read(sharedPreferencesProvider)
            .setInt(_lastScanKey, DateTime.now().millisecondsSinceEpoch);
      }
      AppLog.instance.info(
        'Library',
        'Scan ${summary.cancelled ? 'cancelled' : 'finished'}: '
            '${summary.total} files, ${summary.scanned} read, '
            '${summary.removed} removed',
      );
      state = ScanIdle(summary);
    } on PlatformException catch (error) {
      state = error.code == 'permission_denied'
          ? const ScanNeedsPermission(permanentlyDenied: false)
          : ScanFailed(
              error.message ?? tr("The device's music couldn't be read."),
            );
      AppLog.instance.error('Library', 'Scan stopped: ${error.message}');
    } on FileSystemException catch (error) {
      state = ScanFailed(tr("Scan stopped: {error}", {'error': error.message}));
      AppLog.instance.error('Library', 'Scan stopped: ${error.message}');
    } on Object catch (error) {
      // Whatever it was, it must not leave the scan running for good.
      state = ScanFailed(tr('The scan stopped. Please try again.'));
      AppLog.instance.error('Library', 'Scan stopped: $error');
    }
  }
}

/// Copies [source] into [folder] as [name]. A different file there with that
/// name stays: the new one gets a number after its name.
@visibleForTesting
Future<void> copyInto(Directory folder, File source, String name) async {
  var target = File(p.join(folder.path, name));
  final length = await source.length();
  for (var copy = 2; target.existsSync(); copy++) {
    // The same file, imported once more.
    if (target.lengthSync() == length) return;
    target = File(
      p.join(
        folder.path,
        '${p.basenameWithoutExtension(name)} ($copy)${p.extension(name)}',
      ),
    );
  }
  await source.copy(target.path);
}

final scanControllerProvider = NotifierProvider<ScanController, ScanState>(
  ScanController.new,
);
