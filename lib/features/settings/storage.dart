import 'dart:io';

import 'package:flutter/painting.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../app/providers.dart';
import '../extensions/extension_controller.dart';
import '../library/covers.dart';
import '../playback/analysis/audio_analysis.dart';
import '../profile/user_profile.dart';
import '../search/search_history.dart';

/// Something the app keeps to be quick, which can be emptied at any time.
enum CacheKind {
  covers(
    'Cover art',
    "Small copies of your songs' covers. They come back with the next scan.",
  ),
  analyses(
    'Audio analyses',
    'What the audio info page measured. Measured again when you look.',
  ),
  temporary(
    'Temporary files',
    'Left behind by imports and downloads that are finished.',
  ),
  pictures(
    'Pictures in memory',
    'Covers and backgrounds ready to be shown. Not on the storage.',
  );

  const CacheKind(this.title, this.about);

  final String title;
  final String about;
}

/// The sizes of the caches, in bytes, and how many searches are remembered.
typedef StorageUse = ({Map<CacheKind, int> bytes, int searches});

/// Measures and empties what the app keeps for itself. It only ever touches
/// its own folders, never the user's music.
class StorageService {
  StorageService(this._ref);

  final Ref _ref;

  String get _artwork => _ref.read(appPathsProvider).artworkDir;

  /// The folders finished work can leave files in: the extensions' downloads,
  /// picked files and streamed songs. Only these by name, so nothing another
  /// part of the system keeps in the cache is touched.
  List<Directory> get _temporary => [
    for (final name in const [
      'mornye_ext_tmp',
      'file_picker',
      'just_audio_cache',
    ])
      Directory(p.join(p.dirname(_artwork), name)),
  ];

  /// Whether files in the temporary folders may still be needed.
  bool get downloading => _ref
      .read(extensionControllerProvider)
      .downloadQueue
      .any((d) => d.isActive);

  Future<StorageUse> measure() async => (
    bytes: {
      CacheKind.covers: await _size([Directory(_artwork)]),
      CacheKind.analyses: await _ref
          .read(audioAnalysisServiceProvider)
          .cacheBytes(),
      CacheKind.temporary: await _size(_temporary),
      CacheKind.pictures: PaintingBinding.instance.imageCache.currentSizeBytes,
    },
    searches: _ref.read(searchHistoryProvider).length,
  );

  Future<void> clear(CacheKind kind) async {
    switch (kind) {
      case CacheKind.covers:
        await _empty([Directory(_artwork)]);
        _forgetPictures();
      case CacheKind.analyses:
        await _ref.read(audioAnalysisServiceProvider).clearCache();
      case CacheKind.temporary:
        if (!downloading) await _empty(_temporary);
      case CacheKind.pictures:
        _forgetPictures();
    }
  }

  void _forgetPictures() {
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
  }

  /// Deletes pictures nothing refers to any more: covers of songs that are
  /// gone, covers that were replaced, and earlier profile pictures. Returns
  /// how many there were.
  Future<int> removeUnused() async {
    final repository = _ref.read(libraryRepositoryProvider);
    final paths = _ref.read(appPathsProvider);
    final profile = _ref.read(userProfileProvider).photoPath;
    final used = {
      ...(await repository.artworkPaths()).values,
      for (final playlist in await repository.playlists()) ?playlist.coverPath,
      ?_ref.read(favouritesCoverProvider),
      ?profile,
    }.map(p.canonicalize).toSet();
    var removed = 0;
    for (final folder in [
      paths.artworkDir,
      paths.coverDir,
      p.join(p.dirname(paths.coverDir), 'profile'),
    ]) {
      for (final file in await _files(Directory(folder))) {
        if (used.contains(p.canonicalize(file.path))) continue;
        if (await _delete(file)) removed++;
      }
    }
    return removed;
  }

  static Future<List<File>> _files(Directory folder) async {
    if (!await folder.exists()) return const [];
    return [
      await for (final entry in folder.list(
        recursive: true,
        followLinks: false,
      ))
        if (entry is File) entry,
    ];
  }

  static Future<int> _size(List<Directory> folders) async {
    var total = 0;
    for (final folder in folders) {
      for (final file in await _files(folder)) {
        final stat = await file.stat();
        if (stat.type == FileSystemEntityType.file) total += stat.size;
      }
    }
    return total;
  }

  /// Files only: the folders stay for whoever writes to them next.
  static Future<void> _empty(List<Directory> folders) async {
    for (final folder in folders) {
      for (final file in await _files(folder)) {
        await _delete(file);
      }
    }
  }

  static Future<bool> _delete(File file) async {
    try {
      await file.delete();
      return true;
    } on FileSystemException {
      return false; // In use, or gone already.
    }
  }
}

final storageServiceProvider = Provider<StorageService>(StorageService.new);

final storageUseProvider = FutureProvider.autoDispose<StorageUse>(
  (ref) => ref.watch(storageServiceProvider).measure(),
);

/// "0 B", "812 KB", "14.2 MB".
String formatBytes(int bytes) {
  if (bytes < 1000) return '$bytes B';
  if (bytes < 1000000) return '${(bytes / 1000).round()} KB';
  if (bytes < 1000000000) return '${(bytes / 1000000).toStringAsFixed(1)} MB';
  return '${(bytes / 1000000000).toStringAsFixed(2)} GB';
}
