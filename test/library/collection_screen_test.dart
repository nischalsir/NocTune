import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/app/providers.dart';
import 'package:noctune/core/theme/noc_palette.dart';
import 'package:noctune/core/theme/noc_theme.dart';
import 'package:noctune/core/widgets/artwork.dart';
import 'package:noctune/core/widgets/pill_button.dart';
import 'package:noctune/data/models/playlist.dart';
import 'package:noctune/data/models/track.dart';
import 'package:noctune/data/repositories/library_repository.dart';
import 'package:noctune/features/library/collection_screen.dart';
import 'package:noctune/features/library/covers.dart';
import 'package:noctune/features/library/material_library_cells.dart';
import 'package:noctune/features/library/share.dart';
import 'package:noctune/features/playback/noc_audio_handler.dart';
import 'package:noctune/third_party/mornye/material/album_carousel.dart';
import 'package:noctune/third_party/mornye/material/app_search_field.dart';
import 'package:noctune/third_party/mornye/material/cover_collage.dart';
import 'package:noctune/third_party/mornye/material/material_look_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Stands in for the library's storage and records what it was asked to do.
class _FakeRepository extends Fake implements LibraryRepository {
  final calls = <String>[];
  List<Track> held = const [];

  @override
  Future<List<Track>> playlistTracks(int playlistId) async => held;

  @override
  Future<void> setPlaylistCover(int playlistId, String? path) async =>
      calls.add('cover $playlistId $path');

  @override
  Future<void> addTracksToPlaylist(int playlistId, List<int> trackIds) async =>
      calls.add('add $playlistId $trackIds');
}

// Hands back a fixed picture in place of the system's picker.
class _FakeCovers extends Fake implements CoverStore {
  final discarded = <String?>[];

  @override
  Future<String?> pick() async => '/covers/mine.jpg';

  @override
  Future<void> discard(String? path) async => discarded.add(path);
}

class _FakeHandler extends Fake implements NocAudioHandler {
  final calls = <String>[];

  @override
  Future<void> playTracks(List<Track> tracks, {int initialIndex = 0}) async =>
      calls.add('play ${tracks[initialIndex].title} of ${tracks.length}');

  @override
  Future<void> setShuffleMode(AudioServiceShuffleMode shuffleMode) async =>
      calls.add('shuffle ${shuffleMode.name}');
}

Track _track(int id, String title, {String? art, int minutes = 3}) => Track(
  id: id,
  uri: '/music/$title.flac',
  fileName: '$title.flac',
  folder: '/music',
  title: title,
  artist: 'Aurora',
  album: 'Skyline',
  duration: Duration(minutes: minutes),
  artPath: art,
  dateAdded: DateTime(2026),
  dateModified: DateTime(2026),
);

final _playlist = Playlist(
  id: 4,
  name: 'Night drive',
  createdAt: DateTime(2026),
  trackCount: 3,
);

void main() {
  final album = [
    _track(1, 'One', art: '/art/a.jpg'),
    _track(2, 'Two', art: '/art/b.jpg', minutes: 62),
    _track(3, 'Three', art: '/art/c.jpg'),
    _track(4, 'Four', art: '/art/a.jpg'),
  ];

  late _FakeRepository repository;
  late _FakeCovers covers;

  Future<void> settle(WidgetTester tester) async {
    for (var frame = 0; frame < 12; frame++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<_FakeHandler> pump(
    WidgetTester tester, {
    required Widget page,
    List<Track> tracks = const [],
    List<Track> library = const [],
    Playlist? saved,
    List<TrackGroupSummary> groups = const [],
    Size size = const Size(390, 844),
    Brightness brightness = Brightness.dark,
    bool material = false,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final handler = _FakeHandler();
    repository = _FakeRepository()..held = tracks;
    covers = _FakeCovers();
    SharedPreferences.setMockInitialValues({
      if (material) 'theme_style': 'material',
    });
    final preferences = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          audioHandlerProvider.overrideWithValue(handler),
          libraryRepositoryProvider.overrideWithValue(repository),
          sharedPreferencesProvider.overrideWithValue(preferences),
          coverStoreProvider.overrideWithValue(covers),
          allTracksProvider.overrideWith((ref) => library),
          favoritesProvider.overrideWith((ref) => tracks),
          currentMediaItemProvider.overrideWith((ref) => Stream.value(null)),
          groupTracksProvider.overrideWith((ref, key) => tracks),
          playlistTracksProvider.overrideWith((ref, id) => tracks),
          playlistsProvider.overrideWith((ref) => [saved ?? _playlist]),
          trackGroupsProvider.overrideWith((ref, group) => groups),
          tracksByIdsProvider.overrideWith((ref, ids) => tracks),
        ],
        child: MaterialApp(
          theme: material
              ? MaterialLookTheme.build(
                  brightness,
                  wallpaper: null,
                  seed: Colors.red,
                  pureBlack: false,
                  softLight: false,
                  fontFamily: null,
                )
              : buildNocTheme(brightness, NocAccent.red),
          home: Scaffold(body: page),
        ),
      ),
    );
    // The Material look's shapes never rest.
    material ? await settle(tester) : await tester.pumpAndSettle();
    return handler;
  }

  const albumPage = GroupScreen(group: TrackGroup.album, name: 'Skyline');
  final playlistPage = PlaylistScreen(playlist: _playlist);

  // The cover at the top of the page.
  Finder cover() => find.descendant(
    of: find.byKey(const ValueKey('collection-covers')),
    matching: find.byType(Artwork),
  );

  testWidgets('shows the name, how many tracks and how long they run', (
    tester,
  ) async {
    await pump(tester, page: albumPage, tracks: album);

    expect(find.text('Skyline'), findsWidgets);
    // 3 + 62 + 3 + 3 minutes.
    expect(find.text('4 songs · 1 h 11 min'), findsOneWidget);
    expect(find.text('One'), findsOneWidget);
    expect(find.text('Four'), findsOneWidget);
  });

  testWidgets('counts a single track in the singular', (tester) async {
    await pump(tester, page: albumPage, tracks: [album.first]);

    expect(find.text('1 song · 3 min'), findsOneWidget);
  });

  testWidgets('Play starts the list in order', (tester) async {
    final handler = await pump(tester, page: albumPage, tracks: album);

    await tester.tap(find.text('Play'));
    await tester.pumpAndSettle();

    expect(handler.calls, ['play One of 4', 'shuffle none']);
  });

  testWidgets('Shuffle starts the list shuffled', (tester) async {
    final handler = await pump(tester, page: albumPage, tracks: album);

    await tester.tap(find.byTooltip('Shuffle'));
    await tester.pumpAndSettle();

    expect(handler.calls, [matches(r'^play \w+ of 4$'), 'shuffle all']);
  });

  testWidgets('tapping a track plays the list from there', (tester) async {
    final handler = await pump(tester, page: albumPage, tracks: album);

    await tester.tap(find.text('Three'));

    expect(handler.calls, ['play Three of 4']);
  });

  testWidgets('stands the first cover its songs have at the top', (
    tester,
  ) async {
    await pump(
      tester,
      page: albumPage,
      tracks: [_track(9, 'Nine'), ...album.skip(1)],
    );

    expect(tester.widget<Artwork>(cover()).path, '/art/b.jpg');
  });

  testWidgets('numbers the songs of an album under their discs', (
    tester,
  ) async {
    final handler = await pump(
      tester,
      page: albumPage,
      tracks: [
        for (final (id, disc, number) in [(1, 1, 1), (2, 1, 2), (3, 2, 1)])
          Track(
            id: id,
            uri: '/music/$id.flac',
            fileName: '$id.flac',
            folder: '/music',
            title: 'Song $id',
            artist: id == 2 ? 'Guest' : 'Aurora',
            albumArtist: 'Aurora',
            discNumber: disc,
            trackNumber: number,
            year: 2024,
            dateAdded: DateTime(2026),
            dateModified: DateTime(2026),
          ),
      ],
    );

    expect(find.text('2024 · 3 songs · 0 min'), findsOneWidget);
    expect(find.text('Disc 1'), findsOneWidget);
    expect(find.text('Disc 2'), findsOneWidget);
    expect(find.text('1'), findsNWidgets(2));
    // Only an artist who is not the album's is named on a row.
    expect(find.text('Guest'), findsOneWidget);
    expect(find.text('Aurora'), findsOneWidget);

    await tester.ensureVisible(find.text('Song 3'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Song 3'));
    expect(handler.calls, ['play Song 3 of 3']);
  });

  testWidgets('an album ends with its artist\'s others and its genre\'s', (
    tester,
  ) async {
    Track of(int id, String album, String artist, String genre) => Track(
      id: id,
      uri: '/music/$id.flac',
      fileName: '$id.flac',
      folder: '/music',
      title: 'Song $id',
      artist: artist,
      album: album,
      genre: genre,
      duration: const Duration(minutes: 3, seconds: 10),
      year: 2025,
      dateAdded: DateTime(2026),
      dateModified: DateTime(2026),
    );
    final skyline = [of(1, 'Skyline', 'Aurora', 'Pop')];
    await pump(
      tester,
      page: albumPage,
      tracks: skyline,
      library: [
        ...skyline,
        of(2, 'Dawn', 'Aurora', 'Pop'),
        of(3, 'Lagoon', 'Marlowe', 'Pop'),
        of(4, 'Riffs', 'Odd', 'Rock'),
      ],
      groups: [
        for (final (name, artist) in [
          ('Skyline', 'Aurora'),
          ('Dawn', 'Aurora'),
          ('Lagoon', 'Marlowe'),
          ('Riffs', 'Odd'),
        ])
          TrackGroupSummary(
            name: name,
            trackCount: 1,
            artist: artist,
            year: 2023,
          ),
      ],
    );

    expect(find.text('3:10'), findsOneWidget);
    expect(find.text('1 song, 3 minutes'), findsOneWidget);
    await tester.drag(find.text('Song 1'), const Offset(0, -600));
    await tester.pumpAndSettle();
    expect(find.text('More by Aurora'), findsOneWidget);
    expect(find.text('Dawn'), findsOneWidget);
    expect(find.text('2023'), findsOneWidget);
    expect(find.text('You might also like'), findsOneWidget);
    expect(find.text('Marlowe'), findsOneWidget);
    expect(find.text('Riffs'), findsNothing);
    // Nothing is suggested without an online source.
    expect(find.text('Suggested songs'), findsNothing);
  });

  testWidgets('a mix has its covers across the top and says what it is', (
    tester,
  ) async {
    await pump(
      tester,
      page: const MixScreen(
        title: 'Favorites Mix',
        trackIds: [1, 2, 3, 4],
        subtitle: 'Aurora and more',
      ),
      tracks: [
        for (var i = 1; i <= 12; i++)
          Track(
            id: i,
            uri: '/music/$i.flac',
            fileName: '$i.flac',
            folder: '/music',
            title: 'Song $i',
            artist: 'Aurora',
            album: 'Album $i',
            artPath: '/art/$i.jpg',
            dateAdded: DateTime(2026),
            dateModified: DateTime(2026),
          ),
      ],
    );

    expect(tester.getTopLeft(cover().first), Offset.zero);
    expect(cover(), findsNWidgets(4));
    expect(find.text('Aurora and more'), findsOneWidget);
    expect(find.text('Made from your Library, updated daily'), findsOneWidget);

    // The small title comes once the large one is under the bar.
    double small() => tester
        .widget<AnimatedOpacity>(
          find.ancestor(
            of: find.text('Favorites Mix').last,
            matching: find.byType(AnimatedOpacity),
          ),
        )
        .opacity;
    expect(small(), 0);
    await tester.drag(find.text('Song 1'), const Offset(0, -500));
    await tester.pumpAndSettle();
    expect(small(), 1);

    // The search has the page to itself.
    await tester.tap(find.byTooltip('Search'));
    await tester.pumpAndSettle();
    expect(cover(), findsNothing);
    await tester.enterText(find.byType(TextField), 'song 12');
    await tester.pumpAndSettle();
    expect(find.text('Song 12'), findsOneWidget);
    expect(find.text('Song 11'), findsNothing);
  });

  testWidgets('finds a song in the list', (tester) async {
    final handler = await pump(tester, page: albumPage, tracks: album);

    await tester.tap(find.byTooltip('Options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Find a song'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'thr');
    await tester.pumpAndSettle();

    expect(find.text('One'), findsNothing);
    await tester.tap(find.text('Three'));
    expect(handler.calls, ['play Three of 1']);
  });

  group('favourites', () {
    testWidgets('open as a page like an album', (tester) async {
      final handler = await pump(
        tester,
        page: const FavouritesScreen(),
        tracks: album,
      );

      expect(find.text('Favourites'), findsWidgets);
      expect(find.text('4 songs · 1 h 11 min'), findsOneWidget);
      await tester.tap(find.byTooltip('Shuffle'));
      await tester.pumpAndSettle();
      expect(handler.calls, [matches(r'^play \w+ of 4$'), 'shuffle all']);
    });

    testWidgets('take a cover the user picks, in front of the others', (
      tester,
    ) async {
      await pump(tester, page: const FavouritesScreen(), tracks: album);
      expect(tester.widget<Artwork>(cover()).path, '/art/a.jpg');

      await tester.tap(find.byTooltip('Favourites options'));
      await tester.pumpAndSettle();
      // There is nothing to remove until a cover has been chosen.
      expect(find.text('Remove cover'), findsNothing);
      await tester.tap(find.text('Change cover'));
      await tester.pumpAndSettle();

      expect(tester.widget<Artwork>(cover()).path, '/covers/mine.jpg');
      final preferences = await SharedPreferences.getInstance();
      expect(preferences.getString('favourites_cover'), '/covers/mine.jpg');

      await tester.tap(find.byTooltip('Favourites options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove cover'));
      await tester.pumpAndSettle();

      expect(tester.widget<Artwork>(cover()).path, '/art/a.jpg');
      expect(preferences.getString('favourites_cover'), isNull);
      // The picture that was replaced is not left behind.
      expect(covers.discarded, [null, '/covers/mine.jpg']);
    });
  });

  group('a playlist', () {
    testWidgets('is given a cover from its menu', (tester) async {
      await pump(tester, page: playlistPage, tracks: album);

      await tester.tap(find.byTooltip('Playlist options'));
      await tester.pumpAndSettle();
      expect(find.text('Remove cover'), findsNothing);
      await tester.tap(find.text('Change cover'));
      await tester.pumpAndSettle();

      expect(repository.calls, ['cover 4 /covers/mine.jpg']);
    });

    testWidgets('shows its own cover in front and can drop it', (tester) async {
      await pump(
        tester,
        page: playlistPage,
        tracks: album,
        saved: Playlist(
          id: 4,
          name: 'Night drive',
          createdAt: DateTime(2026),
          trackCount: 4,
          coverPath: '/covers/old.jpg',
        ),
      );
      expect(tester.widget<Artwork>(cover()).path, '/covers/old.jpg');

      await tester.tap(find.byTooltip('Playlist options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove cover'));
      await tester.pumpAndSettle();

      expect(repository.calls, ['cover 4 null']);
      expect(covers.discarded, ['/covers/old.jpg']);
    });

    testWidgets('is filled by ticking tracks from the library', (tester) async {
      final library = [
        ...album,
        _track(5, 'Five'),
        _track(6, 'Six'),
        _track(7, 'Seven'),
      ];
      await pump(tester, page: playlistPage, tracks: album, library: library);

      await tester.tap(find.byTooltip('Playlist options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add songs'));
      await tester.pumpAndSettle();

      // Nothing is ticked yet, and what it already holds says so.
      expect(
        tester.widget<PillButton>(find.widgetWithText(PillButton, 'Add')).onTap,
        isNull,
      );
      expect(find.text('Added'), findsNWidgets(4));

      await tester.tap(find.text('Seven'));
      await tester.tap(find.text('Five'));
      // A track already in it cannot be ticked again.
      await tester.tap(find.text('Two'));
      await tester.pump();
      expect(find.text('Add 2'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'six');
      await tester.pump();
      expect(find.text('Five'), findsNothing);
      await tester.tap(find.text('Six'));
      await tester.pump();

      await tester.tap(find.text('Add 3'));
      await tester.pumpAndSettle();

      // In the order they were ticked.
      expect(repository.calls, ['add 4 [7, 5, 6]']);
    });

    testWidgets('offers to add tracks while it is empty', (tester) async {
      await pump(tester, page: playlistPage, library: album);

      await tester.tap(find.text('Add songs'));
      await tester.pumpAndSettle();

      expect(find.text('One'), findsOneWidget);
      expect(find.text('Added'), findsNothing);
    });
  });

  testWidgets('a playlist can be renamed or deleted from its menu', (
    tester,
  ) async {
    await pump(tester, page: playlistPage, tracks: album);
    expect(find.text('Night drive'), findsWidgets);

    await tester.tap(find.byTooltip('Playlist options'));
    await tester.pumpAndSettle();

    expect(find.text('Rename'), findsOneWidget);
    expect(find.text('Delete playlist'), findsOneWidget);
  });

  testWidgets('an album is pinned to Home from its menu', (tester) async {
    await pump(tester, page: albumPage, tracks: album);
    expect(find.byTooltip('Playlist options'), findsNothing);

    await tester.tap(find.byTooltip('Options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pin to Home'));
    await tester.pumpAndSettle();
    expect(find.text('Pinned to Home: Skyline'), findsOneWidget);

    await tester.tap(find.byTooltip('Options'));
    await tester.pumpAndSettle();
    expect(find.text('Unpin from Home'), findsOneWidget);
  });

  test('a playlist is shared as its name and songs', () {
    expect(
      playlistShareText('Night drive ', album.take(2).toList()),
      'Night drive\n\n1. One - Aurora\n2. Two - Aurora',
    );
    final long = [for (var i = 0; i < 203; i++) album.first];
    expect(playlistShareText('Long', long), endsWith('\nand 3 more'));
  });

  testWidgets('an empty playlist says so and offers nothing to play', (
    tester,
  ) async {
    await pump(tester, page: playlistPage);

    expect(find.text('This playlist is empty'), findsOneWidget);
    expect(find.text('0 songs'), findsOneWidget);
    expect(find.text('Play'), findsNothing);
    expect(find.byTooltip('Shuffle'), findsNothing);
  });

  testWidgets('the back button leaves the page', (tester) async {
    await pump(
      tester,
      tracks: album,
      page: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () =>
                Navigator.of(context)
                    .push(MaterialPageRoute<void>(builder: (_) => albumPage)),
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('Skyline'), findsWidgets);

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();

    expect(find.text('Skyline'), findsNothing);
  });

  for (final (kind, page) in [
    ('playlist', playlistPage),
    ('album', albumPage),
    ('mix', const MixScreen(title: 'Night drive', trackIds: [1])),
  ])
    for (final (name, size, scale, brightness) in [
      ('a small phone', const Size(320, 568), 1.0, Brightness.dark),
      (
        'a small phone with large text',
        const Size(320, 568),
        2.0,
        Brightness.dark,
      ),
      ('a phone in landscape', const Size(844, 390), 1.0, Brightness.light),
      ('a tablet', const Size(800, 1200), 1.0, Brightness.light),
    ]) {
      testWidgets('a $kind lays out without overflow on $name', (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

        await pump(
          tester,
          page: page,
          tracks: album,
          size: size,
          brightness: brightness,
        );

        expect(tester.takeException(), isNull);
        expect(
          find.text(kind == 'album' ? 'Skyline' : 'Night drive'),
          findsWidgets,
        );
      });
    }

  group('in the Material look', () {
    Track song(int id, {String album = 'Skyline', int disc = 1}) => Track(
      id: id,
      uri: '/music/$id.flac',
      fileName: '$id.flac',
      folder: '/music',
      title: 'Song $id',
      artist: id == 2 ? 'Guest' : 'Aurora',
      albumArtist: 'Aurora',
      album: album,
      discNumber: disc,
      trackNumber: id,
      artPath: '/art/$album.jpg',
      duration: const Duration(minutes: 3, seconds: 10),
      dateAdded: DateTime(2026),
      dateModified: DateTime(2026),
    );

    testWidgets('an album plays, shuffles and numbers its discs', (
      tester,
    ) async {
      final handler = await pump(
        tester,
        material: true,
        page: albumPage,
        tracks: [song(1), song(2), song(3, disc: 2)],
      );

      expect(find.byType(CoverCollage), findsNothing);
      expect(find.byType(LibrarySongRow), findsNWidgets(3));
      expect(find.text('Disc 1'), findsOneWidget);
      expect(find.text('Disc 2'), findsOneWidget);
      expect(find.text('Guest'), findsOneWidget);

      await tester.tap(find.byTooltip('Play').first);
      await settle(tester);
      await tester.tap(find.byTooltip('Shuffle').first);
      await settle(tester);
      expect(handler.calls, [
        'play Song 1 of 3',
        'shuffle none',
        matches(r'^play Song \d of 3$'),
        'shuffle all',
      ]);
    });

    testWidgets('a mix is led by several covers, an artist by the albums', (
      tester,
    ) async {
      final songs = [for (var id = 1; id <= 4; id++) song(id, album: 'A$id')];
      await pump(
        tester,
        material: true,
        page: const MixScreen(
          title: 'Favorites Mix',
          trackIds: [1, 2, 3, 4],
          subtitle: 'Aurora and more',
        ),
        tracks: songs,
      );
      expect(find.byType(CoverCollage), findsWidgets);
      expect(find.text('Aurora and more'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await pump(
        tester,
        material: true,
        page: const GroupScreen(group: TrackGroup.artist, name: 'Aurora'),
        tracks: songs,
        groups: [
          for (final song in songs)
            TrackGroupSummary(name: song.album!, trackCount: 1),
        ],
      );
      expect(find.byType(CoverCollage), findsNothing);
      expect(find.byType(AlbumCarousel), findsOneWidget);

      await tester.tap(find.text('Albums'));
      await settle(tester);
      expect(find.byType(LibraryAlbumCell), findsNWidgets(4));
    });

    testWidgets('the search takes the place of the cover until Back', (
      tester,
    ) async {
      await pump(
        tester,
        material: true,
        page: albumPage,
        tracks: [song(1), song(2)],
      );
      await tester.tap(find.byTooltip('Options'));
      await settle(tester);
      await tester.tap(find.text('Find a song'));
      await settle(tester);
      expect(find.byTooltip('Shuffle'), findsNothing);

      await tester.enterText(find.byType(AppSearchField), 'guest');
      await settle(tester);
      expect(find.byType(LibrarySongRow), findsOneWidget);
      await tester.enterText(find.byType(AppSearchField), 'zzz');
      await settle(tester);
      expect(find.text('No matches'), findsOneWidget);

      await tester.binding.handlePopRoute();
      await settle(tester);
      expect(find.byType(AppSearchField), findsNothing);
      expect(find.byType(LibrarySongRow), findsNWidgets(2));
    });

    for (final size in const [Size(320, 568), Size(844, 390)]) {
      testWidgets('fits $size with large text', (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = 1.6;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await pump(
          tester,
          material: true,
          size: size,
          page: albumPage,
          tracks: [song(1), song(2)],
        );
        await tester.drag(find.byType(CustomScrollView), const Offset(0, -250));
        await settle(tester);
        expect(tester.takeException(), isNull);
      });
    }
  });
}
