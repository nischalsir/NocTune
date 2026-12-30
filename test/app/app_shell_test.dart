import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_easy/liquid_glass_easy.dart';
import 'package:noctune/core/tr.dart';
import 'package:noctune/third_party/mornye/growing_player.dart';
import 'package:noctune/features/playback/player_cover.dart';
import 'package:noctune/app/app.dart';
import 'package:noctune/app/app_shell.dart';
import 'package:noctune/features/startup/first_run_page.dart';
import 'package:noctune/app/providers.dart';
import 'package:noctune/data/models/playlist.dart';
import 'package:noctune/data/models/track.dart';
import 'package:noctune/core/theme/noc_palette.dart';
import 'package:noctune/features/home/home_mixes.dart';
import 'package:noctune/features/home/home_picks.dart';
import 'package:noctune/features/home/top_picks_shelf.dart';
import 'package:noctune/features/library/collection_screen.dart';
import 'package:noctune/features/playback/playback_mapping.dart';
import 'package:noctune/features/library/duplicates_screen.dart';
import 'package:noctune/features/library/scan/scan_controller.dart';
import 'package:noctune/features/library/track_tile.dart';
import 'package:noctune/features/playback/audio_capabilities.dart';
import 'package:noctune/features/playback/mini_player.dart';
import 'package:noctune/features/playback/noc_audio_handler.dart';
import 'package:noctune/features/playback/now_playing_route.dart';
import 'package:noctune/features/playback/now_playing_screen.dart';
import 'package:noctune/features/library/library_screen.dart';
import 'package:noctune/features/settings/pages/local_library_page.dart';
import 'package:noctune/features/settings/settings_controller.dart';
import 'package:noctune/features/settings/settings_screen.dart';
import 'package:noctune/features/startup/startup_prompts.dart';
import 'package:noctune/features/startup/update_service.dart';
import 'package:noctune/third_party/mornye/library_mixes.dart';
import 'package:noctune/third_party/spotiflac/mornye_bottom_bar.dart';
import 'package:noctune/features/extensions/extension_repositories_page.dart';
import 'package:noctune/third_party/mornye/material/floating_navigation_bar.dart';
import 'package:noctune/third_party/spotiflac/mornye_chrome.dart';
import 'package:shared_preferences/shared_preferences.dart';

Track _track(String title) => Track(
  id: title.hashCode,
  uri: '/music/$title.flac',
  fileName: '$title.flac',
  folder: '/music',
  title: title,
  artist: 'Artist',
  duration: const Duration(minutes: 3),
  dateAdded: DateTime(2026),
  dateModified: DateTime(2026),
);

class _FakeHandler extends Fake implements NocAudioHandler {
  @override
  int queueGeneration = 0;

  @override
  bool resumesSession = false;

  @override
  Duration get position => Duration.zero;

  final calls = <String>[];

  @override
  Future<void> clearQueue() async => calls.add('clear');

  @override
  Future<void> skipToNext() async => calls.add('next');

  @override
  Future<void> skipToPrevious() async => calls.add('previous');
}

/// A scan controller that sits in a fixed state and records what was asked.
class _IdleScanController extends ScanController {
  _IdleScanController(this.initial);

  final ScanState initial;
  static int scans = 0;

  @override
  ScanState build() => initial;

  @override
  Future<void> scan({bool full = false, String? folder}) async => scans++;

  @override
  Future<void> refreshIfPermitted() async {}
}

Future<void> _pumpApp(
  WidgetTester tester, {
  required Size size,
  List<Track> tracks = const [],
  List<Track> played = const [],
  List<LibraryMixView> mixes = const [],
  List<TrackGroupSummary> albums = const [],
  MediaItem? nowPlaying,
  ScanState scan = const ScanIdle(),
  bool firstLaunch = false,
  NocAudioHandler? handler,
  Track? currentTrack,
  bool playing = false,
  bool settle = true,
  String? updateManifest,
  Map<String, Object> preferences = const {},
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  SharedPreferences.setMockInitialValues({
    if (!firstLaunch) 'welcome_seen': true,
    // This version has run before, so there is no "what's new".
    if (!firstLaunch) 'last_version_run': '1.0.0+1',
    ...preferences,
  });
  final prefs = await SharedPreferences.getInstance();
  const installed = AppVersion(1, 0, 0, 1);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        audioHandlerProvider.overrideWithValue(handler ?? _FakeHandler()),
        deviceDecodesAtmosProvider.overrideWith((ref) => false),
        allTracksProvider.overrideWith((ref) => tracks),
        recentlyAddedProvider.overrideWith((ref) => tracks),
        recentlyPlayedProvider.overrideWith((ref) => const []),
        favoritesProvider.overrideWith((ref) => const []),
        libraryStatsProvider.overrideWith(
          (ref) => LibraryStats(
            trackCount: tracks.length,
            albumCount: 0,
            artistCount: 1,
            totalDuration: const Duration(minutes: 3) * tracks.length,
          ),
        ),
        playbackStateProvider.overrideWith(
          (ref) => Stream.value(PlaybackState(playing: playing)),
        ),
        currentMediaItemProvider.overrideWith(
          (ref) => Stream.value(
            currentTrack == null
                ? nowPlaying
                : mediaItemFromTrack(currentTrack),
          ),
        ),
        currentTrackProvider.overrideWith((ref) => currentTrack),
        playbackPositionProvider.overrideWith(
          (ref) => Stream.value(Duration.zero),
        ),
        playbackErrorProvider.overrideWith((ref) => const Stream.empty()),
        scanControllerProvider.overrideWith(() => _IdleScanController(scan)),
        mostPlayedProvider.overrideWith((ref) => const []),
        playedLatelyProvider.overrideWith((ref) => played),
        libraryMixesProvider.overrideWith((ref) => mixes),
        homeQuickPicksProvider.overrideWith((ref) => tracks.take(9).toList()),
        homeDayAlbumsProvider.overrideWith((ref) => albums),
        topGroupsProvider.overrideWith((ref, group) => const []),
        groupTracksProvider.overrideWith((ref, key) => tracks),
        searchResultsProvider.overrideWith(
          (ref, query) => [
            for (final track in tracks)
              if (track.title.toLowerCase().contains(query.toLowerCase()))
                track,
          ],
        ),
        installedVersionProvider.overrideWith((ref) => installed),
        updateServiceProvider.overrideWith(
          (ref) => UpdateService(
            manifestUrl: updateManifest == null
                ? ''
                : 'https://example.com/update.json',
            installed: installed,
            preferences: prefs,
            isIos: false,
            fetch: (_) async => updateManifest!,
          ),
        ),
      ],
      child: const NocTuneApp(),
    ),
  );
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    // For screens with a continuous animation, which never settle.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
  }
}

void main() {
  const phone = Size(390, 844);
  const tabletLandscape = Size(1280, 800);
  const desktop = Size(1600, 900);

  // The two round buttons the folded bar keeps: the current tab on the left
  // and Search on the right.
  // They are always in the tree; folding is what makes them take taps.
  final foldedSearch = find
      .byKey(const ValueKey('mornye-compact-search'))
      .hitTestable();
  final foldedLeading = find
      .byKey(const ValueKey('mornye-compact-leading'))
      .hitTestable();

  // Home shows songs by name too; these are the ones in the mini-player and
  // in the Library's list.
  final miniTitle = find.descendant(
    of: find.byType(MiniPlayer),
    matching: find.text('Now Song'),
  );
  Finder trackRow(String title) =>
      find.descendant(of: find.byType(TrackTile), matching: find.text(title));

  // The songs are a page of the Library's.
  Future<void> openSongs(WidgetTester tester) async {
    await tester.tap(find.text('Library').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Songs').last);
    await tester.pumpAndSettle();
  }

  testWidgets('phones get the floating glass bar with four tabs', (
    tester,
  ) async {
    await _pumpApp(tester, size: phone);

    expect(find.byType(MornyeBottomBar), findsOneWidget);
    expect(find.byType(NavigationRail), findsNothing);
    final positions = [
      for (final label in ['Home', 'Library', 'Repo', 'Search'])
        tester.getCenter(find.text(label).last).dx,
    ];
    expect(positions, orderedEquals([...positions]..sort()));
    expect(positions.toSet(), hasLength(4));
  });

  testWidgets('tablets keep the bottom bar in both orientations', (
    tester,
  ) async {
    await _pumpApp(tester, size: const Size(800, 1200));
    expect(find.byType(MornyeBottomBar), findsOneWidget);
    expect(find.byType(NavigationRail), findsNothing);

    await _pumpApp(tester, size: tabletLandscape);
    expect(find.byType(MornyeBottomBar), findsOneWidget);
    expect(find.byType(NavigationRail), findsNothing);
  });

  testWidgets('desktop-width windows get a navigation rail', (tester) async {
    await _pumpApp(tester, size: desktop);

    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(MornyeBottomBar), findsNothing);
  });

  group('bottom bar', () {
    final many = [for (var i = 0; i < 40; i++) _track('Track $i')];

    testWidgets('folds its tabs away while a list is scrolled', (tester) async {
      await _pumpApp(tester, size: phone, tracks: many);
      await openSongs(tester);
      expect(foldedSearch, findsNothing);

      await tester.drag(trackRow('Track 3'), const Offset(0, -300));
      await tester.pumpAndSettle();

      // Folded: the two round side buttons replace the tabs.
      expect(foldedSearch, findsOneWidget);
      expect(foldedLeading, findsOneWidget);

      await tester.tap(foldedLeading);
      await tester.pumpAndSettle();
      expect(foldedSearch, findsNothing);
    });

    testWidgets('parts and closes in step with the mini-player above it', (
      tester,
    ) async {
      await _pumpApp(tester, size: phone, tracks: many);
      await openSongs(tester);

      // The cut that parts the tab row in the middle, and the box that
      // gives up the row's height so the mini-player can come down.
      final cut = find.descendant(
        of: find.byType(MornyeBottomBar),
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is ClipPath &&
              widget.clipper.runtimeType.toString() == '_FoldClipper',
          skipOffstage: false,
        ),
        skipOffstage: false,
      );
      final row = find.ancestor(
        of: cut,
        matching: find.byWidgetPredicate(
          (widget) => widget is Align && widget.heightFactor != null,
          skipOffstage: false,
        ),
      );
      // How far the mini-player has come down, from 0 to 1.
      double lowered() => 1 - tester.widget<Align>(row.first).heightFactor!;
      // How far the halves have drawn back to the sides, from 0 to 1, read
      // from where the left half ends.
      double parted() {
        final size = tester.getSize(cut);
        final shape = tester.widget<ClipPath>(cut).clipper!.getClip(size);
        var edge = size.width / 2;
        while (edge > 0 &&
            !shape.contains(Offset(edge - 0.25, size.height - 30))) {
          edge -= 0.25;
        }
        return (size.width / 2 - edge) / (size.width / 2 - 52);
      }

      Future<int> watch() async {
        var midway = 0;
        for (var i = 0; i < 60; i++) {
          await tester.pump(const Duration(milliseconds: 16));
          final down = lowered();
          if (down < 0.03 || down > 0.97) continue;
          midway++;
          expect(parted(), closeTo(down, 0.02));
        }
        return midway;
      }

      // Scrolling down: the bar parts as the mini-player comes down.
      await tester.drag(trackRow('Track 3'), const Offset(0, -300));
      expect(await watch(), greaterThan(8));
      await tester.pumpAndSettle();
      expect(lowered(), 1);

      // And back: it fills in from the sides as the mini-player rises.
      await tester.tap(foldedLeading);
      expect(await watch(), greaterThan(8));
      await tester.pumpAndSettle();
      expect(lowered(), 0);
    });

    testWidgets('stays put when folding is switched off in Settings', (
      tester,
    ) async {
      await _pumpApp(
        tester,
        size: phone,
        tracks: many,
        preferences: {'fold_navigation_on_scroll': false},
      );
      await openSongs(tester);

      await tester.drag(trackRow('Track 3'), const Offset(0, -300));
      await tester.pumpAndSettle();

      expect(foldedSearch, findsNothing);
    });

    testWidgets('the folded bar keeps Search on its right', (tester) async {
      await _pumpApp(tester, size: phone, tracks: many);
      await openSongs(tester);
      await tester.drag(trackRow('Track 3'), const Offset(0, -300));
      await tester.pumpAndSettle();

      await tester.tap(foldedSearch);
      await tester.pumpAndSettle();

      expect(find.text('Search your library').hitTestable(), findsOneWidget);
    });

    testWidgets('unfolds when the list is back at its top', (tester) async {
      await _pumpApp(tester, size: phone, tracks: many);
      await openSongs(tester);

      await tester.drag(trackRow('Track 3'), const Offset(0, -300));
      await tester.pumpAndSettle();
      expect(foldedSearch, findsOneWidget);

      await tester.drag(trackRow('Track 9'), const Offset(0, 600));
      await tester.pumpAndSettle();
      expect(foldedSearch, findsNothing);
    });

    testWidgets('back returns to Home, then asks before leaving', (
      tester,
    ) async {
      await _pumpApp(tester, size: phone);
      await tester.tap(find.text('Search').last);
      await tester.pumpAndSettle();
      expect(find.text('Search your library'), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Welcome to NocTune'), findsOneWidget);

      await tester.binding.handlePopRoute();
      // The tab's own pages are asked first, which takes a frame.
      await tester.pump();
      await tester.pump();
      expect(find.text('Press back again to exit'), findsOneWidget);
      await tester.pumpAndSettle(const Duration(seconds: 3));
    });

    testWidgets('on glass its tabs are the glass tab bar, with one pill', (
      tester,
    ) async {
      await _pumpApp(tester, size: phone);

      final tabs = tester.widget<LiquidGlassTabBar>(
        find.byType(LiquidGlassTabBar),
      );
      expect(tabs.items.map((item) => item.label), [
        'Home',
        'Library',
        'Repo',
        'Search',
      ]);
      // The selection travels as a lens where the renderer can draw one.
      expect(tabs.pillStyle.mode, LiquidGlassPillMode.impellerOnly);
      expect(tabs.pillStyle.animated, isTrue);

      await tester.tap(find.text('Library').last, warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<LiquidGlassTabBar>(find.byType(LiquidGlassTabBar))
            .selectedIndex,
        1,
      );
    });

    testWidgets('the active tab takes the accent, not a colour of its own', (
      tester,
    ) async {
      await _pumpApp(tester, size: phone, preferences: {'accent': 'blue'});

      expect(
        tester
            .widget<LiquidGlassTabBar>(find.byType(LiquidGlassTabBar))
            .itemStyle
            .selectedColor,
        NocAccent.blue.onDark,
      );
    });

    testWidgets('with reduced motion its tabs are the flat bar', (
      tester,
    ) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await _pumpApp(tester, size: phone);

      expect(find.byType(LiquidGlassTabBar), findsNothing);
      await tester.tap(find.text('Library').last);
      await tester.pumpAndSettle();
      expect(find.text('Songs'), findsWidgets);
    });

    testWidgets('a sideways swipe puts a paused player away', (tester) async {
      final handler = _FakeHandler();
      await _pumpApp(
        tester,
        size: phone,
        handler: handler,
        nowPlaying: const MediaItem(id: 'file:///a.flac', title: 'Now Song'),
      );

      await tester.drag(miniTitle, const Offset(200, 0));
      await tester.pumpAndSettle();

      expect(handler.calls, ['clear']);
    });

    testWidgets('a sideways swipe changes the track while playing', (
      tester,
    ) async {
      final handler = _FakeHandler();
      await _pumpApp(
        tester,
        size: phone,
        handler: handler,
        playing: true,
        settle: false,
        nowPlaying: const MediaItem(id: 'file:///a.flac', title: 'Now Song'),
      );
      await tester.pump(const Duration(milliseconds: 500));

      await tester.drag(miniTitle, const Offset(-120, 0));
      await tester.pump(const Duration(milliseconds: 700));
      await tester.drag(miniTitle, const Offset(120, 0));
      await tester.pump(const Duration(milliseconds: 700));

      expect(handler.calls, ['next', 'previous']);
    });

    testWidgets('a hold offers the album, which opens behind the player', (
      tester,
    ) async {
      final track = _track('Now Song');
      await _pumpApp(
        tester,
        size: phone,
        handler: _FakeHandler(),
        currentTrack: track,
      );

      await tester.longPress(miniTitle);
      await tester.pumpAndSettle();
      expect(find.text('Add to playlist…'), findsOneWidget);
      await tester.tap(find.text('Go to artist'));
      await tester.pumpAndSettle();

      expect(find.byType(GroupScreen), findsOneWidget);
      expect(miniTitle, findsWidgets);
    });
  });

  group('opening the player', () {
    const song = MediaItem(id: 'file:///a.flac', title: 'Now Song');
    const frame = Duration(milliseconds: 16);

    // The surface the player is showing through, in screen coordinates.
    // A new page is kept offstage for its first frame, which still counts.
    final surface = find.byWidgetPredicate(
      (widget) =>
          widget is ClipRRect &&
          widget.clipper.runtimeType.toString() == 'PlayerSurfaceClipper',
      skipOffstage: false,
    );
    Rect shown(WidgetTester tester) =>
        tester.widget<ClipRRect>(surface).clipper!.getClip(Size.zero).outerRect;

    testWidgets('it grows out of the mini-player and pushes the tabs down', (
      tester,
    ) async {
      await _pumpApp(tester, size: phone, nowPlaying: song);
      final mini = tester.getRect(find.byKey(miniPlayerSurfaceKey));
      final tabs = tester.getTopLeft(find.text('Home').last).dy;
      expect(playerBarPush.value, 0);

      await tester.tap(miniTitle);
      await tester.pump();
      // It starts as the mini-player's own shape, in the same place, with
      // the tabs where they were.
      expect(shown(tester), mini);
      expect(playerBarPush.value, 0);

      var before = mini;
      var largestStep = 0.0;
      var midway = 0;
      for (var i = 0; i < 40; i++) {
        await tester.pump(frame);
        final now = shown(tester);
        // Its top goes up and its bottom goes down, and neither comes back.
        expect(now.top, lessThanOrEqualTo(before.top));
        expect(now.bottom, greaterThanOrEqualTo(before.bottom));
        largestStep = [
          largestStep,
          before.top - now.top,
          now.bottom - before.bottom,
        ].reduce((a, b) => a > b ? a : b);
        // The tabs stay just under its lower edge.
        expect(playerBarPush.value, closeTo(now.bottom - mini.bottom, 0.01));
        if (now.bottom < phone.height - 1) {
          midway++;
          expect(
            tester.getTopLeft(find.text('Home').last).dy,
            closeTo(tabs + playerBarPush.value, 0.01),
          );
        }
        before = now;
      }
      await tester.pumpAndSettle();

      expect(midway, greaterThan(8));
      // No part of it crosses the screen in a single frame.
      expect(largestStep, lessThan(110));
      expect(shown(tester), Offset.zero & phone);
      expect(playerBarPush.value, closeTo(phone.height - mini.bottom, 0.01));
      expect(find.byType(NowPlayingScreen), findsOneWidget);
    });

    testWidgets('closing it shrinks back into the mini-player', (tester) async {
      await _pumpApp(tester, size: phone, nowPlaying: song);
      final mini = tester.getRect(find.byKey(miniPlayerSurfaceKey));
      await tester.tap(miniTitle);
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Close player'));
      await tester.pump();
      var before = shown(tester);
      for (var i = 0; i < 30 && surface.evaluate().isNotEmpty; i++) {
        await tester.pump(frame);
        if (surface.evaluate().isEmpty) break;
        final now = shown(tester);
        expect(now.top, greaterThanOrEqualTo(before.top));
        expect(now.bottom, lessThanOrEqualTo(before.bottom));
        before = now;
      }
      await tester.pumpAndSettle();

      // It ended on the mini-player, and the tabs are back where they were.
      expect(before.top, closeTo(mini.top, 12));
      expect(playerBarPush.value, 0);
      expect(find.byType(NowPlayingScreen), findsNothing);
      expect(miniTitle, findsOneWidget);
    });

    testWidgets('dragging it down uncovers the tabs and closes it', (
      tester,
    ) async {
      await _pumpApp(tester, size: phone, nowPlaying: song);
      await tester.tap(miniTitle);
      await tester.pumpAndSettle();

      // On the cover, which leaves vertical drags to the page.
      final finger = await tester.startGesture(const Offset(195, 300));
      await finger.moveBy(const Offset(0, 40));
      await tester.pump();
      await finger.moveBy(const Offset(0, 300));
      await tester.pump();

      // Under the finger the page has come down whole, off tabs that are
      // already in their place.
      expect(shown(tester).top, closeTo(340, 20));
      expect(shown(tester).height, phone.height);
      expect(playerBarPush.value, 0);

      await finger.up();
      await tester.pumpAndSettle();
      expect(playerBarPush.value, 0);
      expect(find.byType(NowPlayingScreen), findsNothing);
    });

    for (final full in [false, true]) {
      testWidgets('dragged shut, the ${full ? 'full screen' : 'square'} cover '
          'lands on the mini-player\'s', (tester) async {
        await _pumpApp(
          tester,
          size: phone,
          nowPlaying: song,
          preferences: {'full_screen_cover': full},
        );
        final mini = tester.getRect(find.byKey(miniPlayerCoverKey));
        await tester.tap(miniTitle);
        await tester.pumpAndSettle();
        final flying = find.descendant(
          of: find.byType(GrowingPlayer),
          matching: find.byType(PlayerCover),
        );
        // At rest only the page draws the cover.
        expect(flying, findsOneWidget);
        expect(playerFullCoverOpacity.value, 1);

        await tester.fling(
          find.byType(NowPlayingScreen),
          const Offset(0, 400),
          1500,
        );
        await tester.pump();
        expect(playerCoverFlying.value, isTrue);
        expect(flying, findsNWidgets(2));

        var last = tester.getRect(flying.last);
        var deepest = 0.0;
        for (var i = 0; i < 120; i++) {
          await tester.pump(frame);
          if (flying.evaluate().length < 2) break;
          last = tester.getRect(flying.last);
          if (miniPlayerDip.value > deepest) deepest = miniPlayerDip.value;
          // It stays on the bar's own cover while the bar gives under it.
          if (miniPlayerDip.value > 0) {
            expect(
              last.top,
              closeTo(tester.getRect(find.byKey(miniPlayerCoverKey)).top, 0.01),
            );
          }
        }
        await tester.pumpAndSettle();

        expect(deepest, greaterThan(0));
        expect(last.left, closeTo(mini.left, 0.5));
        expect(last.width, closeTo(mini.width, 0.5));
        expect(playerCoverFlying.value, isFalse);
        expect(playerFullCoverOpacity.value, 1);
        expect(find.byType(NowPlayingScreen), findsNothing);
      });
    }

    testWidgets('pulled up, it follows the finger and opens', (tester) async {
      await _pumpApp(tester, size: phone, nowPlaying: song);
      final mini = tester.getRect(find.byKey(miniPlayerSurfaceKey));

      final finger = await tester.startGesture(tester.getCenter(miniTitle));
      await finger.moveBy(const Offset(0, -30));
      await tester.pump();
      await finger.moveBy(const Offset(0, -270));
      await tester.pump();
      final held = shown(tester);
      expect(held.top, closeTo(mini.top - 300, 40));
      expect(playerBarPush.value, greaterThan(0));

      // Let go, it carries on from there rather than starting again.
      await finger.up();
      await tester.pump();
      await tester.pump(frame);
      expect(shown(tester).top, lessThanOrEqualTo(held.top));
      await tester.pumpAndSettle();
      expect(shown(tester), Offset.zero & phone);
      expect(find.byType(NowPlayingScreen), findsOneWidget);
    });

    testWidgets('pulled up a little and let go, it goes back', (tester) async {
      await _pumpApp(tester, size: phone, nowPlaying: song);

      final finger = await tester.startGesture(tester.getCenter(miniTitle));
      await finger.moveBy(const Offset(0, -30));
      await tester.pump();
      await finger.moveBy(const Offset(0, -10));
      await tester.pump(const Duration(milliseconds: 500));
      await finger.up();
      await tester.pumpAndSettle();

      expect(find.byType(NowPlayingScreen), findsNothing);
      expect(playerBarPush.value, 0);
      expect(miniTitle, findsOneWidget);
    });

    testWidgets('with reduced motion it fades in and nothing moves', (
      tester,
    ) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await _pumpApp(tester, size: phone, nowPlaying: song);

      await tester.tap(miniTitle);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(surface, findsNothing);
      expect(playerBarPush.value, 0);
      await tester.pumpAndSettle();
      expect(find.byType(NowPlayingScreen), findsOneWidget);
    });
  });

  testWidgets('an empty library shows a welcome state', (tester) async {
    await _pumpApp(tester, size: phone);

    expect(find.text('Welcome to NocTune'), findsOneWidget);
  });

  testWidgets('an empty library on Android offers a device scan', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    await _pumpApp(tester, size: phone);

    await tester.tap(find.text('Scan this device'));
    debugDefaultTargetPlatformOverride = null;

    expect(_IdleScanController.scans, 1);
    expect(find.text('Import files'), findsOneWidget);
  });

  testWidgets('an empty library on iOS offers import only', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    await _pumpApp(tester, size: phone);
    debugDefaultTargetPlatformOverride = null;

    expect(find.text('Scan this device'), findsNothing);
    expect(find.text('Import files'), findsOneWidget);
  });

  testWidgets('scan progress is shown with a way to cancel', (tester) async {
    await _pumpApp(tester, size: phone, scan: const ScanRunning(20, 300));

    expect(find.text('Reading tracks · 20 of 300'), findsOneWidget);
    expect(find.text('Cancel'), findsOneWidget);
  });

  testWidgets('a denied permission explains itself and offers a retry', (
    tester,
  ) async {
    await _pumpApp(
      tester,
      size: phone,
      scan: const ScanNeedsPermission(permanentlyDenied: false),
    );

    expect(find.textContaining('needs access to your music'), findsOneWidget);
    expect(find.text('Allow'), findsOneWidget);
  });

  testWidgets('the profile picture opens Settings, and back closes it', (
    tester,
  ) async {
    await _pumpApp(tester, size: phone);
    final heading = find.text('Appearance').hitTestable();
    expect(heading, findsNothing);

    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    expect(heading, findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(heading, findsNothing);
    expect(find.text('Welcome to NocTune').hitTestable(), findsOneWidget);
  });

  testWidgets('a pull down at the top of Settings closes it', (tester) async {
    await _pumpApp(tester, size: phone);
    final heading = find.text('Appearance').hitTestable();
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();

    // A short pull settles back, a long one closes.
    await tester.drag(heading, const Offset(0, 90));
    await tester.pumpAndSettle();
    expect(heading, findsOneWidget);
    await tester.drag(heading, const Offset(0, 420));
    await tester.pumpAndSettle();
    expect(heading, findsNothing);
  });

  testWidgets('a page opened in Settings closes before Settings does', (
    tester,
  ) async {
    await _pumpApp(tester, size: phone);
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Local Library'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Review duplicates'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Review duplicates'));
    await tester.pumpAndSettle();
    expect(find.byType(DuplicatesScreen), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(DuplicatesScreen), findsNothing);
    expect(find.byType(LocalLibraryPage), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(LocalLibraryPage), findsNothing);
    expect(find.byType(SettingsScreen), findsOneWidget);
  });

  testWidgets('opens on the tab chosen in Settings', (tester) async {
    await _pumpApp(
      tester,
      size: phone,
      preferences: {'startup_tab': 'library'},
    );
    expect(find.byType(LibraryScreen).hitTestable(), findsOneWidget);
  });

  testWidgets('glass in the Settings sheet can find what is behind it', (
    tester,
  ) async {
    tester.view.padding = const FakeViewPadding(top: 40);
    addTearDown(tester.view.resetPadding);
    await _pumpApp(tester, size: phone);
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    final page = tester.element(find.byType(SettingsScreen));
    // The lens looks its place up in a picture this large, so it has to be
    // the screen's size, not the sheet's.
    expect(MediaQuery.sizeOf(page), phone);
    // A stretching list hides the page from the glass on it.
    expect(find.byType(StretchingOverscrollIndicator), findsNothing);
  });

  testWidgets('hiding the Repo tab in Settings changes the bar at once', (
    tester,
  ) async {
    await _pumpApp(tester, size: phone);
    expect(find.text('Repo'), findsWidgets);
    ProviderScope.containerOf(tester.element(find.byType(NocTuneApp)))
        .read(settingsProvider.notifier)
        .setShowRepoTab(false);
    await tester.pumpAndSettle();
    expect(find.text('Repo'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a hidden status bar reaches the system', (tester) async {
    final asked = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('noctune/screen'),
      (call) async {
        if (call.method == 'hideStatusBar') asked.add(call.arguments);
        return null;
      },
    );
    await _pumpApp(tester, size: phone, preferences: {'hide_status_bar': true});
    expect(asked, [true]);
    ProviderScope.containerOf(tester.element(find.byType(NocTuneApp)))
        .read(settingsProvider.notifier)
        .setHideStatusBar(false);
    await tester.pumpAndSettle();
    expect(asked, [true, false]);
  });

  testWidgets('Repo holds the extensions, and back returns to Home', (
    tester,
  ) async {
    await _pumpApp(tester, size: phone);
    await tester.tap(find.text('Repo').last);
    await tester.pumpAndSettle();
    expect(find.text('Extension Repo').hitTestable(), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Repositories'));
    await tester.pumpAndSettle();
    expect(find.byType(ExtensionRepositoriesPage), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Extension Repo').hitTestable(), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Welcome to NocTune').hitTestable(), findsOneWidget);
  });

  testWidgets('tabs keep their place when left and returned to', (
    tester,
  ) async {
    await _pumpApp(
      tester,
      size: phone,
      tracks: [for (var i = 0; i < 40; i++) _track('Track $i')],
    );
    await openSongs(tester);
    await tester.drag(trackRow('Track 3'), const Offset(0, -900));
    await tester.pumpAndSettle();
    expect(trackRow('Track 3').hitTestable(), findsNothing);
    final place = tester.getTopLeft(trackRow('Track 15').hitTestable());

    await tester.tap(find.byKey(const ValueKey('mornye-compact-leading')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Search').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Library').last);
    await tester.pumpAndSettle();

    // Still scrolled to where it was left.
    expect(trackRow('Track 3').hitTestable(), findsNothing);
    expect(tester.getTopLeft(trackRow('Track 15').hitTestable()), place);
  });

  testWidgets('the mixes hold still while something covers the app', (
    tester,
  ) async {
    addTearDown(
      () => tester.binding.handleAppLifecycleStateChanged(
        AppLifecycleState.resumed,
      ),
    );
    final songs = [for (var i = 0; i < 12; i++) _track('Song $i')];
    await _pumpApp(
      tester,
      size: phone,
      tracks: songs,
      mixes: [
        (
          mix: LibraryMix(
            kind: LibraryMixKind.favorites,
            key: '',
            label: '',
            artists: const ['Artist'],
            songIds: [for (final song in songs) '${song.id}'],
          ),
          tracks: songs,
        ),
      ],
      settle: false,
    );
    bool drifting() =>
        tester.state<TopPicksShelfState>(find.byType(TopPicksShelf)).drifting;
    expect(drifting(), isTrue);

    // The notification shade comes down over the app. Every frame the app
    // draws from here on, the system has to blur again behind the shade.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(drifting(), isFalse);

    // And goes back up: the colours flow on.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(drifting(), isTrue);

    // A page over the whole app, as Settings is: nothing moves behind it.
    final app = tester.state<NavigatorState>(find.byType(Navigator).first);
    app.push<void>(
      PageRouteBuilder(
        opaque: false,
        pageBuilder: (_, _, _) => const SizedBox.expand(),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(drifting(), isFalse);
    app.pop();
    await tester.pump();
    expect(drifting(), isTrue);

    // Another tab hides Home.
    await tester.tap(find.text('Library').last);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(
      tester
          .state<TopPicksShelfState>(
            find.byType(TopPicksShelf, skipOffstage: false),
          )
          .drifting,
      isFalse,
    );
  });

  testWidgets('the mini-player is hidden while nothing is loaded', (
    tester,
  ) async {
    await _pumpApp(tester, size: phone);

    expect(find.byTooltip('Next'), findsNothing);
  });

  testWidgets('the mini-player shows the loaded track', (tester) async {
    await _pumpApp(
      tester,
      size: phone,
      nowPlaying: const MediaItem(id: 'file:///a.flac', title: 'Now Song'),
    );
    expect(miniTitle, findsOneWidget);
    expect(find.byTooltip('Next'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(MiniPlayer),
        matching: find.byTooltip('Play'),
      ),
      findsOneWidget,
    );
  });

  group('startup popups', () {
    const manifest =
        '{"version": "1.2.0", "url": "https://example.com/release", '
        '"notes": ["Synchronised lyrics"]}';

    testWidgets('a first launch goes through the first run, and only once', (
      tester,
    ) async {
      await _pumpApp(tester, size: phone, firstLaunch: true, settle: false);
      // It never stands still.
      Future<void> wait() async {
        for (var i = 0; i < 30; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
      }

      Future<void> tap(String label) async {
        await tester.tap(find.bySemanticsLabel(label).last);
        await wait();
      }

      await wait();

      expect(find.byType(AppShell), findsNothing);
      await tap('Get Started');
      // Language, search and library; the rest is for Android.
      await tap('Next');
      await tap('Next');
      await tap('Next');
      await tap('Open NocTune');
      await tester.pumpAndSettle();

      expect(find.byType(AppShell), findsOneWidget);
      expect(find.byType(FirstRunPage), findsNothing);
      final preferences = await SharedPreferences.getInstance();
      expect(preferences.getBool('welcome_seen'), isTrue);
    });

    testWidgets('an ordinary launch shows no popup', (tester) async {
      await _pumpApp(tester, size: phone);

      expect(find.byType(FirstRunPage), findsNothing);
      expect(find.text('Update available'), findsNothing);
    });

    testWidgets('a newer release is announced with both versions', (
      tester,
    ) async {
      await _pumpApp(tester, size: phone, updateManifest: manifest);

      expect(find.text('Update available'), findsOneWidget);
      expect(find.text('1.0.0'), findsOneWidget);
      expect(find.text('1.2.0'), findsOneWidget);
      expect(find.textContaining('Synchronised lyrics'), findsOneWidget);

      await tester.tap(find.text('Later'));
      await tester.pumpAndSettle();
      expect(find.text('Update available'), findsNothing);
    });

    testWidgets('a required update offers only the update', (tester) async {
      await _pumpApp(
        tester,
        size: phone,
        updateManifest:
            '{"version": "2.0.0", "url": "https://example.com/r", '
            '"mandatory": true}',
      );

      expect(find.text('Update required'), findsOneWidget);
      expect(find.text('View Release'), findsOneWidget);
      expect(find.text('Later'), findsNothing);

      // Tapping outside must not dismiss it.
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(find.text('Update required'), findsOneWidget);
    });
  });

  testWidgets('navigates between destinations', (tester) async {
    await _pumpApp(tester, size: phone);

    await tester.tap(find.text('Library').last);
    await tester.pumpAndSettle();
    expect(find.text('Songs'), findsWidgets);

    await tester.tap(find.text('Search').last);
    await tester.pumpAndSettle();
    expect(find.text('Search your library'), findsOneWidget);

    await tester.tap(find.text('Home').last);
    await tester.pumpAndSettle();
    expect(find.text('Welcome to NocTune'), findsOneWidget);
  });

  testWidgets('the layout survives large text on a small phone', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await _pumpApp(
      tester,
      size: const Size(320, 568),
      tracks: [_track('A very long track title that should be truncated')],
    );

    expect(tester.takeException(), isNull);
  });

  group('home', () {
    final songs = [_track('Aashish'), _track('Balenci'), _track('Sustari')];

    testWidgets('an album opened from Home keeps the bar and mini-player', (
      tester,
    ) async {
      await _pumpApp(
        tester,
        size: const Size(390, 1700),
        tracks: songs,
        albums: const [
          TrackGroupSummary(name: 'P-POP CULTURE', trackCount: 3, artist: 'KA'),
        ],
        nowPlaying: const MediaItem(id: 'file:///a.flac', title: 'Now Song'),
      );

      await tester.tap(find.bySemanticsLabel('Album P-POP CULTURE'));
      await tester.pumpAndSettle();

      // Its page, with the navigation still on screen and usable.
      expect(find.text('3 songs · 9 min'), findsOneWidget);
      expect(find.byType(MornyeBottomBar), findsOneWidget);
      expect(miniTitle.hitTestable(), findsOneWidget);

      // Back leaves the page before it does anything else.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('3 songs · 9 min'), findsNothing);
      expect(find.text('Top Picks for You'), findsOneWidget);
      expect(find.text('Press back again to exit'), findsNothing);
    });
  });

  testWidgets('a second tap on Search puts the keyboard up, and back leaves '
      'the search before the page', (tester) async {
    await _pumpApp(tester, size: phone);
    await tester.tap(find.text('Search').last);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('search-title')), findsOneWidget);
    expect(tester.testTextInput.isVisible, isFalse);

    await tester.tap(find.text('Search').last);
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isTrue);

    await tester.enterText(find.byType(TextField), 'zzz');
    await tester.pumpAndSettle();
    expect(find.text('No matches'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Search your library').hitTestable(), findsOneWidget);
    expect(tester.testTextInput.isVisible, isFalse);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('home-title')), findsOneWidget);
  });

  testWidgets(
    'in Arabic the bar runs from the right and opens what is tapped',
    (tester) async {
      addTearDown(() => appLanguage = 'en');
      await _pumpApp(
        tester,
        size: phone,
        preferences: const {'app_language': 'ar'},
      );
      String of(String english) => trIn('ar', english);
      final home = tester.getCenter(find.text(of('Home')).last);
      final search = tester.getCenter(find.text(of('Search')).last);
      expect(home.dx, greaterThan(search.dx));

      await tester.tapAt(tester.getCenter(find.text(of('Library')).last));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('library-title')), findsOneWidget);

      // A second tap on the open tab reaches it too.
      await tester.tapAt(search);
      await tester.pumpAndSettle();
      await tester.tapAt(search);
      await tester.pumpAndSettle();
      expect(tester.testTextInput.isVisible, isTrue);
    },
  );

  testWidgets('the Material look has its own bar, and every tab opens', (
    tester,
  ) async {
    final song = _track('Alpha');
    await _pumpApp(
      tester,
      size: const Size(393, 852),
      tracks: [song],
      currentTrack: song,
      preferences: {'theme_style': 'material'},
    );
    final bar = find.byType(FloatingNavigationBar);
    expect(bar, findsOneWidget);
    expect(find.byType(MornyeTabBar), findsNothing);
    expect(find.byType(MiniPlayer), findsOneWidget);
    for (final tab in ['Library', 'Repo', 'Search', 'Home']) {
      await tester.tap(
        find.descendant(of: bar, matching: find.byTooltip(tab)),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: tab);
      expect(
        find.descendant(of: bar, matching: find.text(tab)),
        findsOneWidget,
        reason: 'only the open tab shows its name',
      );
    }
  });

}
