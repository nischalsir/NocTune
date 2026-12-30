import 'dart:convert';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/app/providers.dart';
import 'package:noctune/core/theme/noc_palette.dart';
import 'package:noctune/core/theme/noc_theme.dart';
import 'package:noctune/core/widgets/play_pause_icon.dart';
import 'package:noctune/data/db/app_database.dart';
import 'package:noctune/data/models/track.dart';
import 'package:noctune/data/repositories/library_repository.dart';
import 'package:noctune/features/extensions/extension_channel.dart';
import 'package:noctune/features/extensions/extension_controller.dart';
import 'package:noctune/features/extensions/extension_models.dart';
import 'package:noctune/features/library/covers.dart';
import 'package:noctune/features/library/delete_track.dart';
import 'package:noctune/features/library/library_screen.dart';
import 'package:noctune/features/library/library_view.dart';
import 'package:noctune/features/library/scan/scan_controller.dart';
import 'package:noctune/features/library/track_tile.dart';
import 'package:noctune/features/playback/noc_audio_handler.dart';
import 'package:noctune/features/playback/playback_mapping.dart';
import 'package:noctune/third_party/mornye/material/material_look_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _FakeHandler extends Fake implements NocAudioHandler {
  final calls = <String>[];

  @override
  Future<void> playTracks(List<Track> tracks, {int initialIndex = 0}) async =>
      calls.add('play ${tracks[initialIndex].title} of ${tracks.length}');

  @override
  Future<void> playNext(Track track) async => calls.add('next ${track.title}');

  @override
  Future<void> playAllNext(List<Track> tracks) async =>
      calls.add('next ${[for (final track in tracks) track.title]}');

  @override
  Future<void> addQueueItem(MediaItem mediaItem) async =>
      calls.add('queue ${mediaItem.title}');

  @override
  Future<void> setShuffleMode(AudioServiceShuffleMode shuffleMode) async =>
      calls.add('shuffle ${shuffleMode.name}');

  @override
  Future<void> play() async => calls.add('resume');

  @override
  Future<void> pause() async => calls.add('pause');

  @override
  Future<void> removeTrack(Track track) async =>
      calls.add('drop ${track.title}');
}

class _Extensions extends ExtensionChannel {
  const _Extensions();

  @override
  bool get isSupported => true;

  @override
  Future<List<InstalledExtension>> init({required String musicDir}) async =>
      const [];

  @override
  Future<List<InstalledExtension>> list() async => const [];
}

class _IdleScanController extends ScanController {
  @override
  ScanState build() => const ScanIdle();
}

void main() {
  late Database db;
  late LibraryRepository repository;
  late _FakeHandler handler;
  var opened = 0;

  setUpAll(sqfliteFfiInit);

  // The database does real IO, which only makes progress outside the fake
  // clock that widget tests run under.
  Future<void> settle(WidgetTester tester) async {
    // Fixed pumps rather than pumpAndSettle, which never settles while a
    // loading spinner is animating.
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      // A page's way in leaves out the time its first frames took.
      for (var frame = 0; frame < 4; frame++) {
        await tester.pump(const Duration(milliseconds: 17));
      }
      await tester.pump(const Duration(milliseconds: 400));
    }
  }

  // [current] is the title of the track loaded in the player, if any.
  Future<void> pump(
    WidgetTester tester, {
    String? current,
    bool playing = true,
    bool material = false,
    Map<String, Object> saved = const {},
  }) async {
    // Tall enough for every section and the songs under their headings.
    tester.view.physicalSize = const Size(400, 1300);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.runAsync(() async {
      db = await AppDatabase.open(
        path: inMemoryDatabasePath,
        factory: databaseFactoryFfi,
      );
      repository = LibraryRepository(db);
      await repository.upsertTracks([
        for (final (title, artist, album) in [
          ('One', 'Aurora', 'Skyline'),
          ('Two', 'Aurora', 'Skyline'),
          ('Three', 'Nova', 'Horizon'),
        ])
          Track(
            uri: '/music/$title.flac',
            fileName: '$title.flac',
            folder: '/music',
            title: title,
            artist: artist,
            album: album,
            duration: const Duration(minutes: 3),
            dateAdded: DateTime(2026),
            dateModified: DateTime(2026),
          ),
      ]);
    });
    addTearDown(() => tester.runAsync(db.close));
    final loaded = current == null
        ? null
        : (await tester.runAsync(repository.tracks))!
              .firstWhere((track) => track.title == current);
    handler = _FakeHandler();
    SharedPreferences.setMockInitialValues(saved);
    final preferences = await SharedPreferences.getInstance();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          libraryRepositoryProvider.overrideWithValue(repository),
          sharedPreferencesProvider.overrideWithValue(preferences),
          audioHandlerProvider.overrideWithValue(handler),
          currentMediaItemProvider.overrideWith(
            (ref) => Stream.value(
              loaded == null ? null : mediaItemFromTrack(loaded),
            ),
          ),
          if (loaded != null)
            playbackStateProvider.overrideWith(
              (ref) => Stream.value(PlaybackState(playing: playing)),
            ),
          scanControllerProvider.overrideWith(_IdleScanController.new),
          extensionChannelProvider.overrideWithValue(const _Extensions()),
          coverStoreProvider.overrideWithValue(const CoverStore('nowhere')),
          trackFileDeleterProvider.overrideWithValue(Stream.fromIterable),
        ],
        child: MaterialApp(
          theme: material
              ? MaterialLookTheme.build(
                  Brightness.dark,
                  wallpaper: null,
                  seed: const Color(0xFFBA1A1A),
                  pureBlack: false,
                  softLight: false,
                  fontFamily: null,
                )
              : buildNocTheme(Brightness.dark, NocAccent.red),
          home: Scaffold(body: LibraryScreen(onOpenSettings: () => opened++)),
        ),
      ),
    );
    await settle(tester);
  }

  Future<void> open(WidgetTester tester, String section) async {
    await tester.tap(find.text(section).last);
    await settle(tester);
  }

  Future<void> tip(WidgetTester tester, String tooltip) async {
    await tester.tap(find.byTooltip(tooltip).last);
    await settle(tester);
  }

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.tap(find.text(text).last);
    await settle(tester);
  }

  double top(WidgetTester tester, String text) =>
      tester.getTopLeft(find.text(text).last).dy;

  Finder inRow(String title, Finder matching) => find.descendant(
    of: find.ancestor(of: find.text(title), matching: find.byType(InkWell)),
    matching: matching,
  );

  Future<Map<String, Object?>> view() async => jsonDecode(
    (await SharedPreferences.getInstance()).getString('library_view')!,
  ) as Map<String, Object?>;

  group('the first page', () {
    testWidgets('lists the sections over the albums added last', (
      tester,
    ) async {
      await pump(tester);

      var above = top(tester, 'Library');
      for (final section in LibrarySection.values) {
        expect(find.text(section.label), findsOneWidget);
        expect(top(tester, section.label), greaterThan(above));
        above = top(tester, section.label);
      }
      expect(top(tester, 'Recently Added'), greaterThan(above));
      expect(find.text('Skyline'), findsOneWidget);
      expect(find.text('Horizon'), findsOneWidget);

      await tip(tester, 'Settings');
      expect(opened, 1);
    });

    testWidgets('hides and moves sections, and keeps them so', (tester) async {
      await pump(tester);

      await tip(tester, 'Edit sections');
      await tap(tester, 'Genres');
      final row = tester.getCenter(find.text('Songs'));
      final hold = await tester.startGesture(row);
      await tester.pump(const Duration(milliseconds: 700));
      await hold.moveTo(row - const Offset(0, 100));
      await tester.pump();
      await hold.moveTo(row - const Offset(0, 330));
      await tester.pump(const Duration(milliseconds: 300));
      await hold.up();
      await settle(tester);
      // Still listed, to be turned on again.
      expect(find.text('Genres'), findsOneWidget);
      await tip(tester, 'Done');

      expect(find.text('Genres'), findsNothing);
      expect(top(tester, 'Songs'), lessThan(top(tester, 'Playlists')));
      final kept = await view();
      expect(kept['hidden'], ['genres']);
      expect((kept['order']! as List).first, 'tracks');
    });

    testWidgets('keeps at least one section', (tester) async {
      await pump(tester);

      await tip(tester, 'Edit sections');
      for (final section in LibrarySection.values) {
        await tester.tap(find.text(section.label));
        await tester.pump();
      }
      await settle(tester);
      // Back ends the editing before anything else.
      await tester.binding.handlePopRoute();
      await settle(tester);

      expect(find.text(LibrarySection.values.last.label), findsOneWidget);
      expect(find.text('Playlists'), findsNothing);
    });

    testWidgets('opens as it was left last time', (tester) async {
      await pump(
        tester,
        saved: {
          // 'gone' is a section that no longer exists.
          'library_view':
              '{"order":["albums","gone","playlists"],"hidden":["folders"]}',
        },
      );

      expect(find.text('Folders'), findsNothing);
      expect(top(tester, 'Albums'), lessThan(top(tester, 'Playlists')));
    });

    testWidgets('a damaged setting still gives a library', (tester) async {
      await pump(
        tester,
        saved: {'library_view': '{"order":', 'library_view_playlists': '[3]'},
      );

      expect(find.text('Folders'), findsOneWidget);
    });

    testWidgets('searches songs, artists and albums in place', (tester) async {
      await pump(tester);

      await tip(tester, 'Search the library');
      await tester.enterText(find.byType(TextField), 'nova');
      await settle(tester);

      expect(find.text('Nova'), findsWidgets);
      expect(find.text('Three'), findsOneWidget);
      expect(find.text('One'), findsNothing);
      expect(find.text('Folders'), findsNothing);
      await tester.tap(find.text('Three'));
      expect(handler.calls, ['play Three of 1']);

      await tester.enterText(find.byType(TextField), 'sky');
      await settle(tester);
      expect(find.text('Skyline'), findsWidgets);

      await tester.enterText(find.byType(TextField), 'zzz');
      await settle(tester);
      expect(find.text('No matches'), findsOneWidget);

      // Back closes the search before anything else.
      await tester.binding.handlePopRoute();
      await settle(tester);
      expect(find.text('No matches'), findsNothing);
      expect(find.text('Folders'), findsOneWidget);
    });
  });

  group('Songs', () {
    testWidgets('lists them under letters and plays from the tapped one', (
      tester,
    ) async {
      await pump(tester);
      await open(tester, 'Songs');

      expect(find.text('3 songs'), findsOneWidget);
      expect(top(tester, 'O'), lessThan(top(tester, 'One')));
      expect(top(tester, 'T'), greaterThan(top(tester, 'One')));
      await tester.tap(find.text('Two'));

      // The whole list, not only the songs under its letter.
      expect(handler.calls, ['play Two of 3']);
    });

    testWidgets('Shuffle plays all of them in any order', (tester) async {
      await pump(tester);
      await open(tester, 'Songs');

      await tap(tester, 'Shuffle');

      expect(handler.calls.first, matches(r'^play \w+ of 3$'));
      expect(handler.calls.last, 'shuffle all');
    });

    testWidgets('the round button on a row plays from that song', (
      tester,
    ) async {
      await pump(tester);
      await open(tester, 'Songs');

      await tester.tap(inRow('Three', find.byIcon(CupertinoIcons.play_fill)));

      expect(handler.calls, ['play Three of 3']);
    });

    testWidgets('the round button of the song that is playing pauses it', (
      tester,
    ) async {
      await pump(tester, current: 'Two');
      await open(tester, 'Songs');

      expect(inRow('Two', _playPause(playing: true)), findsOneWidget);
      // Every other row still offers to play.
      expect(
        inRow('One', find.byIcon(CupertinoIcons.play_fill)),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel('Pause'), findsOneWidget);

      await tester.tap(inRow('Two', _playPause(playing: true)));

      expect(handler.calls, ['pause']);
    });

    testWidgets('and carries on with it when it is paused', (tester) async {
      await pump(tester, current: 'Two', playing: false);
      await open(tester, 'Songs');

      await tester.tap(inRow('Two', _playPause(playing: false)));

      // From where it stopped, not from the start of the song.
      expect(handler.calls, ['resume']);
    });

    testWidgets('are sorted as chosen, and stay so', (tester) async {
      await pump(tester);
      await open(tester, 'Songs');

      await tap(tester, 'Title A–Z');
      await tap(tester, 'Artist Z–A');

      expect(top(tester, 'Three'), lessThan(top(tester, 'One')));
      expect(find.text('Artist Z–A'), findsOneWidget);
      final preferences = await SharedPreferences.getInstance();
      expect(preferences.getString('library_sort'), 'artist');
      expect(preferences.getBool('library_sort_ascending'), isFalse);
    });

    testWidgets('open in the order they were left in', (tester) async {
      await pump(
        tester,
        saved: {'library_sort': 'artist', 'library_sort_ascending': false},
      );
      await open(tester, 'Songs');

      expect(top(tester, 'Three'), lessThan(top(tester, 'One')));
    });

    testWidgets('are narrowed down by the filter, and stay so', (tester) async {
      await pump(tester);
      await open(tester, 'Songs');

      await tip(tester, 'Filter');
      await tap(tester, 'Hi-Res');
      await tap(tester, 'Apply');

      expect(find.text('No songs match the filter'), findsOneWidget);
      expect((await view())['quality'], 'hiRes');

      await tip(tester, 'Filter');
      await tap(tester, 'Reset');
      await tap(tester, 'Apply');
      expect(find.text('One'), findsOneWidget);
    });

    testWidgets('show as covers instead, and stay so', (tester) async {
      await pump(tester);
      await open(tester, 'Songs');

      await tip(tester, 'Show as grid');

      expect(find.byType(TrackTile), findsNothing);
      expect(find.text('One'), findsOneWidget);
      expect((await view())['grid'], isTrue);
      await tester.tap(find.text('One'));
      expect(handler.calls, ['play One of 3']);
    });

    testWidgets('a song is queued and favourited from its menu', (
      tester,
    ) async {
      await pump(tester);
      await open(tester, 'Songs');

      // The menu is a press and hold away.
      await tester.longPress(find.text('One'));
      await settle(tester);
      await tap(tester, 'Play next');
      expect(handler.calls, ['next One']);

      await tester.longPress(find.text('One'));
      await settle(tester);
      await tap(tester, 'Add to favourites');
      await tip(tester, 'Back');

      await open(tester, 'Favourites');
      expect(find.text('One'), findsOneWidget);
      expect(find.text('Two'), findsNothing);
      expect(find.text('1 song · 3 min'), findsOneWidget);
    });

    testWidgets('several are picked and queued, liked or listed at once', (
      tester,
    ) async {
      await pump(tester);
      await open(tester, 'Songs');

      await tester.longPress(find.text('One'));
      await settle(tester);
      await tap(tester, 'Select');
      expect(find.text('1 selected'), findsOneWidget);
      await tap(tester, 'Three');
      expect(find.text('2 selected'), findsOneWidget);
      // Picking plays nothing.
      expect(handler.calls, isEmpty);

      await tap(tester, 'Add to queue');
      expect(handler.calls, ['queue One', 'queue Three']);
      expect(find.text('2 selected'), findsNothing);

      await tip(tester, 'Select songs');
      await tap(tester, 'Select all');
      expect(find.text('3 selected'), findsOneWidget);
      await tap(tester, 'Favourite');
      final liked = await tester.runAsync(repository.favorites);
      expect(liked, hasLength(3));

      // Back ends the picking, not the page.
      await tip(tester, 'Select songs');
      await tester.binding.handlePopRoute();
      await settle(tester);
      expect(find.text('0 selected'), findsNothing);
      expect(find.text('3 songs'), findsOneWidget);
    });

    testWidgets('several are deleted after asking', (tester) async {
      await pump(tester);
      await open(tester, 'Songs');
      await tip(tester, 'Select songs');
      await tap(tester, 'One');
      await tap(tester, 'Two');

      await tap(tester, 'Delete from device');
      expect(find.text('Delete 2 songs?'), findsOneWidget);
      await tap(tester, 'Cancel');
      expect(await tester.runAsync(repository.tracks), hasLength(3));

      await tip(tester, 'Select songs');
      await tap(tester, 'One');
      await tap(tester, 'Two');
      await tap(tester, 'Delete from device');
      await tap(tester, 'Delete');

      expect(handler.calls, ['drop One', 'drop Two']);
      final left = await tester.runAsync(repository.tracks);
      expect(left!.map((track) => track.title), ['Three']);
      expect(find.text('One'), findsNothing);
    });
  });

  group('Albums', () {
    testWidgets('open with their songs', (tester) async {
      await pump(tester);
      await open(tester, 'Albums');
      expect(find.text('2 albums'), findsOneWidget);

      await tap(tester, 'Skyline');

      expect(find.text('2 songs · 6 min'), findsOneWidget);
      expect(find.text('One'), findsOneWidget);
      expect(find.text('Three'), findsNothing);
    });

    testWidgets('are searched and sorted, and stay sorted', (tester) async {
      await pump(tester);
      await open(tester, 'Albums');

      await tap(tester, 'Title A–Z');
      await tap(tester, 'Title Z–A');
      // Side by side, so the first is further left.
      expect(
        tester.getTopLeft(find.text('Skyline')).dx,
        lessThan(tester.getTopLeft(find.text('Horizon')).dx),
      );
      expect((await view())['albums'], 'titleDown');

      await tip(tester, 'Search');
      await tester.enterText(find.byType(TextField), 'nova');
      await settle(tester);
      expect(find.text('Horizon'), findsOneWidget);
      expect(find.text('Skyline'), findsNothing);
    });

    testWidgets('are played from their menu', (tester) async {
      await pump(tester);
      await open(tester, 'Albums');

      await tester.longPress(find.text('Skyline'));
      await settle(tester);
      await tap(tester, 'Play');
      expect(handler.calls, ['play One of 2', 'shuffle none']);
      handler.calls.clear();

      await tester.longPress(find.text('Skyline'));
      await settle(tester);
      await tap(tester, 'Play next');
      expect(handler.calls, ['next [One, Two]']);
    });
  });

  testWidgets('an artist shows albums or songs, whichever was left', (
    tester,
  ) async {
    await pump(tester);
    await open(tester, 'Artists');
    await tap(tester, 'Aurora');

    expect(find.text('Skyline'), findsOneWidget);
    expect(find.text('Horizon'), findsNothing);
    expect(find.text('One'), findsNothing);

    await tap(tester, 'Songs');
    expect(find.text('One'), findsOneWidget);
    expect((await view())['artistSongs'], isTrue);
  });

  testWidgets('explains sections that have nothing in them', (tester) async {
    await pump(tester);

    await open(tester, 'Favourites');
    expect(find.text('No favourites yet'), findsOneWidget);
    expect(find.text('0 songs'), findsOneWidget);
    await tip(tester, 'Back');

    await open(tester, 'Genres');
    expect(find.text('None of your songs has a genre tag.'), findsOneWidget);
    await tip(tester, 'Back');

    await open(tester, 'Downloads');
    expect(find.text('No downloads in queue'), findsOneWidget);
  });

  group('Playlists', () {
    Future<int> make(WidgetTester tester, String name, List<int> tracks) async {
      final id = await tester.runAsync(() async {
        final id = await repository.createPlaylist(name);
        await repository.addTracksToPlaylist(id, tracks);
        return id;
      });
      await settle(tester);
      return id!;
    }

    testWidgets('are made from a song and hold it', (tester) async {
      await pump(tester);
      await open(tester, 'Songs');

      await tester.longPress(find.text('Three'));
      await settle(tester);
      await tap(tester, 'Add to playlist…');
      await tap(tester, 'New playlist');
      await tester.enterText(find.byType(TextField), 'Night drive');
      await tap(tester, 'Create');
      await tip(tester, 'Back');

      await open(tester, 'Playlists');
      expect(find.text('1 song'), findsOneWidget);
      await tap(tester, 'Night drive');
      expect(find.text('Three'), findsOneWidget);
    });

    testWidgets('open straight away when made here', (tester) async {
      await pump(tester);
      await open(tester, 'Playlists');
      expect(find.text('No playlists yet'), findsOneWidget);

      await tap(tester, 'New playlist');
      await tap(tester, 'Empty playlist');
      await tester.enterText(find.byType(TextField), 'Road trip');
      await tap(tester, 'Create');

      // Its own page, empty, with the way to fill it.
      expect(find.text('Road trip'), findsWidgets);
      expect(find.text('This playlist is empty'), findsOneWidget);
      expect(find.text('Add songs'), findsOneWidget);
    });

    testWidgets('can follow rules, which can be changed', (tester) async {
      await pump(tester);
      await tester.runAsync(() async {
        final tracks = await repository.tracks();
        await repository.setFavorite(
          tracks.firstWhere((track) => track.title == 'Two').id,
          favorite: true,
        );
      });
      await open(tester, 'Playlists');
      await tap(tester, 'New playlist');
      await tap(tester, 'Smart playlist');
      expect(find.text('Add a rule to choose songs'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Loved');

      await tap(tester, 'Add rule');
      await tap(tester, 'Favourite');
      await tap(tester, 'Done');
      expect(find.text('Favourite: yes'), findsOneWidget);
      expect(find.text('1 song matches now'), findsOneWidget);
      await tap(tester, 'Create');

      // Its own page, with the songs that fit.
      expect(find.text('Loved'), findsWidgets);
      expect(find.text('Two'), findsOneWidget);
      expect(find.text('Three'), findsNothing);

      await tip(tester, 'Playlist options');
      await tap(tester, 'Edit rules');
      await tap(tester, 'Favourite: yes');
      await tap(tester, 'no');
      await tap(tester, 'Done');
      await tap(tester, 'Save');
      expect(find.text('Two'), findsNothing);
      expect(find.text('Three'), findsOneWidget);

      await tip(tester, 'Back');
      expect(find.text('Smart playlists'), findsOneWidget);
      expect(find.text('2 songs'), findsOneWidget);
      await tester.longPress(find.text('Loved'));
      await settle(tester);
      await tap(tester, 'Delete playlist');
      await tap(tester, 'Delete');
      expect(find.text('No playlists yet'), findsOneWidget);
    });

    testWidgets('rules are not lost without asking', (tester) async {
      await pump(tester);
      await open(tester, 'Playlists');
      await tap(tester, 'New playlist');
      await tap(tester, 'Smart playlist');
      await tester.enterText(find.byType(TextField), 'Half done');
      await tester.pump();
      await tip(tester, 'Back');
      await tap(tester, 'Keep editing');
      expect(find.text('Half done'), findsOneWidget);
      await tip(tester, 'Back');
      await tap(tester, 'Discard');
      expect(find.text('No playlists yet'), findsOneWidget);
    });

    testWidgets('start with the songs of a folder', (tester) async {
      await pump(tester);
      await open(tester, 'Playlists');

      await tap(tester, 'New playlist');
      await tap(tester, 'From a folder');
      await tap(tester, 'music');
      // Named after the folder until told otherwise.
      await tap(tester, 'Create');

      expect(find.text('3 songs · 9 min'), findsOneWidget);
      final made = (await tester.runAsync(repository.playlists))!.single;
      expect(made.name, 'music');
    });

    testWidgets('are put in an order of their own, and keep it', (
      tester,
    ) async {
      await pump(tester);
      final all = (await tester.runAsync(repository.tracks))!;
      final id = await make(tester, 'Mix', [
        for (final title in ['One', 'Two', 'Three'])
          all.firstWhere((track) => track.title == title).id,
      ]);
      await open(tester, 'Playlists');
      await tap(tester, 'Mix');

      // Listed by title without losing the order it was put in.
      await tip(tester, 'Playlist options');
      await tap(tester, 'Sort by');
      await tap(tester, 'Title A–Z');
      expect(top(tester, 'Three'), lessThan(top(tester, 'Two')));

      await tip(tester, 'Playlist options');
      await tap(tester, 'Edit order');
      final from = tester.getCenter(
        find.byIcon(CupertinoIcons.line_horizontal_3).at(1),
      );
      final drag = await tester.startGesture(from);
      await tester.pump(const Duration(milliseconds: 50));
      await drag.moveBy(const Offset(0, -40));
      await tester.pump();
      await drag.moveBy(const Offset(0, -200));
      await tester.pump(const Duration(milliseconds: 300));
      await drag.up();
      await settle(tester);
      await tip(tester, 'Save order');

      final songs = await tester.runAsync(() => repository.playlistTracks(id));
      expect(songs!.map((track) => track.title), ['Two', 'One', 'Three']);
      expect(top(tester, 'Two'), lessThan(top(tester, 'One')));
    });

    testWidgets('lose songs picked in them', (tester) async {
      await pump(tester);
      final all = (await tester.runAsync(repository.tracks))!;
      final id = await make(tester, 'Mix', [for (final t in all) t.id]);
      await open(tester, 'Playlists');
      await tap(tester, 'Mix');

      await tip(tester, 'More for One');
      await tap(tester, 'Remove from this playlist');
      expect(find.text('One'), findsNothing);

      await tester.longPress(find.text('Two'));
      await settle(tester);
      await tap(tester, 'Select');
      await tap(tester, 'Remove');

      final songs = await tester.runAsync(() => repository.playlistTracks(id));
      expect(songs!.map((track) => track.title), ['Three']);
      // They stay in the library.
      expect(await tester.runAsync(repository.tracks), hasLength(3));
    });

    testWidgets('are renamed, sorted and deleted', (tester) async {
      await pump(tester);
      for (final name in ['A', 'B', 'C']) {
        await make(tester, name, const []);
      }
      await open(tester, 'Playlists');

      await tester.longPress(find.text('A'));
      await settle(tester);
      await tap(tester, 'Rename');
      await tester.enterText(find.byType(TextField), 'Z');
      await tap(tester, 'Rename');
      expect(top(tester, 'Z'), greaterThan(top(tester, 'C')));

      await tip(tester, 'Playlists options');
      await tap(tester, 'Sort by');
      await tap(tester, 'Title Z–A');
      expect(top(tester, 'Z'), lessThan(top(tester, 'B')));
      expect((await view())['playlists'], 'titleDown');

      await tip(tester, 'Playlists options');
      await tap(tester, 'Select');
      await tap(tester, 'B');
      await tap(tester, 'C');
      await tap(tester, 'Delete playlists');
      await tap(tester, 'Delete');

      final left = await tester.runAsync(repository.playlists);
      expect(left!.map((playlist) => playlist.name), ['Z']);
    });
  });

  group('the Material look', () {
    double left(WidgetTester tester, String text) =>
        tester.getTopLeft(find.text(text).last).dx;

    // The covers on their way take only so much of a long frame.
    Future<void> rest(WidgetTester tester) async {
      await settle(tester);
      for (var i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
    }

    Future<void> page(WidgetTester tester, String name) async {
      final pill = find.text(name).first;
      if (tester.getCenter(pill).dx > 380) {
        await tester.drag(
          find.byKey(const ValueKey('library-page-pills')),
          const Offset(-300, 0),
        );
        await tester.pump(const Duration(milliseconds: 400));
      }
      await tester.tap(find.text(name).first);
      await rest(tester);
    }

    testWidgets('opens on the songs as covers and plays one', (tester) async {
      await pump(tester, material: true);
      await rest(tester);

      expect(find.text('3 songs'), findsOneWidget);
      // Three side by side.
      expect(top(tester, 'One'), top(tester, 'Two'));
      await tester.tap(find.text('Two'));
      await settle(tester);
      expect(handler.calls, ['play Two of 3']);

      await tip(tester, 'Shuffle');
      expect(handler.calls.join(), contains('shuffle'));
      await tip(tester, 'Settings');
      expect(opened, greaterThan(0));
    });

    testWidgets('shows the songs as rows under pinned letters', (tester) async {
      await pump(tester, material: true);
      await tip(tester, 'Show as list');
      await rest(tester);

      expect(left(tester, 'One'), left(tester, 'Two'));
      expect(find.text('O'), findsOneWidget);
      expect(find.text('T'), findsOneWidget);
      expect(top(tester, 'O'), lessThan(top(tester, 'One')));
      // Under the page's own bar, also once it is scrolled there.
      tester.view.physicalSize = const Size(400, 420);
      await rest(tester);
      await tester.drag(find.text('One'), const Offset(0, -260));
      await rest(tester);
      expect(top(tester, 'T'), greaterThan(kToolbarHeight));
      expect(tester.takeException(), isNull);
    });

    testWidgets('has a page for every section', (tester) async {
      await pump(tester, material: true);
      await rest(tester);

      await page(tester, 'Albums');
      expect(find.text('2 albums'), findsOneWidget);
      expect(find.text('Skyline'), findsOneWidget);
      await page(tester, 'Artists');
      expect(find.text('2 artists'), findsOneWidget);
      expect(find.text('Nova'), findsOneWidget);
      await page(tester, 'Genres');
      expect(find.text('No genres yet'), findsOneWidget);
      await page(tester, 'Playlists');
      expect(find.text('No playlists yet'), findsOneWidget);
      await page(tester, 'Folders');
      expect(find.text('music'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a pinch makes the covers larger, and keeps them so', (
      tester,
    ) async {
      await pump(tester, material: true);
      await rest(tester);
      double cell() => left(tester, 'Three') - left(tester, 'One');
      final before = cell();

      final at = tester.getCenter(find.text('One')) - const Offset(0, 60);
      final one = await tester.startGesture(at, pointer: 7);
      final two = await tester.startGesture(
        at + const Offset(40, 0),
        pointer: 8,
      );
      await tester.pump();
      await two.moveBy(const Offset(30, 0));
      await tester.pump();
      await one.up();
      await two.up();
      await rest(tester);

      expect(cell(), greaterThan(before));
      final kept = await SharedPreferences.getInstance();
      expect(kept.getInt('library_covers_songs'), 2);
    });

    testWidgets('finds songs and albums', (tester) async {
      await pump(tester, material: true);
      await rest(tester);
      await tip(tester, 'Search');
      await tester.enterText(find.byType(TextField), 'sky');
      await tester.pump(const Duration(milliseconds: 400));
      await rest(tester);
      expect(find.text('Skyline'), findsOneWidget);
      expect(find.text('Two'), findsOneWidget);
      expect(find.text('Three'), findsNothing);

      // Back closes the search first.
      await tester.binding.handlePopRoute();
      await rest(tester);
      expect(find.byType(TextField), findsNothing);
      expect(find.text('Three'), findsOneWidget);
    });

    testWidgets('picks songs from the menu of one', (tester) async {
      await pump(tester, material: true);
      await rest(tester);
      await tester.longPress(find.text('One'));
      await settle(tester);
      await tap(tester, 'Select');
      await tap(tester, 'Two');
      expect(find.text('2 selected'), findsOneWidget);
      await tap(tester, 'Play');
      expect(handler.calls.first, 'play One of 2');
    });

    testWidgets('follows the order and the pages picked', (tester) async {
      await pump(tester, material: true);
      await rest(tester);
      await tip(tester, 'Add music');
      await tap(tester, 'Edit sections');
      await tester.tap(find.text('Genres').last);
      await settle(tester);
      await tester.binding.handlePopRoute();
      await rest(tester);
      expect(find.text('Genres'), findsNothing);
      expect((await view())['hidden'], ['genres']);
      expect(tester.takeException(), isNull);
    });

    testWidgets('starts where the listener asked it to', (tester) async {
      await pump(
        tester,
        material: true,
        saved: {'library_start_section': 'albums'},
      );
      await rest(tester);
      expect(find.text('2 albums'), findsOneWidget);
    });

    testWidgets('fits a small phone with large text', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pump(tester, material: true);
      tester.view.physicalSize = const Size(320, 568);
      await rest(tester);
      expect(tester.takeException(), isNull);
      await tip(tester, 'Show as list');
      await rest(tester);
      expect(tester.takeException(), isNull);
      for (final name in ['Albums', 'Artists']) {
        await tester.tap(
          find.byKey(ValueKey('library-page-pill-${name == 'Albums' ? 1 : 2}')),
          warnIfMissed: false,
        );
        await rest(tester);
        expect(tester.takeException(), isNull, reason: name);
      }
    });
  });

  testWidgets('no page overflows with large text on a small phone', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pump(tester);
    tester.view.physicalSize = const Size(320, 568);
    await settle(tester);
    expect(tester.takeException(), isNull, reason: 'Library');

    for (final section in LibrarySection.values) {
      await tester.scrollUntilVisible(
        find.text(section.label),
        80,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text(section.label));
      await settle(tester);
      await tester.tap(find.text(section.label));
      await settle(tester);
      expect(tester.takeException(), isNull, reason: section.label);
      await tester.binding.handlePopRoute();
      await settle(tester);
    }
  });
}

/// The round button's morphing play/pause drawing, showing pause when
/// [playing].
Finder _playPause({required bool playing}) => find.byWidgetPredicate(
  (widget) => widget is PlayPauseIcon && widget.playing == playing,
);
