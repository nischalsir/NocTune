import 'dart:convert';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/app/providers.dart';
import 'package:noctune/data/models/track.dart';
import 'package:noctune/features/extensions/extension_controller.dart';
import 'package:noctune/features/playback/noc_audio_handler.dart';
import 'package:noctune/features/search/feed/explore.dart';
import 'package:noctune/features/search/feed/feed_page.dart';
import 'package:noctune/features/search/search_history.dart';
import 'package:noctune/features/search/search_screen.dart';
import 'package:noctune/third_party/mornye/material/home_stage.dart';
import 'package:noctune/third_party/mornye/material/material_look_theme.dart';
import 'package:noctune/third_party/mornye/material/sleeve_stack.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../tool/preview_feed.dart';

class _FakeHandler extends Fake implements NocAudioHandler {}

class _Feeds extends PreviewFeedChannel {
  _Feeds({this.broken = false, String cover = ''}) : super([cover]);

  bool broken;

  /// The pages asked for: the source, and the section of it.
  final asked = <(String, String?)>[];

  @override
  Future<List<Map<String, Object?>>> exploreFeed(
    String providerId, {
    String? section,
  }) {
    asked.add((providerId, section));
    if (broken) throw Exception('No connection');
    return super.exploreFeed(providerId, section: section);
  }
}

void main() {
  Future<void> settle(WidgetTester tester) async {
    for (var frame = 0; frame < 12; frame++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<ProviderContainer> pump(
    WidgetTester tester,
    _Feeds feeds, {
    Map<String, Object> kept = const {},
    MediaItem? playing,
  }) async {
    tester.view
      ..physicalSize = const Size(390, 844)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({
      'theme_style': 'material',
      ...kept,
    });
    final preferences = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(preferences),
          audioHandlerProvider.overrideWithValue(_FakeHandler()),
          currentMediaItemProvider.overrideWith((ref) => Stream.value(playing)),
          playbackStateProvider.overrideWith(
            (ref) => Stream.value(PlaybackState(playing: playing != null)),
          ),
          allTracksProvider.overrideWith((ref) => <Track>[]),
          searchResultsProvider.overrideWith((ref, query) => <Track>[]),
          extensionChannelProvider.overrideWithValue(feeds),
        ],
        child: MaterialApp(
          theme: MaterialLookTheme.build(
            Brightness.dark,
            wallpaper: null,
            seed: Colors.red,
            pureBlack: false,
            softLight: false,
            fontFamily: null,
          ),
          home: Scaffold(body: SearchScreen(onOpenSettings: () {})),
        ),
      ),
    );
    await settle(tester);
    return ProviderScope.containerOf(tester.element(find.byType(SearchScreen)));
  }

  testWidgets('rests on the front page of the first source that has one', (
    tester,
  ) async {
    final feeds = _Feeds();
    await pump(tester, feeds);

    expect(feeds.asked, [('gamma', null)]);
    expect(find.text('Quick picks'), findsOneWidget);

    // The other source's page comes in its place.
    await tester.tap(find.byKey(const ValueKey('search-feed-source')));
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('search-feed-delta')));
    await settle(tester);
    expect(feeds.asked.last, ('delta', null));
  });

  testWidgets('the button of the picture whose song plays turns', (
    tester,
  ) async {
    // Only what has a picture is shown large; this one never comes.
    const cover = 'file:///nowhere/cover.jpg';
    Iterable<String> playing() => [
      for (final pick in tester.widget<HomeStage>(find.byType(HomeStage)).picks)
        if (pick.playing) pick.title,
    ];
    await pump(tester, _Feeds(cover: cover));
    expect(playing(), isEmpty);

    await tester.pumpWidget(const SizedBox());
    await pump(
      tester,
      _Feeds(cover: cover),
      playing: const MediaItem(
        id: '1',
        title: 'Neon Weather',
        artist: 'Kite Season',
      ),
    );
    expect(playing(), ['Neon Weather']);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the whole of a section opens on a page of its own', (
    tester,
  ) async {
    final feeds = _Feeds();
    await pump(tester, feeds);

    await tester.tap(find.byTooltip('Show all: Quick picks'));
    await settle(tester);

    expect(find.byType(FeedPage), findsOneWidget);
    expect(feeds.asked.last, ('gamma', 'quick'));
    expect(find.text('Halfway Home'), findsOneWidget);
  });

  testWidgets('the last front page shows at once, without a connection', (
    tester,
  ) async {
    final page = await const PreviewFeedChannel(['']).exploreFeed('gamma');
    await pump(
      tester,
      _Feeds(broken: true),
      kept: {
        'search_feed': jsonEncode({
          'source': 'gamma',
          'at': DateTime(2026).millisecondsSinceEpoch,
          'sections': page,
        }),
      },
    );

    expect(find.text('Quick picks'), findsOneWidget);
    expect(find.text("Couldn't load the feed"), findsNothing);
  });

  testWidgets('a page that cannot be read says so, and is read again', (
    tester,
  ) async {
    final feeds = _Feeds(broken: true);
    await pump(tester, feeds);
    expect(find.text("Couldn't load the feed"), findsOneWidget);

    feeds.broken = false;
    await tester.tap(find.text('Retry'));
    await settle(tester);
    expect(find.text("Couldn't load the feed"), findsNothing);
    expect(find.text('Quick picks'), findsOneWidget);
  });

  testWidgets('the field brings up the last searches; clearing them asks', (
    tester,
  ) async {
    final container = await pump(
      tester,
      _Feeds(),
      kept: {
        'search_history': ['bal', 'aash'],
      },
    );
    expect(find.text('bal'), findsNothing);

    await tester.tap(find.byType(TextField));
    await settle(tester);
    expect(find.text('Recent'), findsOneWidget);

    await tester.tap(find.byTooltip('Remove bal'));
    await settle(tester);
    expect(find.text('bal'), findsNothing);
    expect(find.text('aash'), findsOneWidget);

    await tester.tap(find.text('Clear all'));
    await settle(tester);
    expect(container.read(searchHistoryProvider), ['aash']);
    await tester.tap(find.text('Clear all').last);
    await settle(tester);
    expect(container.read(searchHistoryProvider), isEmpty);
    expect(find.text('No recent searches'), findsOneWidget);
  });

  testWidgets('results come in runs, and fit a small screen with large text', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await pump(tester, _Feeds());
    tester.view.physicalSize = const Size(320, 568);
    await settle(tester);

    await tester.enterText(find.byType(TextField), 'anything');
    await settle(tester);
    expect(find.text('Artists'), findsWidgets);
    expect(find.text('Sort'), findsOneWidget);

    await tester.tap(find.byTooltip('Clear'));
    await settle(tester);
    expect(find.text('Sort'), findsNothing);
  });

  test('podcasts are left out of a front page', () {
    final section = ExploreSection.fromMap({
      'title': 'New',
      'items': [
        {'id': '1', 'item_type': 'track', 'title': 'Song'},
        {'id': '2', 'item_type': 'episode', 'title': 'Episode'},
        {'id': '3', 'item_type': 'show', 'title': 'Show'},
      ],
    });
    expect([for (final item in section.items) item.name], ['Song']);
  });

  group('as covers', () {
    const kept = {'cover_search': true};

    testWidgets('results stand in a stack, and Back returns to the page', (
      tester,
    ) async {
      await pump(tester, _Feeds(), kept: kept);
      expect(find.byType(SleeveStack), findsNothing);

      await tester.enterText(find.byType(TextField), 'li');
      await settle(tester);
      expect(find.byType(SleeveStack), findsOneWidget);

      await tester.tap(find.byTooltip('Back'));
      await settle(tester);
      expect(find.byType(SleeveStack), findsNothing);
      expect(find.text('Quick picks').hitTestable(), findsOneWidget);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        isEmpty,
      );
    });

    testWidgets('the last searches can be run again and forgotten', (
      tester,
    ) async {
      final container = await pump(
        tester,
        _Feeds(),
        kept: {
          ...kept,
          'search_history': ['bal', 'aash'],
        },
      );
      await tester.tap(find.byType(TextField));
      await settle(tester);
      await tester.tap(find.byTooltip('Remove bal'));
      await settle(tester);
      expect(container.read(searchHistoryProvider), ['aash']);

      await tester.tap(find.text('aash'));
      await settle(tester);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'aash',
      );
    });

    testWidgets('fits a small screen with large text', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      await pump(tester, _Feeds(), kept: kept);
      tester.view.physicalSize = const Size(320, 568);
      await settle(tester);
      await tester.enterText(find.byType(TextField), 'anything');
      await settle(tester);
      expect(tester.takeException(), isNull);
    });
  });
}
