import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../app/providers.dart';
import '../../core/app_log.dart';
import '../../core/kept_options.dart';
import '../../core/tr.dart';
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

/// How it went, and for the last song that failed, why.
typedef ReorganizeResult = ({
  int moved,
  int failed,
  bool cancelled,
  String? reason,
});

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
/// leaves it where it was if that can't be done. [moveFile] moves the song's own
/// file.
Future<void> moveSong(
  SongMove move, {
  required String root,
  required DownloadNaming naming,
  Future<void> Function(String from, String to) moveFile = moveSongFile,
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
  await moveFile(from, move.target);
  final stem = p.withoutExtension(from);
  for (final ending in kSongSidecars) {
    final beside = File('$stem$ending');
    final place = '${p.withoutExtension(move.target)}$ending';
    if (!await beside.exists()) continue;
    try {
      await moveSongFile(beside.path, place);
    } on FileSystemException {
      // Another app's: it stays, and the song gets a copy.
      if (beside.path.toLowerCase() == place.toLowerCase()) continue;
      try {
        await beside.copy(place);
      } on FileSystemException {
        // The song itself is there.
      }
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

const _channel = MethodChannel('noctune/edit_audio');

/// How many songs Android is asked about in one question.
const _perQuestion = 500;

/// Moves a song that another app saved, once the phone lets NocTune change it:
/// such a file can't be renamed, only copied and then removed.
Future<void> _moveShared(String from, String to) async {
  // Storage on phones doesn't tell capitals apart: copied to a name that only
  // changes those, the song would be written over itself.
  final sameFile = p.normalize(from).toLowerCase() == to.toLowerCase();
  final place = sameFile
      ? '${p.withoutExtension(to)}.moving${p.extension(to)}'
      : to;
  try {
    final copy = await File(from).copy(place);
    if (await copy.length() != await File(from).length()) {
      throw FileSystemException("The file wasn't written whole", place);
    }
    await _channel.invokeMethod<void>('discard', {'path': from});
    if (sameFile) await copy.rename(to);
  } on Exception catch (error) {
    // The song is still where it was: only its copy goes.
    try {
      if (await File(from).exists()) await File(place).delete();
    } on FileSystemException {
      // Nothing was written.
    }
    if (error is! PlatformException) rethrow;
    throw FileSystemException(error.message ?? tr('The phone refused.'), from);
  }
}

/// Whether [error] is the phone keeping an app from another one's file, the
/// song at [path]. Android also says so with "No such file" for one that is
/// there.
Future<bool> _isRefused(FileSystemException error, String path) async =>
    switch (error.osError?.errorCode) {
      1 || 13 => true,
      2 => await File(path).exists(),
      _ => false,
    };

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
  /// history. The phone asks the listener once about those another app saved.
  Future<ReorganizeResult> apply(
    ReorganizePlan plan, {
    required bool Function() cancelled,
    required void Function(int done, Track track) onProgress,
  }) async {
    final naming = _options.naming;
    final repository = _ref.read(libraryRepositoryProvider);
    final moved = <Track, String>{};
    final refused = <SongMove>[];
    var failed = 0;
    String? reason;
    void failure(SongMove move, String why) {
      failed++;
      reason = why;
      AppLog.instance.warning(
        'Files',
        "${move.track.title} can't be moved: $why",
      );
    }

    Future<void> put(
      SongMove move,
      Future<void> Function(String from, String to) moveFile,
    ) async {
      await moveSong(move, root: plan.root, naming: naming, moveFile: moveFile);
      // At once, so that a scan or a crash never finds the song missing.
      await repository.moveTrack(move.track.uri, move.target);
      moved[move.track] = move.target;
    }

    for (final (index, move) in plan.moves.indexed) {
      if (cancelled()) break;
      onProgress(index, move.track);
      try {
        await put(move, moveSongFile);
      } on FileSystemException catch (error) {
        if (defaultTargetPlatform == TargetPlatform.android &&
            await _isRefused(error, move.track.uri)) {
          refused.add(move);
        } else {
          failure(move, error.osError?.message ?? error.message);
        }
      }
    }
    for (var at = 0; at < refused.length; at += _perQuestion) {
      if (cancelled()) break;
      final part = refused.skip(at).take(_perQuestion).toList();
      final no = await _refusal(part);
      for (final move in part) {
        if (cancelled()) break;
        if (no != null) {
          failure(move, no);
          continue;
        }
        onProgress(moved.length + failed, move.track);
        try {
          await put(move, _moveShared);
        } on FileSystemException catch (error) {
          failure(move, error.osError?.message ?? error.message);
        }
      }
    }
    if (moved.isNotEmpty) await _follow(moved);
    return (
      moved: moved.length,
      failed: failed,
      cancelled: moved.length + failed < plan.moves.length,
      reason: reason,
    );
  }

  /// Has the phone ask whether NocTune may move songs another app saved. Null
  /// when it may, and otherwise why not.
  Future<String?> _refusal(List<SongMove> moves) async {
    try {
      final allowed = await _channel.invokeMethod<bool>('ask', {
        'paths': [for (final move in moves) move.track.uri],
        'skipUnlisted': true,
      });
      return allowed ?? false
          ? null
          : tr('Another app saved them, and moving them was not allowed.');
    } on PlatformException catch (error) {
      return error.message ?? tr('The phone refused.');
    }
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
