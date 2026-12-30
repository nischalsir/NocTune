import 'dart:async';

import 'dart:convert';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/app/providers.dart';
import 'package:noctune/core/theme/noc_palette.dart';
import 'package:noctune/core/theme/noc_theme.dart';
import 'package:noctune/core/widgets/light_effects.dart';
import 'package:noctune/data/models/playlist.dart';
import 'package:noctune/data/models/track.dart';
import 'package:noctune/features/extensions/extension_channel.dart';
import 'package:noctune/features/extensions/extension_controller.dart';
import 'package:noctune/features/extensions/extension_models.dart';
import 'package:noctune/features/home/home_layout_page.dart';
import 'package:noctune/features/home/home_mixes.dart';
import 'package:noctune/features/home/home_picks.dart';
import 'package:noctune/features/home/home_pins.dart';
import 'package:noctune/features/home/home_screen.dart';
import 'package:noctune/features/home/home_shortcuts.dart';
import 'package:noctune/features/home/home_stage_section.dart';
import 'package:noctune/features/home/material_home_sections.dart';
import 'package:noctune/features/home/playing_pick.dart';
import 'package:noctune/features/home/recommended_page.dart';
import 'package:noctune/features/home/top_picks_shelf.dart';
import 'package:noctune/features/library/scan/scan_controller.dart';
import 'package:noctune/features/playback/noc_audio_handler.dart';
import 'package:noctune/features/playback/playback_mapping.dart';
import 'package:noctune/third_party/mornye/library_mixes.dart';
import 'package:noctune/third_party/mornye/home_layout.dart';
import 'package:noctune/third_party/mornye/material/home_stage.dart';
import 'package:noctune/third_party/mornye/material/material_look_theme.dart';
import 'package:noctune/third_party/mornye/switch.dart';
import 'package:shared_preferences/shared_preferences.dart';

Track _track(int id) => Track(
  id: id,
  uri: 'content://audio/$id',
  fileName: '$id.flac',
  folder: 'Music',
  title: 'Song $id',
  artist: 'Artist $id',
  album: 'Album $id',
  duration: const Duration(minutes: 3),
  dateAdded: DateTime(2026),
  dateModified: DateTime(2026),
);

class _Handler extends Fake implements NocAudioHandler {
  @override
  int queueGeneration = 0;

  @override
  bool resumesSession = true;

  @override
  Duration get position => const Duration(seconds: 63);

  int _asked = 0;

  @override
  int ask() => ++_asked;

  @override
  bool isLatest(int ask) => ask == _asked;

  List<int>? played;
  List<String>? titles;
  int? from;

  @override
  Future<void> playTracks(List<Track> tracks, {int initialIndex = 0}) async {
    queueGeneration++;
    played = [for (final track in tracks) track.id];
    titles = [for (final track in tracks) track.title];
    from = initialIndex;
  }
}

class _Idle extends ScanController {
  @override
  ScanState build() => const ScanIdle();
}

/// A device with an online source that has nothing to say.
class _Online extends ExtensionChannel {
  const _Online({this.isSupported = true});

  @override
  final bool isSupported;

  @override
  Future<List<InstalledExtension>> init({required String musicDir}) async =>
      const [];

  @override
  Future<List<InstalledExtension>> list() async => const [];
}

class _Streams extends _Online {
  ExtensionTrackResult? asked;

  @override
  Future<String?> resolveStream(
    ExtensionTrackResult track, {
    required String musicDir,
  }) async {
    asked = track;
    return 'https://example.com/${track.id}';
  }
}

/// Recommends two songs, once it is told to.
class _Recommends extends _Streams {
  final ready = Completer<void>();

  @override
  Future<ExtensionHomeFeed> getHomeFeed({
    List<String> seedArtists = const [],
    List<String> seedTracks = const [],
    String? providerId,
    String? chipParams,
  }) async {
    await ready.future;
    return const ExtensionHomeFeed(
      forYou: [
        ExtensionTrackResult(
          id: 'x',
          title: 'Fresh one',
          artist: 'Someone',
          providerId: 'source',
          providerName: 'Source',
          itemType: 'track',
        ),
        ExtensionTrackResult(
          id: 'y',
          title: 'Fresh two',
          artist: 'Someone else',
          providerId: 'source',
          providerName: 'Source',
          itemType: 'track',
        ),
      ],
    );
  }
}

LibraryMixView _mix(
  LibraryMixKind kind,
  List<Track> tracks, {
  String label = '',
}) => (
  mix: LibraryMix(
    kind: kind,
    key: label,
    label: label,
    artists: const ['Nina', 'Etta', 'Otis'],
    songIds: [for (final track in tracks) '${track.id}'],
  ),
  tracks: tracks,
);

void main() {
  final songs = [for (var i = 1; i <= 20; i++) _track(i)];
  late _Handler handler;
  var libraryOpened = 0;
  var settingsOpened = 0;
  List<Track>? arrived;
  late SharedPreferences saved;
  // How often the mixes were looked up.
  var looked = 0;

  Future<void> pump(
    WidgetTester tester, {
    List<LibraryMixView> mixes = const [],
    List<TrackGroupSummary> albums = const [],
    List<Track> played = const [],
    Track? current,
    Brightness brightness = Brightness.dark,
    bool light = false,
    Size size = const Size(390, 844),
    int trackCount = 20,
    ExtensionChannel channel = const _Online(),
    Map<String, Object> preferences = const {},
    bool material = false,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues(preferences);
    saved = await SharedPreferences.getInstance();
    looked = 0;
    handler = _Handler();
    libraryOpened = 0;
    arrived = null;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(saved),
          extensionChannelProvider.overrideWithValue(channel),
          audioHandlerProvider.overrideWithValue(handler),
          libraryStatsProvider.overrideWith(
            (ref) => LibraryStats(
              trackCount: trackCount,
              albumCount: 20,
              artistCount: 20,
              totalDuration: const Duration(hours: 1),
            ),
          ),
          allTracksProvider.overrideWith((ref) => songs),
          recentlyAddedProvider.overrideWith((ref) => songs),
          recentlyPlayedProvider.overrideWith((ref) => played),
          playedLatelyProvider.overrideWith((ref) => arrived ?? played),
          mostPlayedProvider.overrideWith((ref) => const []),
          favoritesProvider.overrideWith((ref) => const []),
          topGroupsProvider.overrideWith((ref, group) => const []),
          libraryMixesProvider.overrideWith((ref) {
            looked++;
            return mixes;
          }),
          homeDayAlbumsProvider.overrideWith((ref) => albums),
          homeQuickPicksProvider.overrideWith((ref) => songs.take(9).toList()),
          tracksByIdsProvider.overrideWith(
            (ref, ids) => [
              for (final id in ids.split(',')) songs[int.parse(id) - 1],
            ],
          ),
          currentMediaItemProvider.overrideWith(
            (ref) => Stream.value(
              current == null ? null : mediaItemFromTrack(current),
            ),
          ),
          currentTrackProvider.overrideWith((ref) => current),
          playbackStateProvider.overrideWith(
            (ref) => Stream.value(PlaybackState()),
          ),
          playbackPositionProvider.overrideWith(
            (ref) => Stream.value(const Duration(minutes: 1)),
          ),
          scanControllerProvider.overrideWith(_Idle.new),
        ],
        child: MaterialApp(
          theme: material
              ? MaterialLookTheme.build(
                  brightness,
                  wallpaper: null,
                  seed: const Color(0xFFBA1A1A),
                  pureBlack: false,
                  softLight: false,
                  fontFamily: null,
                )
              : buildNocTheme(brightness, NocAccent.values.first),
          home: LightEffects(
            on: light,
            child: Scaffold(
              body: HomeScreen(
                onOpenSettings: () => settingsOpened++,
                onOpenLibrary: () => libraryOpened++,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
  }

  final mixes = [
    _mix(LibraryMixKind.favorites, songs.take(12).toList()),
    _mix(LibraryMixKind.artistRadio, songs.skip(5).toList(), label: 'Nina'),
  ];

  testWidgets('the profile picture opens Settings, with no buttons beside it', (
    tester,
  ) async {
    settingsOpened = 0;
    await pump(tester);
    expect(find.byTooltip('Search'), findsNothing);
    expect(find.byTooltip('Shuffle all'), findsNothing);
    await tester.tap(find.byTooltip('Settings'));
    expect(settingsOpened, 1);
  });

  testWidgets('its sections come in Mornye\'s order', (tester) async {
    await pump(
      tester,
      mixes: mixes,
      played: songs.take(4).toList(),
      current: songs.first,
      size: const Size(390, 2400),
    );

    final tops = [
      for (final title in [
        'Home',
        'Top Picks for You',
        'Recently Played',
        'Quick play',
        'Recently added',
      ])
        tester.getTopLeft(find.text(title)).dy,
    ];
    expect(tops, orderedEquals([...tops]..sort()));
    // The mini-player and Recently Played already have the song.
    expect(find.text('Continue listening'), findsNothing);
    // One left edge for the title, the headings and what is under them.
    for (final finder in [
      find.text('Home'),
      find.text('Top Picks for You'),
      find.byType(TopPickCard).first,
      find.byKey(const ValueKey('home-quick-play-1')),
    ]) {
      expect(tester.getTopLeft(finder).dx, 20);
    }
  });

  testWidgets('sections with nothing to show are left out', (tester) async {
    await pump(tester, current: songs[2]);

    expect(find.text('Top Picks for You'), findsNothing);
    expect(find.text('Recently Played'), findsNothing);
    expect(find.text('Continue listening'), findsOneWidget);
  });

  testWidgets('quick play plays the song tapped and those after it', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.byKey(const ValueKey('home-quick-play-3')));

    expect(handler.played, [for (var i = 1; i <= 9; i++) i]);
    expect(handler.from, 2);
  });

  testWidgets('a mix opens as a page of its songs', (tester) async {
    await pump(tester, mixes: mixes, light: true);
    await tester.tap(
      find.bySemanticsLabel('Favorites Mix, Nina, Etta and more'),
    );
    await tester.pumpAndSettle();

    expect(find.text('Favorites Mix'), findsWidgets);
    expect(find.text('12 songs · 36 min'), findsOneWidget);
  });

  testWidgets('a heading opens the full list', (tester) async {
    await pump(tester, mixes: mixes, played: songs, light: true);
    await tester.tap(find.text('Top Picks for You'));
    await tester.pumpAndSettle();
    expect(find.text('Made for You').hitTestable(), findsOneWidget);
    expect(find.byType(TopPickCard), findsNWidgets(2));

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Recently Played'));
    await tester.tap(find.text('Recently Played'));
    await tester.pumpAndSettle();
    // All of them, not only the shelf's ten.
    await tester.scrollUntilVisible(
      find.text('Song 20'),
      300,
      scrollable: find.byType(Scrollable).last,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('songs played online stand with those of the library', (
    tester,
  ) async {
    final online = [
      for (final id in ['a', 'b'])
        Track(
          uri: 'source|$id',
          fileName: id,
          folder: 'source|$id',
          title: 'Online $id',
          artist: 'Someone',
          // What an online song without an album has for one.
          album: 'Source',
          dateAdded: DateTime(2026),
          dateModified: DateTime(2026),
        ),
    ];
    final channel = _Streams();
    await pump(
      tester,
      played: [online[0], songs[4], online[1], songs[5]],
      channel: channel,
      size: const Size(900, 1200),
      light: true,
    );
    expect(find.text('Online a'), findsOneWidget);
    expect(find.text('Online b'), findsOneWidget);

    // A song of the library plays on with the library's.
    await tester.tap(find.text('Song 5').first);
    expect(handler.played, [5, 6]);
    expect(handler.from, 0);

    // One from the internet is looked up again.
    await tester.tap(find.text('Online b'));
    await tester.pumpAndSettle();
    expect(channel.asked?.uniqueKey, 'source:track:b');
    expect(handler.titles, ['Online a', 'Online b']);
    expect(handler.from, 1);

    await tester.longPress(find.text('Online a'));
    await tester.pumpAndSettle();
    expect(find.text('Add to wishlist'), findsOneWidget);
    expect(find.text('Add to favourites'), findsNothing);
  });

  testWidgets('the newest songs end with a way into the library', (
    tester,
  ) async {
    await pump(tester, size: const Size(390, 1600));
    await tester.scrollUntilVisible(
      find.text('20 tracks'),
      300,
      scrollable: find.descendant(
        of: find.byKey(const ValueKey('home-recently-added')).last,
        matching: find.byType(Scrollable),
      ),
    );
    await tester.ensureVisible(find.text('20 tracks'));
    await tester.pump();
    await tester.tap(find.text('20 tracks'));

    expect(libraryOpened, 1);
  });

  testWidgets('a section that arrives later opens its space', (tester) async {
    await pump(tester, size: const Size(390, 1600));
    double top() => tester.getTopLeft(find.text('Quick play')).dy;
    final before = top();

    final container = ProviderScope.containerOf(
      tester.element(find.byType(HomeScreen)),
    );
    arrived = songs.take(4).toList();
    container.invalidate(playedLatelyProvider);
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final midway = top();
    await tester.pumpAndSettle();

    expect(midway, greaterThan(before));
    expect(midway, lessThan(top()));
    expect(find.text('Recently Played'), findsOneWidget);
  });

  group('what is recommended', () {
    testWidgets('has a page of its own, and no controls on Home', (
      tester,
    ) async {
      await pump(tester, size: const Size(390, 1800));

      expect(find.textContaining('Online'), findsNothing);
      expect(find.byType(ChoiceChip), findsNothing);
      await tester.tap(find.text('Recommended for You'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(RecommendedPage), findsOneWidget);
    });

    testWidgets('is a row of songs to slide through', (tester) async {
      final channel = _Recommends();
      await pump(tester, size: const Size(390, 1800), channel: channel);
      expect(find.bySemanticsLabel('Finding songs for you'), findsOneWidget);
      expect(find.byType(RecommendedEntry), findsNothing);

      channel.ready.complete();
      await tester.pumpAndSettle();
      expect(find.text('Fresh one'), findsOneWidget);
      await tester.tap(find.text('Fresh two'));
      await tester.pumpAndSettle();
      expect(handler.titles, ['Fresh one', 'Fresh two']);
      expect(handler.from, 1);

      await tester.longPress(find.text('Fresh one'));
      await tester.pumpAndSettle();
      expect(find.text('Add to wishlist'), findsOneWidget);
    });

    testWidgets('is there before there is a library', (tester) async {
      await pump(tester, trackCount: 0);
      expect(find.byType(RecommendedShelf), findsOneWidget);
    });

    testWidgets('is left out where nothing online can be reached', (
      tester,
    ) async {
      await pump(
        tester,
        size: const Size(390, 1800),
        channel: const _Online(isSupported: false),
      );
      expect(find.byType(RecommendedShelf), findsNothing);
    });
  });

  group('Edit Home', () {
    const tall = Size(390, 2400);

    Future<void> edit(WidgetTester tester) async {
      await tester.tap(find.text('Edit Home'));
      await tester.pumpAndSettle();
      expect(find.byType(HomeLayoutPage), findsOneWidget);
    }

    Finder row(String title) => find.descendant(
      of: find.byType(HomeLayoutPage),
      matching: find.text(title),
    );

    Finder switchOf(String title) => find.descendant(
      of: find.ancestor(of: row(title), matching: find.byType(Row)).first,
      matching: find.byType(MornyeSwitch),
    );

    Future<void> back(WidgetTester tester) async {
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
    }

    testWidgets('reads each section as one switch', (tester) async {
      final semantics = tester.ensureSemantics();
      await pump(tester, size: tall, light: true);
      await edit(tester);
      expect(
        tester.getSemantics(row('Quick play')),
        isSemantics(hasToggledState: true, isToggled: true),
      );
      semantics.dispose();
    });

    testWidgets('takes a section off Home, and keeps it off', (tester) async {
      await pump(tester, size: tall, light: true);
      await edit(tester);
      await tester.tap(switchOf('Quick play'));
      await tester.pumpAndSettle();
      await back(tester);

      expect(find.text('Quick play'), findsNothing);
      expect(find.text('Recently added'), findsOneWidget);

      // The app is opened again with what was saved.
      final kept = saved.getString('home_layout')!;
      await tester.pumpWidget(const SizedBox());
      await pump(tester, size: tall, preferences: {'home_layout': kept});
      expect(find.text('Quick play'), findsNothing);
    });

    testWidgets('moves a section', (tester) async {
      await pump(tester, size: tall, light: true);
      await edit(tester);
      final handle = find.byIcon(CupertinoIcons.line_horizontal_3).at(4);
      final drag = await tester.startGesture(tester.getCenter(handle));
      await tester.pump(const Duration(milliseconds: 100));
      for (var i = 0; i < 13; i++) {
        await drag.moveBy(const Offset(0, -40));
        await tester.pump(const Duration(milliseconds: 50));
      }
      await drag.up();
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(row('Recently added')).dy,
        lessThan(tester.getTopLeft(row('Top Picks for You')).dy),
      );
      await back(tester);

      expect(
        tester.getTopLeft(find.text('Recently added')).dy,
        lessThan(tester.getTopLeft(find.text('Quick play')).dy),
      );
    });

    testWidgets('puts Home back as it was', (tester) async {
      await pump(
        tester,
        size: tall,
        light: true,
        preferences: {
          'home_layout': '{"order":["recentlyAdded"],"hidden":["quickPlay"]}',
        },
      );
      expect(find.text('Quick play'), findsNothing);
      await edit(tester);
      await tester.tap(find.text('Reset Home'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Reset'));
      await tester.pumpAndSettle();
      await back(tester);

      expect(find.text('Quick play'), findsOneWidget);
    });

    testWidgets('a hidden section looks nothing up', (tester) async {
      await pump(
        tester,
        preferences: {'home_layout': '{"hidden":["topPicks"]}'},
      );
      expect(looked, 0);
    });

    testWidgets('is still reached with every section off', (tester) async {
      await pump(
        tester,
        light: true,
        preferences: {
          'home_layout':
              '{"hidden":["topPicks","recentlyPlayed","quickPlay",'
              '"recentlyAdded","recommended"]}',
        },
      );
      expect(find.text('Nothing to show here'), findsOneWidget);
      await edit(tester);
    });

    testWidgets('an unreadable layout shows Home as it ships', (tester) async {
      await pump(tester, size: tall, preferences: {'home_layout': '{not json'});
      expect(find.text('Quick play'), findsOneWidget);
    });

    testWidgets('fits a small screen with large text', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pump(
        tester,
        light: true,
        size: const Size(320, 568),
        preferences: {
          'home_layout':
              '{"hidden":["topPicks","recentlyPlayed","quickPlay",'
              '"recentlyAdded","recommended"]}',
        },
      );
      await tester.ensureVisible(find.text('Edit Home'));
      await tester.pumpAndSettle();
      await edit(tester);
      expect(tester.takeException(), isNull);
    });
  });

  group('the colours of the mixes', () {
    bool drifting(WidgetTester tester) => tester
        .state<TopPicksShelfState>(
          find.byType(TopPicksShelf, skipOffstage: false),
        )
        .drifting;

    testWidgets('flow only while the shelf is on screen', (tester) async {
      await pump(tester, mixes: mixes, played: songs);
      expect(drifting(tester), isTrue);

      final page = tester.state<ScrollableState>(find.byType(Scrollable).first);
      page.position.jumpTo(500);
      await tester.pump();
      expect(drifting(tester), isFalse);

      page.position.jumpTo(0);
      await tester.pump();
      expect(drifting(tester), isTrue);
    });

    testWidgets('stand still with lighter effects', (tester) async {
      await pump(tester, mixes: mixes, light: true);
      expect(drifting(tester), isFalse);
    });

    testWidgets('stand still with only albums on the shelf', (tester) async {
      await pump(
        tester,
        albums: const [TrackGroupSummary(name: 'One', trackCount: 3)],
      );
      expect(drifting(tester), isFalse);
    });
  });

  for (final brightness in Brightness.values) {
    testWidgets('fits a small ${brightness.name} screen with large text', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pump(
        tester,
        mixes: mixes,
        albums: const [
          TrackGroupSummary(
            name: 'An album with a very long name that goes on',
            trackCount: 3,
            artist: 'An artist with a very long name as well',
          ),
        ],
        played: songs,
        brightness: brightness,
        light: true,
        size: const Size(320, 568),
      );
      expect(tester.takeException(), isNull);

      await tester.drag(find.byType(CustomScrollView), const Offset(0, -3000));
      await tester.pump(const Duration(seconds: 1));
      expect(tester.takeException(), isNull);
    });
  }

  group('what is pinned', () {
    final pins = jsonEncode(const [
      HomePin(kind: HomePinKind.artist, id: 'Nina', title: 'Nina'),
      HomePin.favourites,
    ]);

    testWidgets('has a shelf, and can be moved and unpinned', (tester) async {
      await pump(
        tester,
        size: const Size(390, 2400),
        preferences: {'home_pins': pins},
      );
      final shelf = find.byKey(const ValueKey('home-pins'));
      expect(shelf, findsOneWidget);
      double x(String title) => tester
          .getTopLeft(find.descendant(of: shelf, matching: find.text(title)))
          .dx;
      expect(x('Nina'), lessThan(x('Favourites')));

      Future<void> choose(String title, String action) async {
        await tester.longPress(
          find.descendant(of: shelf, matching: find.text(title)),
        );
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        await tester.tap(find.text(action));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
      }

      await choose('Favourites', 'Move to front');
      expect(x('Favourites'), lessThan(x('Nina')));
      await choose('Favourites', 'Unpin');
      await choose('Nina', 'Unpin');
      expect(shelf, findsNothing);
      expect(saved.getString('home_pins'), '[]');
    });

    testWidgets('is left out while nothing is pinned', (tester) async {
      await pump(tester, size: const Size(390, 2400));
      expect(find.byKey(const ValueKey('home-pins')), findsNothing);
    });

    test('is limited, and leaves out what it cannot open', () {
      expect(HomePins.decode('x'), isEmpty);
      expect(
        HomePins.decode([
          {'kind': 'radio', 'id': '1', 'title': 'x'},
          {'kind': 'genre', 'id': 'Folk', 'title': 'Folk'},
          {'kind': 'genre', 'id': 'Folk', 'title': 'Again'},
          for (var i = 0; i < 20; i++)
            {'kind': 'playlist', 'id': '$i', 'title': 'List $i'},
        ]),
        hasLength(HomePins.limit),
      );
    });
  });

  group('In the Material look', () {
    group('Home folds into its list', () {
      const tall = Size(390, 2400);
      Finder row(HomePart part) =>
          find.byKey(ValueKey('home-edit-grip-${part.name}'));
      List<Object?> order() =>
          (jsonDecode(saved.getString('home_layout')!) as Map)['order'] as List;

      Future<void> fold(WidgetTester tester) async {
        await pump(tester, material: true, mixes: mixes, size: tall);
        await tester.tap(find.text('Edit Home'));
        await tester.pump();
        await tester.pumpAndSettle();
      }

      testWidgets('from its button, and back with Done or Back', (
        tester,
      ) async {
        await fold(tester);
        expect(find.byKey(const ValueKey('home-edit-list')), findsOneWidget);
        // The pins stand among the shortcuts, and the last song on the stage.
        expect(row(HomePart.pins), findsNothing);
        expect(row(HomePart.recentlyPlayed), findsNothing);
        expect(row(HomePart.quickPlay), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('home-edit-done')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('home-edit-list')), findsNothing);
        expect(find.byType(MaterialQuickPlay), findsOneWidget);

        await tester.tap(find.text('Edit Home'));
        await tester.pump();
        await tester.pumpAndSettle();
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('home-edit-list')), findsNothing);
        expect(tester.takeException(), isNull);
      });

      testWidgets('a row is dragged to another place', (tester) async {
        await fold(tester);
        final from = tester.getCenter(row(HomePart.recentlyAdded));
        final to = tester.getCenter(row(HomePart.topPicks));
        final finger = await tester.startGesture(from);
        for (var i = 1; i <= 10; i++) {
          await finger.moveTo(Offset.lerp(from, to, i / 10)!);
          await tester.pump(const Duration(milliseconds: 16));
        }
        await finger.up();
        await tester.pumpAndSettle();
        expect(order().first, 'recentlyAdded');
      });

      testWidgets('a heading that is held takes its section along', (
        tester,
      ) async {
        await pump(tester, material: true, mixes: mixes, size: tall);
        final heading = tester.getCenter(find.text('Recently added'));
        final finger = await tester.startGesture(heading);
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('home-edit-list')), findsOneWidget);
        for (var i = 1; i <= 10; i++) {
          await finger.moveTo(Offset(heading.dx, heading.dy * (1 - i / 10)));
          await tester.pump(const Duration(milliseconds: 16));
        }
        await finger.up();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pumpAndSettle();
        expect(order().first, 'recentlyAdded');
        // The page is back by itself.
        expect(find.byKey(const ValueKey('home-edit-list')), findsNothing);
        expect(tester.takeException(), isNull);
      });

      testWidgets('a switch hides its section', (tester) async {
        await fold(tester);
        await tester.tapAt(
          tester.getCenter(row(HomePart.quickPlay)) + const Offset(300, 0),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('home-edit-done')));
        await tester.pumpAndSettle();
        expect(find.byType(MaterialQuickPlay), findsNothing);
      });
    });

    testWidgets('has the stage, shortcuts, six songs and the newest', (
      tester,
    ) async {
      await pump(tester, material: true, mixes: mixes);
      expect(find.byType(HomeStage), findsOneWidget);
      expect(find.text('Shuffle library'), findsOneWidget);
      expect(find.byType(TopPicksShelf), findsNothing);
      await tester.tap(find.bySemanticsLabel('Song 2, Artist 2').first);
      expect(handler.from, 1);
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -500));
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(MaterialRecentlyAdded), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('plays a pick from its button', (tester) async {
      await pump(tester, material: true, mixes: mixes);
      final section = tester.element(find.byType(HomeStageSection));
      final stage = tester.widget<HomeStage>(find.byType(HomeStage));
      stage.picks.first.onPlay((
        source: GlobalKey(),
        radius: 0,
        cover: (_, _) => const SizedBox(),
      ));
      await tester.pump();
      expect(handler.played, [for (var i = 1; i <= 12; i++) i]);
      final container = ProviderScope.containerOf(section, listen: false);
      expect(container.read(playingPickProvider), isNotNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('keeps the shortcuts a person chose', (tester) async {
      await pump(tester, material: true);
      await tester.longPress(find.text('Equalizer'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove shortcut'));
      await tester.pumpAndSettle();
      expect(find.text('Equalizer'), findsNothing);
      await pump(
        tester,
        material: true,
        preferences: {for (final key in saved.getKeys()) key: saved.get(key)!},
      );
      expect(find.text('Equalizer'), findsNothing);
      expect(find.text('Shuffle library'), findsOneWidget);
    });

    testWidgets('fits a small screen with large text', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pump(
        tester,
        material: true,
        mixes: mixes,
        size: const Size(320, 560),
        brightness: Brightness.light,
      );
      for (var i = 0; i < 6; i++) {
        await tester.drag(find.byType(CustomScrollView), const Offset(0, -300));
        await tester.pump(const Duration(milliseconds: 400));
      }
      expect(tester.takeException(), isNull);
    });

    test('a shortcut already there trades places', () {
      final all = HomeShortcut.defaults;
      expect(HomeShortcut.place(all, 0, all[2]), [
        all[2],
        all[1],
        all[0],
        all[3],
      ]);
      expect(HomeShortcut.resolve(['none', 'loved', 'what']), hasLength(3));
    });
  });
}
