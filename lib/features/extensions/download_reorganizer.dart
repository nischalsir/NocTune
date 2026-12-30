import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../app/providers.dart';
import '../../core/app_log.dart';
import '../../core/kept_options.dart';
import '../../data/models/track.dart';
import '../../third_party/mornye/download_names.dart';
import '../library/scan/scan_controller.dart';
import '../playback/playback_options.dart';
import 'download_finisher.dart';
import 'download_options.dart';
import 'extension_controller.dart';

/// A song and where the rules want it.
typedef SongMove = ({Track track, String target});

/// What applying the rules to the songs in the download folder would do.
@immutable
class ReorganizePlan {
  const ReorganizePlan({
    required this.root,
    required this.moves,
    this.already = 0,
    this.outside = 0,
    this.missing = 0,
    this.untagged = 0,
    this.keepsPlaylistFolders = false,
    this.dropsPlaylistFolders = false,
  });

  /// The download folder.
  final String root;
  final List<SongMove> moves;

  /// Songs that are left where they are: they follow the rules, are
  /// downloads in another folder, have no file, or don't say who made them.
  final int already, outside, missing, untagged;

  /// NocTune doesn't keep which playlist a song came from.
  final bool keepsPlaylistFolders, dropsPlaylistFolders;
}

typedef ReorganizeResult = ({int moved, int failed, bool cancelled});

/// Works out where [tracks] belong under [root]. Nothing is moved.
Future<ReorganizePlan> planReorganization({
  required String root,
  required DownloadNaming naming,
  required List<Track> tracks,
  Iterable<String> downloads = const [],
}) async {
  final there = [
    for (final track in tracks)
      if (p.isWithin(root, track.uri)) track,
  ]..sort((a, b) => a.uri.compareTo(b.uri));
  // Storage on phones doesn't tell capitals apart.
  final taken = <String>{
    if (await Directory(root).exists())
      await for (final entity in Directory(root).list(recursive: true))
        if (entity is File) p.normalize(entity.path).toLowerCase(),
  };
  final moves = <SongMove>[];
  var already = 0, missing = 0, untagged = 0;
  for (final track in there) {
    if (!await File(track.uri).exists()) {
      missing++;
      continue;
    }
    if ((track.artist ?? '').trim().isEmpty) {
      untagged++;
      continue;
    }
    final song = await describeSong(track);
    var folder = p.dirname(track.uri);
    if (!naming.needsPlaylist) {
      try {
        folder = p.joinAll([root, ...naming.foldersOf(song)]);
      } on FormatException {
        folder = root;
      }
    }
    final now = p.normalize(track.uri);
    final extension = p.extension(track.uri);
    final stem = p.normalize(p.join(folder, naming.nameOf(song)));
    var target = '$stem$extension';
    for (var i = 2; ; i++) {
      // Its own place, or one that nobody has.
      if (target.toLowerCase() == now.toLowerCase() ||
          !taken.contains(target.toLowerCase())) {
        break;
      }
      target = '$stem ($i)$extension';
    }
    if (target == now) {
      already++;
      continue;
    }
    taken.add(target.toLowerCase());
    moves.add((track: track, target: target));
  }
  return ReorganizePlan(
    root: root,
    moves: moves,
    already: already,
    outside: downloads.where((path) => !p.isWithin(root, path)).length,
    missing: missing,
    untagged: untagged,
    keepsPlaylistFolders: moves.isNotEmpty && naming.needsPlaylist,
    dropsPlaylistFolders:
        moves.isNotEmpty && !naming.needsPlaylist && naming.playlistFolder,
  );
}

/// Moves one song with what lies beside it. Throws [FileSystemException] and
/// leaves it where it was if that can't be done.
Future<void> moveSong(
  SongMove move, {
  required String root,
  required DownloadNaming naming,
}) async {
  final from = move.track.uri;
  final song = await describeSong(move.track);
  final folder = Directory(p.dirname(move.target));
  await folder.create(recursive: true);
  // A name that only changes its capitals is there already.
  if (move.target.toLowerCase() != p.normalize(from).toLowerCase() &&
      await File(move.target).exists()) {
    throw FileSystemException('Another file has this name', move.target);
  }
  await moveSongFile(from, move.target);
  final stem = p.withoutExtension(from);
  for (final ending in kSongSidecars) {
    if (!await File('$stem$ending').exists()) continue;
    try {
      await moveSongFile(
        '$stem$ending',
        '${p.withoutExtension(move.target)}$ending',
      );
    } on FileSystemException {
      // The song itself is there.
    }
  }
  if (p.equals(p.dirname(from), folder.path)) return;
  final cover = File(p.join(p.dirname(from), 'folder.jpg'));
  final kept = File(p.join(folder.path, 'folder.jpg'));
  if (await cover.exists()) {
    try {
      if (naming.hasAlbumFolder(song) && !await kept.exists()) {
        await cover.copy(kept.path);
      }
      // The album's cover goes with the last of its songs, if it went along.
      if (await kept.exists() && await _holdsOnly(cover)) await cover.delete();
    } on FileSystemException {
      // It stays where it is.
    }
  }
  await removeEmptyFolders(p.dirname(from), root: root);
}

Future<bool> _holdsOnly(File file) async {
  await for (final entity in file.parent.list()) {
    if (p.basename(entity.path) != p.basename(file.path)) return false;
  }
  return true;
}

/// Removes [folder] and those around it that are empty, up to [root].
Future<void> removeEmptyFolders(String folder, {required String root}) async {
  var at = folder;
  while (p.isWithin(root, at)) {
    try {
      // Fails for one that holds anything.
      await Directory(at).delete();
    } on FileSystemException {
      return;
    }
    at = p.dirname(at);
  }
}

/// What the rules can use about [track]: what was noted beside it when it was
/// downloaded, and what the library knows.
Future<NamedSong> describeSong(Track track) async {
  final facts = await readSongFacts(track.uri);
  String text(String key) => '${facts[key] ?? ''}'.trim();
  int number(String key) => int.tryParse(text(key)) ?? 0;
  final date = text('release_date');
  return NamedSong(
    title: track.title,
    artist: track.artist ?? '',
    album: track.album ?? '',
    albumArtist: track.albumArtist ?? '',
    date: date.isNotEmpty ? date : '${track.year ?? ''}',
    track: track.trackNumber ?? number('track_number'),
    totalTracks: number('total_tracks'),
    disc: track.discNumber ?? number('disc_number'),
    isrc: text('isrc'),
    provider: text('provider'),
    albumType: text('album_type'),
  );
}

final downloadReorganizerProvider = Provider<DownloadReorganizer>(
  DownloadReorganizer.new,
);

/// Files the songs in the download folder anew, only when the listener asks.
class DownloadReorganizer {
  DownloadReorganizer(this._ref);

  final Ref _ref;

  KeptOptions get _options => _ref.read(keptOptionsProvider);

  /// Whether songs come in just now, which must not be moved meanwhile.
  bool get busy =>
      _ref.read(extensionControllerProvider).downloadingKeys.isNotEmpty ||
      _ref.read(scanControllerProvider) is ScanRunning;

  Future<ReorganizePlan> plan() async => planReorganization(
    root: downloadFolder(_options, _ref.read(appPathsProvider).musicDir),
    naming: _options.naming,
    tracks: await _ref.read(libraryRepositoryProvider).tracks(),
    downloads: _ref.read(extensionControllerProvider).downloadedPaths.values,
  );

  /// Moves the songs of [plan], which keep their hearts, playlists and
  /// history.
  Future<ReorganizeResult> apply(
    ReorganizePlan plan, {
    required bool Function() cancelled,
    required void Function(int done, Track track) onProgress,
  }) async {
    final naming = _options.naming;
    final repository = _ref.read(libraryRepositoryProvider);
    final moved = <Track, String>{};
    var failed = 0;
    for (final (index, move) in plan.moves.indexed) {
      if (cancelled()) break;
      onProgress(index, move.track);
      try {
        await moveSong(move, root: plan.root, naming: naming);
      } on FileSystemException catch (error) {
        failed++;
        AppLog.instance.warning(
          'Files',
          "${move.track.title} can't be moved: "
              '${error.osError?.message ?? error.message}',
        );
        continue;
      }
      // At once, so that a scan or a crash never finds the song missing.
      await repository.moveTrack(move.track.uri, move.target);
      moved[move.track] = move.target;
    }
    if (moved.isNotEmpty) await _follow(moved);
    return (
      moved: moved.length,
      failed: failed,
      cancelled: moved.length + failed < plan.moves.length,
    );
  }

  /// Has everything that knows the songs by where they were know them again.
  Future<void> _follow(Map<Track, String> moved) async {
    final paths = {
      for (final MapEntry(key: track, :value) in moved.entries)
        track.uri: value,
    };
    _ref.read(extensionControllerProvider.notifier).moveDownloads(paths);
    if (!p.isWithin(_ref.read(appPathsProvider).musicDir, moved.values.first)) {
      await _ref.read(extensionChannelProvider).index([
        ...paths.keys,
        ...paths.values,
      ]);
    }
    final fresh = {
      for (final track in await _ref.read(libraryRepositoryProvider).tracks())
        track.uri: track,
    };
    final songs = {
      for (final MapEntry(key: track, :value) in moved.entries)
        '${track.playbackUri}': ?fresh[value],
    };
    final tempos = _ref.read(songTemposProvider);
    final gains = _ref.read(songGainsProvider);
    for (final MapEntry(key: before, value: song) in songs.entries) {
      final now = '${song.playbackUri}';
      if (tempos[before] case final tempo?) {
        _ref.read(songTemposProvider.notifier)
          ..set(now, tempo)
          ..set(before, null);
      }
      if (gains[before] case final gain?) {
        _ref.read(songGainsProvider.notifier)
          ..set(now, gain)
          ..set(before, null);
      }
    }
    await _ref.read(audioHandlerProvider).followMoved(songs);
  }
}
