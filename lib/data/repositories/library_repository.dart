import 'dart:async';
import 'dart:math';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../../third_party/mornye/artist_names.dart' show splitArtistNames;
import '../models/playlist.dart';
import '../models/track.dart';

/// Ways the track list can be ordered.
enum TrackSort {
  title('Title', 'title COLLATE NOCASE'),
  artist('Artist', 'artist COLLATE NOCASE'),
  album('Album', 'album COLLATE NOCASE, disc_no, track_no'),
  dateAdded('Date added', 'date_added'),
  duration('Duration', 'duration_ms'),
  fileName('File name', 'file_name COLLATE NOCASE'),
  size('Size', 'size_bytes'),
  year('Year', 'year IS NULL, year'),
  genre('Genre', 'genre IS NULL, genre COLLATE NOCASE');

  const TrackSort(this.label, this._orderBy);

  final String label;
  final String _orderBy;
}

/// Ways tracks can be grouped for browsing.
enum TrackGroup {
  album('album', 'disc_no, track_no, title COLLATE NOCASE'),
  artist('artist', 'album COLLATE NOCASE, disc_no, track_no'),
  genre('genre', 'title COLLATE NOCASE'),
  folder('folder', 'file_name COLLATE NOCASE');

  const TrackGroup(this._column, this._trackOrder);

  final String _column;
  final String _trackOrder;
}

/// Whose name an artist's songs are listed under.
enum ArtistGrouping {
  /// The album's artist, or the song's where the album names none.
  album,

  /// The song's artist, as its tag has it.
  track,

  /// Everyone named by either, each on their own.
  all,
}

/// The folder covers found online are kept in. A file's own tags don't name
/// them, so reading the file again leaves them in place.
const kFoundCoversFolder = 'found_covers';

/// What a previous scan recorded about a file, used to skip unchanged files.
typedef FileFingerprint = ({int modifiedMs, int sizeBytes, int readerVersion});

/// Reads and writes the local library: tracks, favourites, play history and
/// playlists. Original audio files are never touched.
class LibraryRepository {
  LibraryRepository(this._db);

  final Database _db;
  final _changes = StreamController<void>.broadcast();

  /// Fires after every write, so listeners can re-query.
  Stream<void> get changes => _changes.stream;

  /// Told when the listener makes a song a favourite, or puts it in a
  /// playlist.
  void Function(int trackId, {required bool loved})? onChosen;

  // ---- Tracks ----

  /// Inserts new tracks and refreshes the file metadata of known ones,
  /// leaving favourites, play counts and the date added alone.
  ///
  /// [readerVersion] records which version of the tag reader produced them.
  Future<void> upsertTracks(List<Track> tracks, {int readerVersion = 1}) async {
    if (tracks.isEmpty) return;
    final batch = _db.batch();
    for (final track in tracks) {
      final row = {...track.toMetadataRow(), 'reader_version': readerVersion};
      // Insert-or-ignore then update, rather than SQL UPSERT, because the
      // system SQLite on Android 10 and older predates UPSERT.
      batch.insert('tracks', {
        ...row,
        'date_added': track.dateAdded.millisecondsSinceEpoch,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
      batch.update(
        'tracks',
        // A cover found for a file without one is not the file's to clear.
        track.artPath == null ? ({...row}..remove('art_path')) : row,
        where: 'uri = ?',
        whereArgs: [track.uri],
      );
      if (track.artPath == null) {
        batch.update(
          'tracks',
          {'art_path': null},
          where: 'uri = ? AND art_path NOT LIKE ?',
          whereArgs: [track.uri, '%$kFoundCoversFolder%'],
        );
      }
    }
    await batch.commit(noResult: true);
    _changes.add(null);
  }

  /// Every known file's fingerprint, keyed by URI.
  Future<Map<String, FileFingerprint>> fingerprints() async {
    final rows = await _db.query(
      'tracks',
      columns: ['uri', 'date_modified', 'size_bytes', 'reader_version'],
    );
    return {
      for (final row in rows)
        row['uri']! as String: (
          modifiedMs: row['date_modified']! as int,
          sizeBytes: row['size_bytes']! as int,
          readerVersion: row['reader_version']! as int,
        ),
    };
  }

  /// Where each track's cached cover is, for the tracks that have one.
  Future<Map<String, String>> artworkPaths() async {
    final rows = await _db.query(
      'tracks',
      columns: ['uri', 'art_path'],
      where: 'art_path IS NOT NULL',
    );
    return {
      for (final row in rows) row['uri']! as String: row['art_path']! as String,
    };
  }

  /// Forgets library entries by URI. The audio files themselves are not deleted.
  Future<void> removeTracks(Iterable<String> uris) async {
    final batch = _db.batch();
    for (final uri in uris) {
      batch.delete('tracks', where: 'uri = ?', whereArgs: [uri]);
    }
    await batch.commit(noResult: true);
    _changes.add(null);
  }

  /// Has the song whose file was moved from [from] to [to] keep everything
  /// that is known of it.
  Future<void> moveTrack(String from, String to) async {
    // An entry left from a file that was there before gives way.
    await _db.update(
      'tracks',
      {'uri': to, 'file_name': p.basename(to), 'folder': p.dirname(to)},
      where: 'uri = ?',
      whereArgs: [from],
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    _changes.add(null);
  }

  /// Shows the songs [shown] says yes to and hides the others. A hidden song
  /// is in no list, but keeps its playlists, its history and its heart.
  Future<void> showOnly(bool Function(String uri) shown) async {
    final rows = await _db.query('tracks', columns: ['id', 'uri', 'hidden']);
    final batch = _db.batch();
    var changed = false;
    for (final row in rows) {
      final hidden = shown(row['uri']! as String) ? 0 : 1;
      if (row['hidden'] == hidden) continue;
      changed = true;
      batch.update(
        'tracks',
        {'hidden': hidden},
        where: 'id = ?',
        whereArgs: [row['id']],
      );
    }
    if (!changed) return;
    await batch.commit(noResult: true);
    _changes.add(null);
  }

  /// Keeps the picture at [artPath], or with null none, as the cover of the
  /// songs with these ids.
  Future<void> setArtwork(Iterable<int> trackIds, String? artPath) async {
    final batch = _db.batch();
    for (final id in trackIds) {
      batch.update(
        'tracks',
        {'art_path': artPath},
        where: 'id = ?',
        whereArgs: [id],
      );
    }
    await batch.commit(noResult: true);
    _changes.add(null);
  }

  Future<List<Track>> tracks({
    TrackSort sort = TrackSort.title,
    bool ascending = true,
  }) => _queryTracks(orderBy: _order(sort, ascending));

  /// Matches the query against title, artist, album and file name.
  Future<List<Track>> search(String query) {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return Future.value(const []);
    final escaped = trimmed.replaceAllMapped(
      RegExp(r'[\\%_]'),
      (match) => '\\${match[0]}',
    );
    final pattern = '%$escaped%';
    return _queryTracks(
      where:
          "title LIKE ?1 ESCAPE '\\' OR artist LIKE ?1 ESCAPE '\\' "
          "OR album LIKE ?1 ESCAPE '\\' OR file_name LIKE ?1 ESCAPE '\\'",
      whereArgs: [pattern],
      orderBy: 'title COLLATE NOCASE',
    );
  }

  Future<Track?> trackById(int id) async => (await _queryTracks(
    where: 'id = ?',
    whereArgs: [id],
    hidden: true,
  )).firstOrNull;

  Future<Track?> trackByUri(String uri) async => (await _queryTracks(
    where: 'uri = ?',
    whereArgs: [uri],
    hidden: true,
  )).firstOrNull;

  /// Loads tracks by id, in the order the ids are given. Ids that are no
  /// longer in the library are skipped.
  Future<List<Track>> tracksByIds(List<int> ids) async {
    final byId = <int, Track>{};
    // In parts: SQLite takes no more than 999 values at once on Android 10
    // and older, and a queue can be longer.
    for (var from = 0; from < ids.length; from += 500) {
      final part = ids.sublist(from, min(from + 500, ids.length));
      final rows = await _queryTracks(
        where: 'id IN (${List.filled(part.length, '?').join(', ')})',
        whereArgs: part,
        hidden: true,
      );
      for (final track in rows) {
        byId[track.id] = track;
      }
    }
    return [for (final id in ids) ?byId[id]];
  }

  /// Stores a length the player measured for a file whose tags had none.
  Future<void> setDuration(int trackId, Duration duration) async {
    await _db.update(
      'tracks',
      {'duration_ms': duration.inMilliseconds},
      where: 'id = ?',
      whereArgs: [trackId],
    );
    _changes.add(null);
  }

  Future<List<Track>> favorites() =>
      _queryTracks(where: 'is_favorite = 1', orderBy: 'title COLLATE NOCASE');

  Future<List<Track>> recentlyPlayed({int limit = 20}) => _queryTracks(
    where: 'last_played_at IS NOT NULL',
    orderBy: 'last_played_at DESC',
    limit: limit,
  );

  /// The tracks played most often, most played first.
  Future<List<Track>> mostPlayed({int limit = 20}) => _queryTracks(
    where: 'play_count > 0',
    orderBy: 'play_count DESC, last_played_at DESC',
    limit: limit,
  );

  Future<List<Track>> recentlyAdded({int limit = 20}) =>
      _queryTracks(orderBy: 'date_added DESC, id DESC', limit: limit);

  Future<void> setFavorite(int trackId, {required bool favorite}) async {
    if (favorite) onChosen?.call(trackId, loved: true);
    await _db.update(
      'tracks',
      {'is_favorite': favorite ? 1 : 0},
      where: 'id = ?',
      whereArgs: [trackId],
    );
    _changes.add(null);
  }

  /// Bumps the play count, stamps the track as just played and adds the
  /// play to the log.
  Future<void> recordPlay(int trackId, {DateTime? at}) async {
    final playedAt = (at ?? DateTime.now()).millisecondsSinceEpoch;
    final batch = _db.batch()
      ..rawUpdate(
        'UPDATE tracks SET play_count = play_count + 1, last_played_at = ? '
        'WHERE id = ?',
        [playedAt, trackId],
      )
      ..rawInsert(
        'INSERT INTO plays(track_id, played_at) '
        'SELECT id, ? FROM tracks WHERE id = ?',
        [playedAt, trackId],
      );
    await batch.commit(noResult: true);
    _changes.add(null);
  }

  /// Adds time spent listening to a track.
  Future<void> addListenedTime(int trackId, Duration listened) async {
    await _db.rawUpdate(
      'UPDATE tracks SET listened_ms = listened_ms + ? WHERE id = ?',
      [listened.inMilliseconds, trackId],
    );
    _changes.add(null);
  }

  /// Adds a play of a song from the internet, which its [Track.folder] names.
  Future<void> recordOnlinePlay(
    Track song,
    DateTime at, {
    Duration listened = Duration.zero,
  }) => _db.insert('online_plays', {
    'song': song.folder,
    'title': song.title,
    'artist': song.artist,
    'album': song.album,
    'cover': (song.artPath ?? '').startsWith('http') ? song.artPath : null,
    'played_at': at.millisecondsSinceEpoch,
    'listened_ms': listened.inMilliseconds,
  });

  /// Carries over [latest], the songs last played from the internet, which
  /// is all earlier versions kept: one full play each.
  Future<void> adoptOnlinePlays(Iterable<Track> latest) async {
    if (latest.isEmpty) return;
    final known = await _db.query('online_plays', columns: ['id'], limit: 1);
    if (known.isNotEmpty) return;
    for (final song in latest) {
      if (song.lastPlayedAt case final at?) {
        await recordOnlinePlay(song, at, listened: song.duration);
      }
    }
  }

  /// Adds time spent listening to the latest play of [song].
  Future<void> addOnlineListenedTime(String song, Duration listened) =>
      _db.rawUpdate(
        'UPDATE online_plays SET listened_ms = listened_ms + ? WHERE id = '
        '(SELECT id FROM online_plays WHERE song = ? '
        'ORDER BY played_at DESC, id DESC LIMIT 1)',
        [listened.inMilliseconds, song],
      );

  /// Every play of a song from the internet, oldest first.
  Future<List<OnlinePlay>> onlinePlays() async => [
    for (final row in await _db.query('online_plays', orderBy: 'played_at, id'))
      (
        song: row['song']! as String,
        title: row['title']! as String,
        artist: row['artist'] as String?,
        album: row['album'] as String?,
        cover: row['cover'] as String?,
        at: DateTime.fromMillisecondsSinceEpoch(row['played_at']! as int),
        listened: Duration(milliseconds: row['listened_ms']! as int),
      ),
  ];

  /// The play log, newest first: one entry for every time a track was played.
  Future<List<PlayedTrack>> playLog({int limit = 300}) async {
    final rows = await _db.rawQuery(
      'SELECT t.*, p.played_at AS log_played_at FROM plays p '
      'JOIN tracks t ON t.id = p.track_id AND t.hidden = 0 '
      'ORDER BY p.played_at DESC, p.id DESC LIMIT ?',
      [limit],
    );
    return [
      for (final row in rows)
        (
          track: Track.fromRow(row),
          playedAt: DateTime.fromMillisecondsSinceEpoch(
            row['log_played_at']! as int,
          ),
        ),
    ];
  }

  /// The tracks played since [since], most played in that period first.
  Future<List<TrackPlays>> topTracksSince(
    DateTime since, {
    int limit = 100,
  }) async {
    final rows = await _db.rawQuery(
      'SELECT t.*, COUNT(*) AS period_plays FROM plays p '
      'JOIN tracks t ON t.id = p.track_id AND t.hidden = 0 '
      'WHERE p.played_at >= ? '
      'GROUP BY t.id '
      'ORDER BY period_plays DESC, MAX(p.played_at) DESC LIMIT ?',
      [since.millisecondsSinceEpoch, limit],
    );
    return [
      for (final row in rows)
        (track: Track.fromRow(row), plays: row['period_plays']! as int),
    ];
  }

  /// How often each track was played from [start] up to [end], by track id.
  Future<Map<int, int>> playsBetween(DateTime start, DateTime end) async {
    final rows = await _db.rawQuery(
      'SELECT track_id, COUNT(*) AS plays FROM plays '
      'WHERE played_at >= ? AND played_at < ? GROUP BY track_id',
      [start.millisecondsSinceEpoch, end.millisecondsSinceEpoch],
    );
    return {
      for (final row in rows) row['track_id']! as int: row['plays']! as int,
    };
  }

  /// The albums or artists that have been played, most played first.
  Future<List<TrackGroupSummary>> topGroups(
    TrackGroup group, {
    int limit = 50,
  }) async {
    final column = group._column;
    final rows = await _db.rawQuery(
      'SELECT $column AS name, COUNT(*) AS track_count, '
      'MAX(art_path) AS art_path, '
      'MIN(COALESCE(album_artist, artist)) AS artist, '
      'SUM(play_count) AS plays '
      'FROM tracks WHERE hidden = 0 AND $column IS NOT NULL '
      'GROUP BY $column HAVING SUM(play_count) > 0 '
      'ORDER BY plays DESC, $column COLLATE NOCASE LIMIT ?',
      [limit],
    );
    return rows.map(TrackGroupSummary.fromRow).toList();
  }

  /// Forgets what has been played: the log, the counts, the listening time
  /// and "last played". Tracks, favourites and playlists are untouched.
  Future<void> clearListeningHistory() async {
    final batch = _db.batch()
      ..delete('plays')
      ..delete('online_plays')
      ..rawUpdate(
        'UPDATE tracks SET play_count = 0, listened_ms = 0, '
        'last_played_at = NULL',
      );
    await batch.commit(noResult: true);
    _changes.add(null);
  }

  Future<LibraryStats> stats() async {
    final row = (await _db.rawQuery(
      'SELECT COUNT(CASE hidden WHEN 0 THEN 1 END) AS tracks, '
      'COUNT(DISTINCT CASE hidden WHEN 0 THEN album END) AS albums, '
      'COUNT(DISTINCT CASE hidden WHEN 0 THEN artist END) AS artists, '
      'COALESCE(SUM(CASE hidden WHEN 0 THEN duration_ms END), 0) '
      'AS duration_ms, '
      'COALESCE(SUM(play_count), 0) AS plays, '
      'COALESCE(SUM(listened_ms), 0) AS listened_ms FROM tracks',
    )).single;
    return LibraryStats(
      trackCount: row['tracks']! as int,
      albumCount: row['albums']! as int,
      artistCount: row['artists']! as int,
      totalDuration: Duration(milliseconds: row['duration_ms']! as int),
      playCount: row['plays']! as int,
      listenedDuration: Duration(milliseconds: row['listened_ms']! as int),
    );
  }

  // ---- Albums, artists, genres and folders ----

  /// Every album, artist, genre or folder that has at least one track.
  /// [artists] says whose names artists are listed by.
  Future<List<TrackGroupSummary>> groups(
    TrackGroup group, {
    ArtistGrouping artists = ArtistGrouping.track,
  }) async {
    if (group == TrackGroup.artist && artists == ArtistGrouping.all) {
      return _creditedArtists();
    }
    final column = group == TrackGroup.artist && artists == ArtistGrouping.album
        ? _albumArtist
        : group._column;
    final rows = await _db.rawQuery(
      'SELECT $column AS name, COUNT(*) AS track_count, '
      'MAX(art_path) AS art_path, '
      'MIN(COALESCE(album_artist, artist)) AS artist, '
      'MAX(date_added) AS added_at, MAX(year) AS year, '
      'SUM(size_bytes) AS size_bytes '
      'FROM tracks WHERE hidden = 0 AND $column IS NOT NULL '
      'GROUP BY $column ORDER BY $column COLLATE NOCASE',
    );
    return rows.map(TrackGroupSummary.fromRow).toList();
  }

  static const _albumArtist = "COALESCE(NULLIF(album_artist, ''), artist)";

  /// Everyone named by a song or its album, with the songs they are named by.
  Future<List<TrackGroupSummary>> _creditedArtists() async {
    final found = <String, ({String name, List<Track> tracks})>{};
    for (final track in await _queryTracks()) {
      for (final name in {
        ...splitArtistNames(track.artist ?? ''),
        ...splitArtistNames(track.albumArtist ?? ''),
      }) {
        (found[name.toLowerCase()] ??= (
          name: name,
          tracks: [],
        )).tracks.add(track);
      }
    }
    final names = found.keys.toList()..sort();
    return [
      for (final key in names)
        TrackGroupSummary(
          name: found[key]!.name,
          trackCount: found[key]!.tracks.length,
          artPath: found[key]!.tracks
              .map((track) => track.artPath)
              .nonNulls
              .firstOrNull,
          artist: found[key]!.name,
        ),
    ];
  }

  /// The tracks of one album, artist, genre or folder. An artist's are the
  /// songs of that very name, and those [artists] lists under it.
  Future<List<Track>> groupTracks(
    TrackGroup group,
    String name, {
    ArtistGrouping artists = ArtistGrouping.track,
  }) async {
    if (group != TrackGroup.artist || artists == ArtistGrouping.track) {
      return _queryTracks(
        where: '${group._column} = ?',
        whereArgs: [name],
        orderBy: group._trackOrder,
      );
    }
    if (artists == ArtistGrouping.album) {
      return _queryTracks(
        where: '$_albumArtist = ?1 OR artist = ?1',
        whereArgs: [name],
        orderBy: group._trackOrder,
      );
    }
    final wanted = name.toLowerCase();
    bool names(String? tag) =>
        tag?.toLowerCase() == wanted ||
        splitArtistNames(tag ?? '')
            .any((credit) => credit.toLowerCase() == wanted);
    return [
      for (final track in await _queryTracks(orderBy: group._trackOrder))
        if (names(track.artist) || names(track.albumArtist)) track,
    ];
  }

  /// Sets of tracks that look like the same recording stored more than once:
  /// same title and artist, and a length within a second. Nothing is deleted;
  /// this only reports them.
  Future<List<List<Track>>> duplicates() async {
    final rows = await _queryTracks(
      where:
          'EXISTS (SELECT 1 FROM tracks other WHERE other.id != tracks.id '
          'AND other.hidden = 0 '
          'AND other.title = tracks.title COLLATE NOCASE '
          "AND COALESCE(other.artist, '') = COALESCE(tracks.artist, '') "
          'COLLATE NOCASE '
          'AND ABS(other.duration_ms - tracks.duration_ms) < 1000)',
      orderBy: 'title COLLATE NOCASE, artist COLLATE NOCASE, duration_ms',
    );
    final sets = <List<Track>>[];
    for (final track in rows) {
      final last = sets.lastOrNull?.first;
      if (last != null &&
          last.title.toLowerCase() == track.title.toLowerCase() &&
          (last.artist ?? '').toLowerCase() ==
              (track.artist ?? '').toLowerCase() &&
          (last.duration - track.duration).abs() < const Duration(seconds: 1)) {
        sets.last.add(track);
      } else {
        sets.add([track]);
      }
    }
    return sets;
  }

  // ---- Imported lyrics ----

  /// Lyrics the user imported for a track, or null if there are none.
  Future<String?> importedLyrics(int trackId) async {
    final rows = await _db.query(
      'lyrics',
      columns: ['content'],
      where: 'track_id = ?',
      whereArgs: [trackId],
    );
    return rows.firstOrNull?['content'] as String?;
  }

  Future<void> setImportedLyrics(int trackId, String content) async {
    await _db.insert('lyrics', {
      'track_id': trackId,
      'content': content,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    _changes.add(null);
  }

  Future<void> removeImportedLyrics(int trackId) async {
    await _db.delete('lyrics', where: 'track_id = ?', whereArgs: [trackId]);
    _changes.add(null);
  }

  // ---- Playlists ----

  Future<List<Playlist>> playlists() async {
    final rows = await _db.rawQuery(
      'SELECT p.id, p.name, p.created_at, p.cover_path, '
      'COUNT(shown.id) AS track_count, '
      '(SELECT t.art_path FROM playlist_tracks first '
      'JOIN tracks t ON t.id = first.track_id '
      'WHERE first.playlist_id = p.id AND t.hidden = 0 '
      'AND t.art_path IS NOT NULL '
      'ORDER BY first.position LIMIT 1) AS art_path '
      'FROM playlists p LEFT JOIN playlist_tracks pt ON pt.playlist_id = p.id '
      'LEFT JOIN tracks shown ON shown.id = pt.track_id AND shown.hidden = 0 '
      'GROUP BY p.id ORDER BY p.name COLLATE NOCASE',
    );
    return rows.map(Playlist.fromRow).toList();
  }

  Future<int> createPlaylist(String name) async {
    final id = await _db.insert('playlists', {
      'name': name,
      'created_at': DateTime.now().millisecondsSinceEpoch,
    });
    _changes.add(null);
    return id;
  }

  Future<void> renamePlaylist(int playlistId, String name) async {
    await _db.update(
      'playlists',
      {'name': name},
      where: 'id = ?',
      whereArgs: [playlistId],
    );
    _changes.add(null);
  }

  /// Sets the picture the user chose for a playlist; null goes back to the
  /// covers of its tracks.
  Future<void> setPlaylistCover(int playlistId, String? path) async {
    await _db.update(
      'playlists',
      {'cover_path': path},
      where: 'id = ?',
      whereArgs: [playlistId],
    );
    _changes.add(null);
  }

  Future<void> deletePlaylist(int playlistId) async {
    await _db.delete('playlists', where: 'id = ?', whereArgs: [playlistId]);
    _changes.add(null);
  }

  /// Appends a track to a playlist. Adding a track twice is a no-op.
  Future<void> addToPlaylist(int playlistId, int trackId) async {
    await _db.rawInsert(
      'INSERT OR IGNORE INTO playlist_tracks(playlist_id, track_id, position) '
      'VALUES(?1, ?2, (SELECT COALESCE(MAX(position), -1) + 1 '
      'FROM playlist_tracks WHERE playlist_id = ?1))',
      [playlistId, trackId],
    );
    _changes.add(null);
  }

  /// Appends several tracks to a playlist in the order given, leaving out
  /// any that are already in it.
  Future<void> addTracksToPlaylist(int playlistId, List<int> trackIds) async {
    if (trackIds.isEmpty) return;
    // Many at once, such as a whole album, says little about each.
    if (trackIds.length <= 3) {
      for (final trackId in trackIds) {
        onChosen?.call(trackId, loved: false);
      }
    }
    await _db.transaction((txn) async {
      for (final trackId in trackIds) {
        await txn.rawInsert(
          'INSERT OR IGNORE INTO playlist_tracks'
          '(playlist_id, track_id, position) '
          'VALUES(?1, ?2, (SELECT COALESCE(MAX(position), -1) + 1 '
          'FROM playlist_tracks WHERE playlist_id = ?1))',
          [playlistId, trackId],
        );
      }
    });
    _changes.add(null);
  }

  Future<void> removeFromPlaylist(int playlistId, int trackId) async {
    await _db.delete(
      'playlist_tracks',
      where: 'playlist_id = ? AND track_id = ?',
      whereArgs: [playlistId, trackId],
    );
    _changes.add(null);
  }

  /// Puts the tracks of a playlist in the order given. Tracks it does not
  /// name keep their order after them.
  Future<void> reorderPlaylist(int playlistId, List<int> trackIds) async {
    await _db.transaction((txn) async {
      final rows = await txn.query(
        'playlist_tracks',
        columns: ['track_id'],
        where: 'playlist_id = ?',
        whereArgs: [playlistId],
        orderBy: 'position',
      );
      final held = {for (final row in rows) row['track_id']! as int};
      final order = {...trackIds.where(held.contains), ...held};
      final batch = txn.batch();
      for (final (position, trackId) in order.indexed) {
        batch.update(
          'playlist_tracks',
          {'position': position},
          where: 'playlist_id = ? AND track_id = ?',
          whereArgs: [playlistId, trackId],
        );
      }
      await batch.commit(noResult: true);
    });
    _changes.add(null);
  }

  Future<List<Track>> playlistTracks(int playlistId) async {
    final rows = await _db.rawQuery(
      'SELECT t.* FROM tracks t '
      'JOIN playlist_tracks pt ON pt.track_id = t.id '
      'WHERE pt.playlist_id = ? AND t.hidden = 0 ORDER BY pt.position',
      [playlistId],
    );
    return rows.map(Track.fromRow).toList();
  }

  // ---- Statistics ----

  /// When each play in a period happened, and of which track.
  Future<List<({int trackId, DateTime at})>> playTimes(
    DateTime start,
    DateTime end,
  ) async {
    final rows = await _db.query(
      'plays',
      columns: ['track_id', 'played_at'],
      where: 'played_at >= ? AND played_at < ?',
      whereArgs: [start.millisecondsSinceEpoch, end.millisecondsSinceEpoch],
    );
    return [
      for (final row in rows)
        (
          trackId: row['track_id']! as int,
          at: DateTime.fromMillisecondsSinceEpoch(row['played_at']! as int),
        ),
    ];
  }

  /// How long each song is listened to on average when it is played.
  Future<Map<int, Duration>> listenedPerPlay() async {
    final rows = await _db.rawQuery(
      'SELECT id, listened_ms / play_count AS average FROM tracks '
      'WHERE play_count > 0 AND listened_ms > 0',
    );
    return {
      for (final row in rows)
        row['id']! as int: Duration(milliseconds: row['average']! as int),
    };
  }

  /// The first time anything was played, or null.
  Future<DateTime?> firstPlay() async {
    final row = (await _db.rawQuery(
      'SELECT MIN(played_at) AS first FROM plays',
    )).single;
    final first = row['first'] as int?;
    return first == null ? null : DateTime.fromMillisecondsSinceEpoch(first);
  }

  // ---- Backup ----

  /// What the user made of the library, for a backup. Songs are listed once
  /// and referred to by their place in that list, since a track's id means
  /// nothing on another device.
  Future<Map<String, Object?>> exportLibrary({
    required bool collections,
    required bool history,
    Map<int, int> lyricsOffsets = const {},
  }) => _db.transaction((txn) async {
    final places = <int, int>{};
    int place(Object? id) =>
        places.putIfAbsent(id! as int, () => places.length);

    final result = <String, Object?>{};
    if (collections) {
      result['favourites'] = [
        for (final row in await txn.query(
          'tracks',
          columns: ['id'],
          where: 'is_favorite = 1',
        ))
          place(row['id']),
      ];
      result['playlists'] = [
        for (final playlist in await txn.query('playlists', orderBy: 'id'))
          {
            'name': playlist['name'],
            'createdAt': playlist['created_at'],
            'songs': [
              for (final row in await txn.query(
                'playlist_tracks',
                columns: ['track_id'],
                where: 'playlist_id = ?',
                whereArgs: [playlist['id']],
                orderBy: 'position',
              ))
                place(row['track_id']),
            ],
          },
      ];
      result['lyrics'] = [
        for (final row in await txn.query('lyrics'))
          {'song': place(row['track_id']), 'text': row['content']},
      ];
      final known = {
        for (final row in await txn.query('tracks', columns: ['id']))
          row['id']! as int,
      };
      result['lyricsOffsets'] = [
        for (final MapEntry(key: id, value: ms) in lyricsOffsets.entries)
          if (known.contains(id)) {'song': place(id), 'ms': ms},
      ];
    }
    if (history) {
      result['counts'] = [
        for (final row in await txn.query(
          'tracks',
          columns: ['id', 'play_count', 'listened_ms', 'last_played_at'],
          where: 'play_count > 0 OR listened_ms > 0',
        ))
          {
            'song': place(row['id']),
            'plays': row['play_count'],
            'listenedMs': row['listened_ms'],
            'lastPlayedAt': row['last_played_at'],
          },
      ];
      result['plays'] = [
        for (final row in await txn.query('plays', orderBy: 'played_at'))
          [place(row['track_id']), row['played_at']],
      ];
      result['onlinePlays'] = [
        for (final row in await txn.query('online_plays', orderBy: 'played_at'))
          {...row}..remove('id'),
      ];
    }
    final songs = List<Object?>.filled(places.length, null);
    for (final row in await txn.query(
      'tracks',
      columns: ['id', 'uri', 'file_name', 'size_bytes', 'title', 'artist'],
    )) {
      if (places[row['id']] case final place?) {
        songs[place] = {
          'uri': row['uri'],
          'fileName': row['file_name'],
          'sizeBytes': row['size_bytes'],
          'title': row['title'],
          'artist': row['artist'],
        };
      }
    }
    return {'songs': songs, ...result};
  });

  /// Brings back what [exportLibrary] wrote. It only adds: favourites and
  /// playlists made since stay, and a playlist of the same name is filled
  /// up. Restoring the same backup twice changes nothing.
  ///
  /// Returns how many of its songs aren't in this library, and the lyric
  /// timings by track id.
  Future<({int missing, Map<int, int> lyricsOffsets})> importLibrary(
    Map<String, Object?> data,
  ) async {
    final offsets = <int, int>{};
    var missing = 0;
    List<Object?> list(String key) => switch (data[key]) {
      final List<Object?> list => list,
      _ => const [],
    };
    await _db.transaction((txn) async {
      final byUri = <Object?, int>{};
      final byFile = <Object?, int>{};
      final byName = <Object?, int>{};
      for (final row in await txn.query(
        'tracks',
        columns: ['id', 'uri', 'file_name', 'size_bytes', 'title', 'artist'],
      )) {
        final id = row['id']! as int;
        byUri[row['uri']] = id;
        byFile[(row['file_name'], row['size_bytes'])] = id;
        byName[_songName(row['title'], row['artist'])] = id;
      }
      // The same file first; then the file moved; then the song by name.
      final ids = [
        for (final song in list('songs'))
          if (song is Map<String, Object?>)
            byUri[song['uri']] ??
                byFile[(song['fileName'], song['sizeBytes'])] ??
                byName[_songName(song['title'], song['artist'])]
          else
            null,
      ];
      missing = ids.where((id) => id == null).length;
      int? idAt(Object? place) =>
          place is int && place >= 0 && place < ids.length ? ids[place] : null;

      for (final place in list('favourites')) {
        if (idAt(place) case final id?) {
          await txn.update(
            'tracks',
            {'is_favorite': 1},
            where: 'id = ?',
            whereArgs: [id],
          );
        }
      }
      for (final playlist in list('playlists')) {
        if (playlist case {
          'name': final String name,
          'songs': final List<Object?> songs,
        }) {
          final existing = await txn.query(
            'playlists',
            columns: ['id'],
            where: 'name = ?',
            whereArgs: [name],
            limit: 1,
          );
          final id = existing.isNotEmpty
              ? existing.single['id']! as int
              : await txn.insert('playlists', {
                  'name': name,
                  'created_at': playlist['createdAt'] is int
                      ? playlist['createdAt']
                      : DateTime.now().millisecondsSinceEpoch,
                });
          for (final place in songs) {
            if (idAt(place) case final trackId?) {
              await txn.rawInsert(_appendToPlaylist, [id, trackId]);
            }
          }
        }
      }
      for (final lyrics in list('lyrics')) {
        if (lyrics case {
          'song': final Object? place,
          'text': final String text,
        }) {
          if (idAt(place) case final id?) {
            await txn.insert('lyrics', {
              'track_id': id,
              'content': text,
            }, conflictAlgorithm: ConflictAlgorithm.replace);
          }
        }
      }
      for (final offset in list('lyricsOffsets')) {
        if (offset case {'song': final Object? place, 'ms': final int ms}) {
          if (idAt(place) case final id?) offsets[id] = ms;
        }
      }
      for (final count in list('counts')) {
        if (count case {
          'song': final Object? place,
          'plays': final int plays,
          'listenedMs': final int listened,
        }) {
          final last = count['lastPlayedAt'];
          if (idAt(place) case final id?) {
            await txn.rawUpdate(
              'UPDATE tracks SET play_count = MAX(play_count, ?), '
              'listened_ms = MAX(listened_ms, ?), last_played_at = '
              'NULLIF(MAX(COALESCE(last_played_at, 0), ?), 0) WHERE id = ?',
              [plays, listened, last is int ? last : 0, id],
            );
          }
        }
      }
      for (final play in list('plays')) {
        if (play case [final Object? place, final int at]) {
          if (idAt(place) case final id?) {
            await txn.rawInsert(
              'INSERT INTO plays(track_id, played_at) SELECT ?1, ?2 '
              'WHERE NOT EXISTS (SELECT 1 FROM plays '
              'WHERE track_id = ?1 AND played_at = ?2)',
              [id, at],
            );
          }
        }
      }
      for (final play in list('onlinePlays')) {
        if (play case {
          'song': final String song,
          'title': final String title,
          'played_at': final int at,
          'listened_ms': final int listened,
        }) {
          String? text(String key) => switch (play[key]) {
            final String text => text,
            _ => null,
          };
          await txn.rawInsert(
            'INSERT INTO online_plays(song, title, artist, album, cover, '
            'played_at, listened_ms) SELECT ?1, ?2, ?3, ?4, ?5, ?6, ?7 '
            'WHERE NOT EXISTS (SELECT 1 FROM online_plays '
            'WHERE song = ?1 AND played_at = ?6)',
            [
              song,
              title,
              text('artist'),
              text('album'),
              text('cover'),
              at,
              listened,
            ],
          );
        }
      }
    });
    _changes.add(null);
    return (missing: missing, lyricsOffsets: offsets);
  }

  static Object _songName(Object? title, Object? artist) =>
      ('$title'.toLowerCase(), '$artist'.toLowerCase());

  static const _appendToPlaylist =
      'INSERT OR IGNORE INTO playlist_tracks(playlist_id, track_id, position) '
      'VALUES(?1, ?2, (SELECT COALESCE(MAX(position), -1) + 1 '
      'FROM playlist_tracks WHERE playlist_id = ?1))';

  // ---- Internals ----

  String _order(TrackSort sort, bool ascending) => ascending
      ? sort._orderBy
      : sort._orderBy
            .split(', ')
            // What has no value stays at the end in either direction.
            .map((c) => c.endsWith('IS NULL') ? c : '$c DESC')
            .join(', ');

  Future<List<Track>> _queryTracks({
    String? where,
    List<Object?>? whereArgs,
    String? orderBy,
    int? limit,
    bool hidden = false,
  }) async {
    final rows = await _db.query(
      'tracks',
      where: hidden
          ? where
          : where == null
          ? 'hidden = 0'
          : '($where) AND hidden = 0',
      whereArgs: whereArgs,
      orderBy: orderBy,
      limit: limit,
    );
    return rows.map(Track.fromRow).toList();
  }
}
