import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/app/providers.dart';
import 'package:noctune/data/db/app_database.dart';
import 'package:noctune/data/models/track.dart';
import 'package:noctune/data/repositories/library_repository.dart';
import 'package:noctune/features/extensions/extension_channel.dart';
import 'package:noctune/features/extensions/extension_controller.dart';
import 'package:noctune/features/extensions/extension_models.dart';
import 'package:noctune/features/extensions/metadata_sources.dart';
import 'package:noctune/features/library/artist_portraits.dart';
import 'package:noctune/features/library/artwork_finder.dart';
import 'package:noctune/features/library/library_folders.dart';
import 'package:noctune/features/library/library_options.dart';
import 'package:noctune/features/library/re_enrich.dart';
import 'package:noctune/core/kept_options.dart';
import 'package:noctune/core/tags/tag_editor.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Track _song(
  String path, {
  String title = 'Come as You Are',
  String? artist = 'Nirvana',
  String? album = 'Nevermind',
  String? art,
  int? year,
}) => Track(
  uri: path,
  fileName: path.split('/').last,
  folder: path.substring(0, path.lastIndexOf('/')),
  title: title,
  artist: artist,
  album: album,
  year: year,
  artPath: art,
  duration: const Duration(minutes: 3),
  dateAdded: DateTime(2026),
  dateModified: DateTime(2026),
);

class _Channel extends ExtensionChannel {
  final asked = <({String query, String? filter, String? source})>[];
  final answers = <String, List<ExtensionTrackResult>>{};

  @override
  bool get isSupported => true;

  @override
  Future<List<ExtensionTrackResult>> search(
    String query, {
    int limit = 50,
    String? filter,
    String? providerId,
  }) async {
    asked.add((query: query, filter: filter, source: providerId));
    final answer = answers[providerId];
    if (answer == null) throw StateError('no network');
    return answer;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;
  late Database db;
  late LibraryRepository repository;
  late SharedPreferences preferences;
  late Directory support;
  late _Channel channel;
  late HttpServer server;
  late String cover;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    db = await AppDatabase.open(
      path: inMemoryDatabasePath,
      factory: databaseFactoryFfi,
    );
    addTearDown(db.close);
    repository = LibraryRepository(db);
    SharedPreferences.setMockInitialValues({});
    preferences = await SharedPreferences.getInstance();
    support = await Directory.systemTemp.createTemp('noctune_upkeep');
    addTearDown(() => support.delete(recursive: true));
    channel = _Channel();
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) {
      if (request.uri.path.contains('missing')) {
        request.response.statusCode = HttpStatus.notFound;
      } else {
        request.response.add(utf8.encode('picture'));
      }
      request.response.close();
    });
    cover = 'http://${server.address.host}:${server.port}/cover.jpg';
  });

  ProviderContainer open({List<String> sources = const ['a', 'b']}) {
    final container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        sharedPreferencesProvider.overrideWithValue(preferences),
        appPathsProvider.overrideWithValue((
          artworkDir: '${support.path}/artwork',
          coverDir: '${support.path}/covers',
          musicDir: '${support.path}/music',
        )),
        extensionChannelProvider.overrideWithValue(channel),
        metadataSourcesProvider.overrideWithValue(sources),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  ExtensionTrackResult album(
    String title, {
    String artist = 'Nirvana',
    String? picture,
  }) => ExtensionTrackResult(
    id: title,
    title: title,
    artist: artist,
    itemType: 'album',
    coverUrl: picture ?? cover,
  );

  group('Library folders', () {
    test('the innermost folder says whether a song shows', () async {
      await repository.upsertTracks([
        _song('/storage/emulated/0/Music/a.mp3', title: 'A'),
        _song('/storage/emulated/0/Ringtones/b.mp3', title: 'B'),
      ]);
      final folders = open().read(libraryFoldersProvider.notifier);
      Future<List<String>> shown() async => [
        for (final track in await repository.tracks()) track.title,
      ];

      expect(await folders.add('/storage/emulated/0/Ringtones/'), isTrue);
      expect(await folders.add('/storage/emulated/0/Ringtones'), isFalse);
      expect(await shown(), ['A', 'B']);

      await folders.setEnabled(folders.state.last.path, enabled: false);
      expect(await shown(), ['A']);

      // Only that folder, without the rest of the device.
      await folders.setEnabled(folders.state.last.path, enabled: true);
      await folders.setEnabled('', enabled: false);
      expect(await shown(), ['B']);

      // Kept for the next launch.
      final again = open().read(libraryFoldersProvider);
      expect(again.map((folder) => folder.enabled), [false, true]);
    });

    test('a hidden song keeps its heart', () async {
      await repository.upsertTracks([_song('/music/a.mp3')]);
      final id = (await repository.tracks()).single.id;
      await repository.setFavorite(id, favorite: true);
      await repository.showOnly((_) => false);
      expect(await repository.tracks(), isEmpty);
      await repository.showOnly((_) => true);
      expect((await repository.tracks()).single.isFavorite, isTrue);
    });
  });

  group('Artist grouping', () {
    test('by the song, by the album, or each one named', () async {
      await repository.upsertTracks([
        _song('/music/a.mp3', artist: 'Anna feat. Ben'),
        _song('/music/b.mp3', artist: 'Ben'),
      ]);
      Future<Map<String, int>> by(ArtistGrouping artists) async => {
        for (final group in await repository.groups(
          TrackGroup.artist,
          artists: artists,
        ))
          group.name: group.trackCount,
      };
      expect(await by(ArtistGrouping.track), {'Anna feat. Ben': 1, 'Ben': 1});
      expect(await by(ArtistGrouping.all), {'Anna': 1, 'Ben': 2});
    });
  });

  group('Missing covers', () {
    test('are found by album and artist, without touching files', () async {
      await repository.upsertTracks([
        _song('/music/a.mp3'),
        _song('/music/b.mp3', title: 'Lithium'),
        _song(
          '/music/c.mp3',
          title: 'Blew',
          album: 'Bleach',
          art: '/art/c.jpg',
        ),
      ]);
      channel.answers['a'] = [
        album('Nevermind', artist: 'Someone Else'),
        album('Nevermind (Remastered)'),
      ];
      final app = open();
      final finder = app.read(artworkFinderProvider.notifier);
      expect(await finder.findMissing(), (albums: 1, covers: 1, failed: 0));
      expect(channel.asked.single.query, 'Nirvana Nevermind');
      expect(channel.asked.single.filter, 'albums');

      final songs = {
        for (final track in await repository.tracks()) track.title: track,
      };
      final found = songs['Lithium']!.artPath!;
      expect(await File(found).readAsString(), 'picture');
      expect(songs.values.where(ArtworkFinder.isFound), hasLength(2));

      // A later scan that finds no cover in the file leaves it.
      await repository.upsertTracks([_song('/music/a.mp3')]);
      final after = await repository.tracks();
      expect(
        after.firstWhere((track) => track.uri == '/music/a.mp3').artPath,
        found,
      );

      // One taken off as wrong is not looked for again.
      await finder.remove(after);
      expect(await File(found).exists(), isFalse);
      expect(await finder.findMissing(), (albums: 0, covers: 0, failed: 0));
    });

    test('are looked for again only when the sources did not answer', () async {
      await repository.upsertTracks([_song('/music/a.mp3')]);
      final finder = open().read(artworkFinderProvider.notifier);
      expect(await finder.findMissing(), (albums: 1, covers: 0, failed: 1));
      channel.answers['b'] = const [];
      expect(await finder.findMissing(), (albums: 1, covers: 0, failed: 0));
      expect(await finder.findMissing(), (albums: 0, covers: 0, failed: 0));
    });
  });

  group('Artist pictures', () {
    ExtensionTrackResult person(String name) => ExtensionTrackResult(
      id: name,
      title: name,
      artist: '',
      itemType: 'artist',
      coverUrl: cover,
    );

    Future<ArtistPortrait?> portrait(ProviderContainer app, String name) async {
      app.listen(artistPortraitProvider(name), (_, _) {});
      await app.read(artistPortraitProvider(name).future);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      return app.read(artistPortraitProvider(name).future);
    }

    test('are only looked up when wanted, and by the exact name', () async {
      channel.answers['a'] = [person('Nirvana Tribute'), person('NIRVANA')];
      final app = open();
      expect(await portrait(app, 'Nirvana'), isNull);
      expect(channel.asked, isEmpty);

      app
          .read(keptOptionsProvider.notifier)
          .set(LibraryOptions.artistPictures, true);
      expect(await portrait(app, 'Nirvana'), (uri: cover, custom: false));
      expect(await portrait(app, 'Hole'), isNull);

      // Neither is asked for again.
      final asked = channel.asked.length;
      final again = open();
      expect(await portrait(again, 'Nirvana'), (uri: cover, custom: false));
      expect(await portrait(again, 'Hole'), isNull);
      expect(channel.asked, hasLength(asked));
    });

    test('one the listener chose comes first', () async {
      final app = open();
      final picture = await File('${support.path}/me.png').writeAsString('me');
      final store = app.read(artistPictureStoreProvider);
      await store.setCustom('Nirvana', picture.path);
      final shown = await portrait(app, 'nirvana ');
      expect(shown?.custom, isTrue);
      expect(await File(shown!.uri).readAsString(), 'me');
      await store.removeCustom('Nirvana');
      expect(await File(shown.uri).exists(), isFalse);
      expect(await picture.exists(), isTrue);
    });
  });

  group('Re-enrich', () {
    const found = ExtensionTrackResult(
      id: '1',
      title: 'Come As You Are',
      artist: 'Nirvana',
      album: 'Nevermind (Deluxe)',
      releaseDate: '1991-09-24',
      raw: {'track_number': 3, 'album_artist': 'Nirvana'},
    );

    test('takes the song of the same name by the same artist', () async {
      channel.answers['a'] = [
        const ExtensionTrackResult(
          id: '0',
          title: 'Come As You Are',
          artist: 'A Cover Band',
        ),
        const ExtensionTrackResult(
          id: '2',
          title: 'Come As You Are',
          artist: 'Nirvana',
          duration: Duration(minutes: 5),
        ),
        found,
      ];
      final lookup = open().read(metadataLookupProvider);
      expect((await lookup.song(_song('/music/a.mp3')))?.id, '1');
      expect(
        await lookup.song(_song('/music/a.mp3', title: 'Something else')),
        isNull,
      );
    });

    test('fills only what is missing unless told otherwise', () {
      final song = _song('/music/a.mp3');
      EnrichProposal of({required bool onlyMissing}) => EnrichProposal.of(
        song,
        found,
        wanted: {...EnrichField.values},
        onlyMissing: onlyMissing,
      );
      expect(of(onlyMissing: true).fields, {
        TagField.albumArtist: 'Nirvana',
        TagField.trackNumber: '3',
        TagField.year: '1991',
      });
      expect(
        of(onlyMissing: false).fields[TagField.album],
        'Nevermind (Deluxe)',
      );
    });
  });
}
