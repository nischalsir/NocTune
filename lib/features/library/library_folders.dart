import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../app/providers.dart';
import '../../core/kept_options.dart';
import '../extensions/download_options.dart';

/// A place the library takes its music from.
@immutable
class LibraryFolder {
  const LibraryFolder(this.path, {this.enabled = true, this.scannedAt});

  /// Empty for the whole device.
  final String path;
  final bool enabled;
  final DateTime? scannedAt;

  bool get isWholeDevice => path.isEmpty;

  bool holds(String file) => isWholeDevice || p.isWithin(path, file);

  LibraryFolder copyWith({bool? enabled, DateTime? scannedAt}) => LibraryFolder(
    path,
    enabled: enabled ?? this.enabled,
    scannedAt: scannedAt ?? this.scannedAt,
  );
}

/// The places the library takes its music from: the whole device, and the
/// folders the listener named. Of two that hold a song, the inner one says
/// whether it is shown, so a folder can be left out of the device, or be all
/// there is of it.
class LibraryFolders extends Notifier<List<LibraryFolder>> {
  static const key = 'library_folders';

  @override
  List<LibraryFolder> build() {
    final folders = <LibraryFolder>[];
    try {
      final saved = jsonDecode(
        ref.watch(sharedPreferencesProvider).getString(key) ?? '[]',
      );
      for (final entry in saved as List<Object?>) {
        if (entry case {'path': final String path, 'on': final bool enabled}) {
          folders.add(
            LibraryFolder(
              path,
              enabled: enabled,
              scannedAt: switch (entry['scanned']) {
                final int ms => DateTime.fromMillisecondsSinceEpoch(ms),
                _ => null,
              },
            ),
          );
        }
      }
    } on Object {
      // Unreadable: back to the whole device.
      folders.clear();
    }
    return [
      if (!folders.any((folder) => folder.isWholeDevice))
        const LibraryFolder(''),
      ...folders,
    ];
  }

  /// Whether the song at [file] is shown. What was imported into the app or
  /// downloaded always is.
  bool shows(String file) {
    if (state.every((folder) => folder.enabled)) return true;
    if (p.isWithin(ref.read(appPathsProvider).musicDir, file)) return true;
    final downloads = ref.read(keptOptionsProvider).of(DownloadOptions.folder);
    if (downloads.isNotEmpty && p.isWithin(downloads, file)) return true;
    LibraryFolder? inner;
    for (final folder in state) {
      if (folder.holds(file) &&
          (inner == null || folder.path.length > inner.path.length)) {
        inner = folder;
      }
    }
    return inner?.enabled ?? false;
  }

  /// Has the library show what these folders say.
  Future<void> apply() => ref.read(libraryRepositoryProvider).showOnly(shows);

  Future<void> setEnabled(String path, {required bool enabled}) => _set([
    for (final folder in state)
      folder.path == path ? folder.copyWith(enabled: enabled) : folder,
  ]);

  /// Adds the folder at [path]. False if it is there already.
  Future<bool> add(String path) async {
    final added = p.normalize(path);
    if (state.any((folder) => folder.path == added)) return false;
    await _set([...state, LibraryFolder(added)]);
    return true;
  }

  Future<void> remove(String path) => _set([
    for (final folder in state)
      if (folder.path != path) folder,
  ]);

  /// Notes that [path], or with null everything shown, was just looked
  /// through.
  void scanned(String? path) {
    final now = DateTime.now();
    _keep([
      for (final folder in state)
        if (path == null ? folder.enabled : folder.path == path)
          folder.copyWith(scannedAt: now)
        else
          folder,
    ]);
  }

  Future<void> _set(List<LibraryFolder> folders) {
    _keep(folders);
    return apply();
  }

  void _keep(List<LibraryFolder> folders) {
    state = folders;
    ref
        .read(sharedPreferencesProvider)
        .setString(
          key,
          jsonEncode([
            for (final folder in folders)
              {
                'path': folder.path,
                'on': folder.enabled,
                'scanned': ?folder.scannedAt?.millisecondsSinceEpoch,
              },
          ]),
        );
  }
}

final libraryFoldersProvider =
    NotifierProvider<LibraryFolders, List<LibraryFolder>>(LibraryFolders.new);
