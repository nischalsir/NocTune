import 'package:path/path.dart' as p;

import '../../data/models/track.dart';
import '../../third_party/mornye/playlist_file.dart';

/// Finds songs that are named elsewhere, as in a playlist file or on the
/// wishlist, in the library.
class SongMatcher {
  SongMatcher(List<Track> library) {
    for (final track in library) {
      _byPath[track.uri] = track;
      (_byFile[track.fileName.toLowerCase()] ??= []).add(track);
      (_byTitle[normalizeMatchText(track.title)] ??= []).add(track);
    }
  }

  final _byPath = <String, Track>{};
  final _byFile = <String, List<Track>>{};
  final _byTitle = <String, List<Track>>{};

  /// The song itself by its place, then by the name of its file, then by its
  /// title and artist. Null when the library doesn't have it.
  Track? find(ListedSong song) {
    if (song.path case final path?) {
      final decoded = path.startsWith('file://') ? _decoded(path) : path;
      final exact = _byPath[decoded];
      if (exact != null) return exact;
      final sameName = _byFile[p.posix.basename(decoded).toLowerCase()];
      if (sameName != null) return _nearest(sameName, decoded);
    }
    final artist = normalizeMatchText(song.artist);
    final titled = _byTitle[normalizeMatchText(song.title)] ?? const [];
    if (artist.isEmpty) return titled.length == 1 ? titled.single : null;
    final fitting = [
      for (final track in titled)
        if (_sameArtist(artist, normalizeMatchText(track.artist ?? ''))) track,
    ];
    final album = normalizeMatchText(song.album);
    return fitting
            .where((track) => normalizeMatchText(track.album ?? '') == album)
            .firstOrNull ??
        fitting.firstOrNull;
  }

  /// One of several artists named together is enough.
  static bool _sameArtist(String a, String b) =>
      a == b ||
      a.isNotEmpty &&
          b.isNotEmpty &&
          (' $a '.contains(' $b ') || ' $b '.contains(' $a '));

  static String _decoded(String uri) =>
      Uri.tryParse(uri)?.toFilePath(windows: false) ?? uri;

  /// The one of [tracks] whose folders are most like those of [path].
  static Track _nearest(List<Track> tracks, String path) {
    int shared(Track track) {
      final a = p.posix.split(path.toLowerCase()).reversed.toList();
      final b = track.uri.toLowerCase().split('/').reversed.toList();
      var count = 0;
      while (count < a.length && count < b.length && a[count] == b[count]) {
        count++;
      }
      return count;
    }

    return tracks.reduce((a, b) => shared(b) > shared(a) ? b : a);
  }
}
