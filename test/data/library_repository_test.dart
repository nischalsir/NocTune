import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/data/db/app_database.dart';
import 'package:noctune/data/models/track.dart';
import 'package:noctune/data/repositories/library_repository.dart';
import 'package:noctune/features/home/home_mixes.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Track _track(
  String name, {
  String? artist,
  String? album,
  String? art,
  int durationSeconds = 180,
  int addedMs = 1000,
  int modifiedMs = 500,
  int sizeBytes = 1024,
}) => Track(
  uri: '/music/$name.flac',
  fileName: '$name.flac',
  folder: '/music',
  title: name,
  artist: artist,
  album: album,
  duration: Duration(seconds: durationSeconds),
  artPath: art,
  sizeBytes: sizeBytes,
  codec: 'flac',
  dateAdded: DateTime.fromMillisecondsSinceEpoch(addedMs),
  dateModified: DateTime.fromMillisecondsSinceEpoch(modifiedMs),
);

void main() {
  late Database db;
  late LibraryRepository repository;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    db = await AppDatabase.open(
      path: inMemoryDatabasePath,
      factory: databaseFactoryFfi,
    );
    repository = LibraryRepository(db);
  });

  tearDown(() => db.close());

  group('tracks', () {
    test('stores tracks and returns them sorted by title', () async {
      await repository.upsertTracks([_track('Zulu'), _track('alpha')]);

      final tracks = await repository.tracks();

      expect(tracks.map((t) => t.title), ['alpha', 'Zulu']);
      expect(tracks.every((t) => t.id > 0), isTrue);
    });

    test('sorts descending and by other columns', () async {
      await repository.upsertTracks([
        _track('Short', durationSeconds: 60, addedMs: 3000),
        _track('Long', durationSeconds: 600, addedMs: 1000),
      ]);

      final byDuration = await repository.tracks(
        sort: TrackSort.duration,
        ascending: false,
      );
      final byAdded = await repository.tracks(sort: TrackSort.dateAdded);

      expect(byDuration.first.title, 'Long');
      expect(byAdded.first.title, 'Long');
    });

    test('rescanning refreshes metadata but keeps user data', () async {
      await repository.upsertTracks([_track('Song', artist: 'Old')]);
      final id = (await repository.tracks()).single.id;
      await repository.setFavorite(id, favorite: true);
      await repository.recordPlay(id);

      await repository.upsertTracks([
        _track('Song', artist: 'New', addedMs: 9999),
      ]);

      final track = (await repository.tracks()).single;
      expect(track.id, id);
      expect(track.artist, 'New');
      expect(track.isFavorite, isTrue);
      expect(track.playCount, 1);
      expect(track.dateAdded.millisecondsSinceEpoch, 1000);
    });

    test('reports fingerprints for incremental scans', () async {
      await repository.upsertTracks([
        _track('Song', modifiedMs: 42, sizeBytes: 7),
      ]);

      final fingerprints = await repository.fingerprints();

      expect(fingerprints['/music/Song.flac'], (
        modifiedMs: 42,
        sizeBytes: 7,
        readerVersion: 1,
      ));
    });

    test('removes library entries by uri', () async {
      await repository.upsertTracks([_track('Keep'), _track('Drop')]);

      await repository.removeTracks(['/music/Drop.flac']);

      expect((await repository.tracks()).single.title, 'Keep');
    });

    test('searches title, artist, album and file name', () async {
      await repository.upsertTracks([
        _track('Midnight', artist: 'Aurora', album: 'Skyline'),
        _track('Daybreak', artist: 'Nova', album: 'Horizon'),
      ]);

      expect((await repository.search('midn')).single.title, 'Midnight');
      expect((await repository.search('nova')).single.title, 'Daybreak');
      expect((await repository.search('skyline')).single.title, 'Midnight');
      expect((await repository.search('.flac')), hasLength(2));
      expect(await repository.search('   '), isEmpty);
    });

    test('treats % and _ in a search as literal characters', () async {
      await repository.upsertTracks([_track('100% Pure'), _track('Plain')]);

      expect((await repository.search('%')).single.title, '100% Pure');
      expect(await repository.search('_'), isEmpty);
    });

    test('tracks favourites, play counts and recent plays', () async {
      await repository.upsertTracks([_track('A'), _track('B'), _track('C')]);
      final ids = {for (final t in await repository.tracks()) t.title: t.id};

      await repository.setFavorite(ids['B']!, favorite: true);
      await repository.recordPlay(ids['A']!, at: DateTime(2026, 1, 1));
      await repository.recordPlay(ids['C']!, at: DateTime(2026, 1, 2));
      await repository.recordPlay(ids['C']!, at: DateTime(2026, 1, 3));

      expect((await repository.favorites()).single.title, 'B');
      final recent = await repository.recentlyPlayed();
      expect(recent.map((t) => t.title), ['C', 'A']);
      expect(recent.first.playCount, 2);
    });

    test('summarises the library', () async {
      await repository.upsertTracks([
        _track('A', artist: 'X', album: 'One', durationSeconds: 100),
        _track('B', artist: 'X', album: 'Two', durationSeconds: 200),
      ]);

      final stats = await repository.stats();

      expect(stats.trackCount, 2);
      expect(stats.albumCount, 2);
      expect(stats.artistCount, 1);
      expect(stats.totalDuration, const Duration(seconds: 300));
    });

    test('announces every write', () async {
      var notifications = 0;
      final subscription = repository.changes.listen((_) => notifications++);

      await repository.upsertTracks([_track('A')]);
      await repository.createPlaylist('Mix');
      await pumpEventQueue();

      expect(notifications, 2);
      await subscription.cancel();
    });
  });

  group('browsing', () {
    setUp(
      () => repository.upsertTracks([
        _track('One', artist: 'Aurora', album: 'Skyline'),
        _track('Two', artist: 'Aurora', album: 'Skyline'),
        _track('Three', artist: 'Nova', album: 'Horizon'),
        _track('Loose'),
      ]),
    );

    test('groups tracks by album, with counts and an artist', () async {
      final albums = await repository.groups(TrackGroup.album);

      expect(albums.map((a) => a.name), ['Horizon', 'Skyline']);
      expect(albums.last.trackCount, 2);
      expect(albums.last.artist, 'Aurora');
    });

    test('leaves untagged tracks out of artist and genre groups', () async {
      final artists = await repository.groups(TrackGroup.artist);

      expect(artists.map((a) => a.name), ['Aurora', 'Nova']);
      expect(await repository.groups(TrackGroup.genre), isEmpty);
    });

    test('lists the tracks of one group', () async {
      final tracks = await repository.groupTracks(TrackGroup.album, 'Skyline');
      final folder = await repository.groupTracks(TrackGroup.folder, '/music');

      expect(tracks.map((t) => t.title), unorderedEquals(['One', 'Two']));
      expect(folder, hasLength(4));
    });

    test('loads tracks by id in the order asked, skipping missing', () async {
      final ids = {for (final t in await repository.tracks()) t.title: t.id};

      final tracks = await repository.tracksByIds([
        ids['Two']!,
        9999,
        ids['One']!,
      ]);

      expect(tracks.map((t) => t.title), ['Two', 'One']);
      expect((await repository.trackById(ids['Loose']!))!.title, 'Loose');
      expect(await repository.trackById(9999), isNull);
    });

    test('loads a queue longer than SQLite takes values at once', () async {
      final id = (await repository.tracks()).first.id;

      final tracks = await repository.tracksByIds([
        for (var i = 0; i < 40000; i++) 100000 + i,
        id,
      ]);

      expect(tracks.single.id, id);
    });

    test('stores a measured duration', () async {
      final id = (await repository.tracks()).first.id;

      await repository.setDuration(id, const Duration(seconds: 99));

      expect(
        (await repository.trackById(id))!.duration,
        const Duration(seconds: 99),
      );
    });
  });

  group('duplicates', () {
    Track copy(
      String folder,
      String title, {
      String? artist,
      int seconds = 180,
    }) => Track(
      uri: '/$folder/$title.flac',
      fileName: '$title.flac',
      folder: '/$folder',
      title: title,
      artist: artist,
      duration: Duration(seconds: seconds),
      dateAdded: DateTime(2026),
      dateModified: DateTime(2026),
    );

    test('finds the same recording stored twice', () async {
      await repository.upsertTracks([
        copy('a', 'Song', artist: 'X'),
        copy('b', 'song', artist: 'x'),
        copy('a', 'Other', artist: 'X'),
      ]);

      final sets = await repository.duplicates();

      expect(sets, hasLength(1));
      expect(sets.single.map((t) => t.folder), unorderedEquals(['/a', '/b']));
    });

    test('does not confuse different versions or artists', () async {
      await repository.upsertTracks([
        copy('a', 'Song', artist: 'X', seconds: 180),
        copy('b', 'Song', artist: 'X', seconds: 320),
        copy('c', 'Song', artist: 'Y', seconds: 180),
      ]);

      expect(await repository.duplicates(), isEmpty);
    });
  });

  group('playlists', () {
    late Map<String, int> ids;

    setUp(() async {
      await repository.upsertTracks([_track('A'), _track('B'), _track('C')]);
      ids = {for (final t in await repository.tracks()) t.title: t.id};
    });

    test('keeps tracks in the order they were added', () async {
      final playlist = await repository.createPlaylist('Drive');
      await repository.addToPlaylist(playlist, ids['C']!);
      await repository.addToPlaylist(playlist, ids['A']!);
      await repository.addToPlaylist(playlist, ids['C']!);

      final tracks = await repository.playlistTracks(playlist);

      expect(tracks.map((t) => t.title), ['C', 'A']);
      expect((await repository.playlists()).single.trackCount, 2);
    });

    test('renames, removes tracks and deletes', () async {
      final playlist = await repository.createPlaylist('Old name');
      await repository.addToPlaylist(playlist, ids['A']!);
      await repository.addToPlaylist(playlist, ids['B']!);

      await repository.renamePlaylist(playlist, 'New name');
      await repository.removeFromPlaylist(playlist, ids['A']!);

      expect((await repository.playlists()).single.name, 'New name');
      expect((await repository.playlistTracks(playlist)).single.title, 'B');

      await repository.deletePlaylist(playlist);
      expect(await repository.playlists(), isEmpty);
      expect(await repository.tracks(), hasLength(3));
    });

    test('adds several tracks at once, in order, skipping repeats', () async {
      final playlist = await repository.createPlaylist('Mix');
      await repository.addToPlaylist(playlist, ids['B']!);

      await repository.addTracksToPlaylist(playlist, [
        ids['C']!,
        ids['B']!,
        ids['A']!,
      ]);

      final tracks = await repository.playlistTracks(playlist);
      expect(tracks.map((t) => t.title), ['B', 'C', 'A']);
    });

    test('is pictured by its first track with a cover', () async {
      await repository.upsertTracks([
        _track('Plain'),
        _track('Red', art: '/art/red.jpg'),
        _track('Blue', art: '/art/blue.jpg'),
      ]);
      final byTitle = {
        for (final t in await repository.tracks()) t.title: t.id,
      };
      final playlist = await repository.createPlaylist('Mix');
      expect((await repository.playlists()).single.cover, isNull);

      await repository.addTracksToPlaylist(playlist, [
        byTitle['Plain']!,
        byTitle['Blue']!,
        byTitle['Red']!,
      ]);

      expect((await repository.playlists()).single.cover, '/art/blue.jpg');
    });

    test('a cover the user chose comes first, until it is removed', () async {
      await repository.upsertTracks([_track('Red', art: '/art/red.jpg')]);
      final red = (await repository.tracks())
          .firstWhere((t) => t.title == 'Red')
          .id;
      final playlist = await repository.createPlaylist('Mix');
      await repository.addToPlaylist(playlist, red);

      await repository.setPlaylistCover(playlist, '/covers/mine.jpg');
      var saved = (await repository.playlists()).single;
      expect(saved.coverPath, '/covers/mine.jpg');
      expect(saved.cover, '/covers/mine.jpg');

      await repository.setPlaylistCover(playlist, null);
      saved = (await repository.playlists()).single;
      expect(saved.coverPath, isNull);
      expect(saved.cover, '/art/red.jpg');
    });

    test('drops playlist entries when a track leaves the library', () async {
      final playlist = await repository.createPlaylist('Mix');
      await repository.addToPlaylist(playlist, ids['A']!);

      await repository.removeTracks(['/music/A.flac']);

      expect(await repository.playlistTracks(playlist), isEmpty);
    });
  });

  group('listening history', () {
    late Map<String, int> ids;

    setUp(() async {
      await repository.upsertTracks([
        _track('A', artist: 'Ann', album: 'First', durationSeconds: 100),
        _track('B', artist: 'Ann', album: 'First', durationSeconds: 200),
        _track('C', artist: 'Cy', album: 'Second', durationSeconds: 300),
        _track('Unplayed', artist: 'Dee', album: 'Third'),
      ]);
      ids = {for (final t in await repository.tracks()) t.title: t.id};
      await repository.recordPlay(ids['A']!, at: DateTime(2026, 10, 1, 9));
      await repository.recordPlay(ids['C']!, at: DateTime(2026, 10, 8, 9));
      await repository.recordPlay(ids['C']!, at: DateTime(2026, 10, 9, 9));
      await repository.recordPlay(ids['B']!, at: DateTime(2026, 10, 9, 10));
    });

    test('every play is logged, newest first', () async {
      final log = await repository.playLog();

      expect(log.map((p) => p.track.title), ['B', 'C', 'C', 'A']);
      expect(log.first.playedAt, DateTime(2026, 10, 9, 10));
      expect((await repository.playLog(limit: 2)), hasLength(2));
    });

    test(
      'ranks the tracks played in a period by plays in that period',
      () async {
        final week = await repository.topTracksSince(DateTime(2026, 10, 5));
        final all = await repository.topTracksSince(DateTime(2026));

        expect(week.map((e) => (e.track.title, e.plays)), [('C', 2), ('B', 1)]);
        expect(all.map((e) => e.track.title), ['C', 'B', 'A']);
      },
    );

    test('counts the plays of a period, leaving out its end', () async {
      expect(
        await repository.playsBetween(
          DateTime(2026, 10, 1, 9),
          DateTime(2026, 10, 9, 10),
        ),
        {ids['A']: 1, ids['C']: 2},
      );
    });

    test('mixes weigh the last two weeks twice and the past apart', () async {
      final request = await libraryMixRequest(
        repository,
        DateTime(2026, 10, 20, 12),
      );
      expect(request.songs, hasLength(4));
      // Fewer than eight songs have been played, so favourites would count
      // too; there are none.
      expect(request.plays, {
        '${ids['A']}': 1.0,
        '${ids['B']}': 2.0,
        '${ids['C']}': 4.0,
      });
      expect(request.pastPlays, isEmpty);

      final later = await libraryMixRequest(repository, DateTime(2027, 3));
      expect(later.plays, isEmpty);
      expect(later.pastPlays, {
        '${ids['A']}': 1.0,
        '${ids['B']}': 1.0,
        '${ids['C']}': 2.0,
      });
    });

    test('favourites stand for taste while little was played', () async {
      final loved = (await repository.tracks()).firstWhere(
        (track) => track.title == 'Unplayed',
      );
      await repository.setFavorite(loved.id, favorite: true);

      final request = await libraryMixRequest(repository, DateTime(2027, 3));
      expect(request.plays, {'${loved.id}': 3.0});
    });

    test(
      'ranks albums and artists by plays, leaving out unplayed ones',
      () async {
        final albums = await repository.topGroups(TrackGroup.album);
        final artists = await repository.topGroups(TrackGroup.artist);

        expect(albums.map((g) => (g.name, g.playCount)), [
          ('First', 2),
          ('Second', 2),
        ]);
        expect(artists.map((g) => (g.name, g.playCount)), [
          ('Ann', 2),
          ('Cy', 2),
        ]);
      },
    );

    test(
      'listening time is the time actually listened, not track lengths',
      () async {
        await repository.addListenedTime(
          ids['A']!,
          const Duration(seconds: 40),
        );
        await repository.addListenedTime(
          ids['C']!,
          const Duration(seconds: 15),
        );
        await repository.addListenedTime(ids['C']!, const Duration(seconds: 5));

        final stats = await repository.stats();

        expect(stats.playCount, 4);
        expect(stats.listenedDuration, const Duration(seconds: 60));
      },
    );

    test('a play of a track that no longer exists is not logged', () async {
      await repository.recordPlay(987654);

      expect(await repository.playLog(), hasLength(4));
    });

    test('removing a track removes its plays', () async {
      await repository.removeTracks(['/music/C.flac']);

      expect((await repository.playLog()).map((p) => p.track.title), [
        'B',
        'A',
      ]);
    });

    test('clearing the history resets plays and nothing else', () async {
      await repository.setFavorite(ids['A']!, favorite: true);
      await repository.addListenedTime(ids['A']!, const Duration(seconds: 40));

      await repository.clearListeningHistory();

      expect(await repository.playLog(), isEmpty);
      expect(await repository.mostPlayed(), isEmpty);
      expect(await repository.recentlyPlayed(), isEmpty);
      expect(await repository.topGroups(TrackGroup.album), isEmpty);
      final stats = await repository.stats();
      expect(stats.playCount, 0);
      expect(stats.listenedDuration, Duration.zero);
      expect(stats.trackCount, 4);
      expect((await repository.favorites()).single.title, 'A');
    });
  });
}
