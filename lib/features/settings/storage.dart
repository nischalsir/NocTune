import 'dart:convert';
import 'dart:io';

import 'package:flutter/painting.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../app/providers.dart';
import '../../core/tr.dart';
import '../extensions/extension_controller.dart';
import '../home/home_feed_picks.dart';
import '../library/covers.dart';
import '../playback/analysis/audio_analysis.dart';
import '../profile/user_profile.dart';

/// Something the app keeps to be quick, which can be emptied at any time.
enum CacheKind {
  app(
    'App cache directory',
    'HTTP responses, WebView data, and other temporary app data.',
  ),
  temporary(
    'Temporary directory',
    'Temporary files from downloads and imports.',
  ),
  pictures(
    'Cover image cache',
    'Downloaded album and track cover art. Will re-download when viewed.',
  ),
  covers(
    'Library cover cache',
    'Cover art extracted from local music files. Will re-extract on next scan.',
  ),
  analyses(
    'Audio analysis cache',
    'Saved spectrograms and analysis results. Will re-analyze on next open.',
  ),
  feed(
    'Home feed cache',
    'The online playlists and albums on Home. Refreshes on the next visit.',
  );

  const CacheKind(this._title, this._about);

  final String _title;
  String get title => tr(_title);
  final String _about;
  String get about => tr(_about);
}

/// What is in each cache: how many files, and their size in bytes.
typedef StorageUse = Map<CacheKind, ({int files, int bytes})>;

/// Measures and empties what the app keeps for itself. It only ever touches
/// its own folders, never the user's music.
class StorageService {
  StorageService(this._ref);

  final Ref _ref;

  String get _artwork => _ref.read(appPathsProvider).artworkDir;

  /// The folders finished work can leave files in: the extensions' downloads,
  /// picked files and streamed songs.
  static const _temporaryNames = [
    'mornye_ext_tmp',
    'file_picker',
    'just_audio_cache',
  ];

  /// Covers fetched for the notification, the widgets and the lock screen.
  static const _pictureNames = [
    'libCachedImageData',
    'outside_covers',
    'lock_screen_covers',
  ];

  List<Directory> _named(List<String> names) => [
    for (final name in names) Directory(p.join(p.dirname(_artwork), name)),
  ];

  /// Everything else in the app's cache folder.
  Future<List<File>> _rest() async {
    final cache = p.dirname(_artwork);
    final others = {p.basename(_artwork), ..._temporaryNames, ..._pictureNames};
    return [
      for (final file in await _files(Directory(cache)))
        if (!others.contains(p.split(p.relative(file.path, from: cache)).first))
          file,
    ];
  }

  /// Whether files in the temporary folders may still be needed.
  bool get downloading => _ref
      .read(extensionControllerProvider)
      .downloadQueue
      .any((d) => d.isActive);

  Future<StorageUse> measure() async {
    final feed = _ref.read(sharedPreferencesProvider).getString(homeFeedKey);
    final pictures = await _size(await _all(_named(_pictureNames)));
    final memory = PaintingBinding.instance.imageCache;
    return {
      CacheKind.app: await _size(await _rest()),
      CacheKind.temporary: await _size(await _all(_named(_temporaryNames))),
      CacheKind.pictures: (
        files: pictures.files + memory.currentSize,
        bytes: pictures.bytes + memory.currentSizeBytes,
      ),
      CacheKind.covers: await _size(await _files(Directory(_artwork))),
      CacheKind.analyses: await _ref
          .read(audioAnalysisServiceProvider)
          .cacheSize(),
      CacheKind.feed: (
        files: feed == null ? 0 : 1,
        bytes: utf8.encode(feed ?? '').length,
      ),
    };
  }

  Future<void> clear(CacheKind kind) async {
    switch (kind) {
      case CacheKind.app:
        await _empty(await _rest());
      case CacheKind.temporary:
        if (!downloading) await _empty(await _all(_named(_temporaryNames)));
      case CacheKind.pictures:
        await _empty(await _all(_named(_pictureNames)));
        _forgetPictures();
      case CacheKind.covers:
        await _empty(await _files(Directory(_artwork)));
        _forgetPictures();
      case CacheKind.analyses:
        await _ref.read(audioAnalysisServiceProvider).clearCache();
      case CacheKind.feed:
        await _ref.read(sharedPreferencesProvider).remove(homeFeedKey);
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

  static Future<List<File>> _all(List<Directory> folders) async => [
    for (final folder in folders) ...await _files(folder),
  ];

  static Future<({int files, int bytes})> _size(List<File> files) async {
    var count = 0;
    var total = 0;
    for (final file in files) {
      final stat = await file.stat();
      if (stat.type != FileSystemEntityType.file) continue;
      count++;
      total += stat.size;
    }
    return (files: count, bytes: total);
  }

  /// Files only: the folders stay for whoever writes to them next.
  static Future<void> _empty(List<File> files) async {
    for (final file in files) {
      await _delete(file);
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
  if (bytes < 1000000)
    return tr('{bytes} KB', {'bytes': (bytes / 1000).round()});
  if (bytes < 1000000000)
    return tr('{bytes} MB', {'bytes': (bytes / 1000000).toStringAsFixed(1)});
  return tr('{bytes} GB', {'bytes': (bytes / 1000000000).toStringAsFixed(2)});
}
