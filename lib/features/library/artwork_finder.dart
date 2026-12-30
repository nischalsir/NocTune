import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../app/providers.dart';
import '../../core/app_log.dart';
import '../../data/models/track.dart';
import '../../data/repositories/library_repository.dart';
import '../../third_party/mornye/album_artwork_match.dart';
import '../extensions/extension_models.dart';
import '../extensions/metadata_sources.dart';
import 'cover_file.dart';
import 'scan/library_sources.dart' show shrinkArtworkOnPlatform;

/// A search for covers that is running.
@immutable
class ArtworkSearch {
  const ArtworkSearch({this.done = 0, this.total = 0, this.stopping = false});

  final int done;
  final int total;
  final bool stopping;
}

/// What a search came to: albums that needed a cover, covers found, and
/// albums no source could be asked about.
typedef ArtworkResult = ({int albums, int covers, int failed});

/// Looks up covers for the albums in the library that have none. They are
/// kept in the app; the music files stay as they are.
class ArtworkFinder extends Notifier<ArtworkSearch?> {
  /// How long an album nothing was found for waits until it is looked up
  /// again, as sources add albums.
  static const recheckAfter = Duration(days: 30);

  @override
  ArtworkSearch? build() => null;

  String get _folder =>
      p.join(ref.read(appPathsProvider).coverDir, kFoundCoversFolder);

  /// When each album was last looked up in vain; forever where the listener
  /// took a wrong cover off.
  File get _index => File(
    p.join(
      p.dirname(ref.read(appPathsProvider).coverDir),
      'album_covers_looked_up.json',
    ),
  );

  void stop() {
    if (state case final running?) {
      state = ArtworkSearch(
        done: running.done,
        total: running.total,
        stopping: true,
      );
    }
  }

  /// Null while another search runs.
  Future<ArtworkResult?> findMissing() async {
    if (state != null) return null;
    state = const ArtworkSearch();
    try {
      return await _find();
    } finally {
      state = null;
    }
  }

  static String _keyOf(Track track) =>
      '${artworkMatchText(track.album ?? '')}\n'
      '${artworkMatchText(track.albumArtist ?? track.artist ?? '')}';

  Future<ArtworkResult> _find() async {
    final repository = ref.read(libraryRepositoryProvider);
    final lookup = ref.read(metadataLookupProvider);
    final albums = <String, List<Track>>{};
    for (final track in await repository.tracks()) {
      if ((track.album ?? '').trim().isEmpty) continue;
      if ((track.albumArtist ?? track.artist ?? '').trim().isEmpty) continue;
      (albums[_keyOf(track)] ??= []).add(track);
    }
    final looked = await _readIndex();
    final now = DateTime.now().millisecondsSinceEpoch;
    final work = <({String key, List<Track> tracks})>[];
    for (final MapEntry(:key, value: tracks) in albums.entries) {
      final last = looked[key];
      if (last != null && now - last < recheckAfter.inMilliseconds) continue;
      var covered = false;
      for (final track in tracks) {
        final path = track.artPath;
        covered |=
            path != null && (!isFound(track) || await File(path).exists());
      }
      if (!covered) work.add((key: key, tracks: tracks));
    }

    var done = 0;
    var covers = 0;
    var failed = 0;
    void tell() => state = ArtworkSearch(
      done: done,
      total: work.length,
      stopping: state?.stopping ?? false,
    );
    tell();
    var next = 0;
    Future<void> worker() async {
      while (next < work.length && !(state?.stopping ?? true)) {
        final (:key, :tracks) = work[next++];
        try {
          final path = await _coverFor(lookup, key, tracks);
          if (path == null) {
            looked[key] = now;
          } else {
            await repository.setArtwork([
              for (final track in tracks) track.id,
            ], path);
            covers++;
          }
        } on Object catch (error) {
          failed++;
          AppLog.instance.warning('Covers', error);
        }
        done++;
        tell();
      }
    }

    await Future.wait([worker(), worker()]);
    await _index.writeAsString(jsonEncode(looked));
    return (albums: work.length, covers: covers, failed: failed);
  }

  /// Null when every source answered and none has the album with a cover.
  Future<String?> _coverFor(
    MetadataLookup lookup,
    String key,
    List<Track> tracks,
  ) async {
    final first = tracks.first;
    final artist = first.albumArtist ?? first.artist!;
    final album = ArtworkAlbum(
      key: key,
      album: first.album!,
      artist: artist,
      trackCount: tracks.length,
      year: first.year,
    );
    var answered = false;
    Object? failure;
    for (final source in lookup.sources) {
      final List<ExtensionTrackResult> results;
      try {
        results = await lookup.channel.search(
          '$artist ${first.album}',
          limit: 10,
          filter: 'albums',
          providerId: source,
        );
        answered = true;
      } on Object catch (error) {
        failure = error;
        continue;
      }
      final match = pickArtworkCandidate(album, [
        for (final result in results) ?_candidate(source, result),
      ]);
      final url = match?.coverUrl;
      if (url == null || !url.startsWith('http')) continue;
      final bytes = await loadFullCover(cover: url);
      if (bytes == null) throw const HttpException('A cover did not load');
      final name = sha1.convert(utf8.encode(key)).toString().substring(0, 16);
      final file = File(
        p.join(
          _folder,
          '${name}_${DateTime.now().millisecondsSinceEpoch}'
          '.${pictureFormat(bytes).extension}',
        ),
      );
      await file.parent.create(recursive: true);
      await file.writeAsBytes(bytes);
      final small = '${file.path}.small';
      if (await shrinkArtworkOnPlatform(file.path, small)) {
        await File(small).rename(file.path);
      }
      return file.path;
    }
    if (!answered && failure != null) throw failure;
    return null;
  }

  static ArtworkCandidate? _candidate(
    String source,
    ExtensionTrackResult result,
  ) {
    final name = result.isAlbum ? result.title : result.album;
    if (name.isEmpty || !(result.isAlbum || result.isTrack)) return null;
    return ArtworkCandidate(
      providerId: source,
      albumId: result.id,
      name: name,
      artists: result.artist,
      coverUrl: result.coverUrl,
      totalTracks: result.isAlbum ? result.totalTracks : 0,
      year: result.isAlbum ? artworkYear(result.releaseDate) : null,
    );
  }

  /// Whether the cover of [track] was found online.
  static bool isFound(Track track) =>
      p.basename(p.dirname(track.artPath ?? '')) == kFoundCoversFolder;

  /// Takes the found cover off [tracks] as wrong, and keeps later searches
  /// from putting one back.
  Future<void> remove(List<Track> tracks) async {
    final repository = ref.read(libraryRepositoryProvider);
    final wrong = [
      for (final track in tracks)
        if (isFound(track)) track,
    ];
    if (wrong.isEmpty) return;
    await repository.setArtwork([for (final track in wrong) track.id], null);
    final looked = await _readIndex();
    for (final track in wrong) {
      looked[_keyOf(track)] = _never;
    }
    await _index.writeAsString(jsonEncode(looked));
    for (final path in {for (final track in wrong) track.artPath!}) {
      final file = File(path);
      if (await file.exists()) await file.delete();
    }
  }

  /// So far ahead that it never comes up again.
  static const _never = 1 << 52;

  Future<Map<String, int>> _readIndex() async {
    try {
      final saved = jsonDecode(await _index.readAsString());
      return (saved as Map<String, dynamic>).cast<String, int>();
    } on Object {
      return {};
    }
  }
}

final artworkFinderProvider = NotifierProvider<ArtworkFinder, ArtworkSearch?>(
  ArtworkFinder.new,
);
