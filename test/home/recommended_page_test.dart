import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/app/providers.dart';
import 'package:noctune/core/theme/noc_palette.dart';
import 'package:noctune/core/theme/noc_theme.dart';
import 'package:noctune/data/models/playlist.dart';
import 'package:noctune/data/models/track.dart';
import 'package:noctune/features/extensions/extension_channel.dart';
import 'package:noctune/features/extensions/extension_controller.dart';
import 'package:noctune/features/extensions/extension_models.dart';
import 'package:noctune/features/home/recommended_page.dart';
import 'package:noctune/features/playback/noc_audio_handler.dart';
import 'package:noctune/features/search/feed/feed_page.dart';
import 'package:noctune/features/search/feed/feed_songs.dart';
import 'package:noctune/third_party/mornye/material/material_look_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

ExtensionTrackResult _song(String title, {String type = 'track'}) =>
    ExtensionTrackResult(
      id: title,
      title: title,
      artist: 'Artist of $title',
      providerId: 'ytmusic',
      itemType: type,
    );

List<ExtensionTrackResult> _songs(String name, int count) => [
  for (var i = 1; i <= count; i++) _song('$name $i'),
];

class _Channel extends ExtensionChannel {
  ExtensionHomeFeed feed = const ExtensionHomeFeed();
  final asked = <({String? provider, String? mood, List<String> artists})>[];
  Completer<void>? wait;

  @override
  bool get isSupported => true;

  @override
  Future<List<InstalledExtension>> init({required String musicDir}) async =>
      const [];

  @override
  Future<List<InstalledExtension>> list() async => const [];

  @override
  Future<List<ExtensionTrackResult>> search(
    String query, {
    int limit = 50,
    String? filter,
    String? providerId,
  }) async => const [];

  @override
  Future<ExtensionHomeFeed> getHomeFeed({
    List<String> seedArtists = const [],
    List<String> seedTracks = const [],
    String? providerId,
    String? chipParams,
  }) async {
    asked.add((provider: providerId, mood: chipParams, artists: seedArtists));
    await wait?.future;
    return feed;
  }

  @override
  Future<String?> resolveStream(
    ExtensionTrackResult track, {
    required String musicDir,
  }) async => 'http://127.0.0.1/${track.id}';

  @override
  String buildLazyStreamUri(ExtensionTrackResult track) =>
      'http://127.0.0.1/${track.id}';
}

class _Handler extends Fake implements NocAudioHandler {
  int _asked = 0;

  @override
  int ask() => ++_asked;

  @override
  bool isLatest(int ask) => ask == _asked;

  List<String>? played;
  int? from;

  @override
  Future<void> playTracks(List<Track> tracks, {int initialIndex = 0}) async {
    played = [for (final track in tracks) track.title];
    from = initialIndex;
  }
}

void main() {
  group('the two cards', () {
    List<(String, int)> cards(ExtensionHomeFeed feed, {bool personal = true}) =>
        [
          for (final card in recommendationCards(feed, personal: personal))
            (card.title, card.tracks.length),
        ];

    test('are what suits the listener and what is popular', () {
      expect(
        cards(
          ExtensionHomeFeed(
            forYou: _songs('For', 3),
            becauseYouListenTo: _songs('Like', 2),
            freshFinds: _songs('New', 2),
            trending: _songs('Hit', 4),
          ),
        ),
        [('Based on what you play', 7), ('Trending now', 4)],
      );
    });

    test('never show a song twice, nor an album as a song', () {
      final both = _song('Both');
      expect(
        cards(
          ExtensionHomeFeed(
            forYou: [
              both,
              both,
              _song('An album', type: 'album'),
            ],
            trending: [both, _song('Hit')],
          ),
        ),
        [('Based on what you play', 1), ('Trending now', 1)],
      );
    });

    test('are both filled by the picks when nothing is popular', () {
      expect(cards(ExtensionHomeFeed(forYou: _songs('For', 9))), [
        ('Based on what you play', 5),
        ('More to discover', 4),
      ]);
      expect(
        cards(
          ExtensionHomeFeed(
            forYou: _songs('For', 3),
            becauseYouListenTo: _songs('Like', 5),
          ),
        ),
        [('Based on what you play', 3), ('More to discover', 5)],
      );
    });

    test('claim no taste where there is none to go by', () {
      final card = recommendationCards(
        ExtensionHomeFeed(forYou: _songs('For', 1), becauseArtist: 'Adele'),
        personal: false,
      ).single;
      expect(card.title, 'Popular picks');
      expect(card.reason, isNot(contains('Adele')));
    });

    test('are not there without songs', () {
      expect(cards(const ExtensionHomeFeed()), isEmpty);
    });
  });

  late _Channel channel;
  late _Handler handler;

  Future<void> pump(
    WidgetTester tester, {
    Size size = const Size(390, 1600),
    double textScale = 1,
    Brightness brightness = Brightness.dark,
    bool still = false,
    bool material = false,
    List<Track> library = const [],
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    handler = _Handler();
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          sharedPreferencesProvider.overrideWithValue(preferences),
          audioHandlerProvider.overrideWithValue(handler),
          extensionChannelProvider.overrideWithValue(channel),
          libraryStatsProvider.overrideWith(
            (ref) => const LibraryStats(
              trackCount: 20,
              albumCount: 20,
              artistCount: 20,
              totalDuration: Duration(hours: 1),
            ),
          ),
          allTracksProvider.overrideWith((ref) => library),
          recentlyPlayedProvider.overrideWith((ref) => const []),
          mostPlayedProvider.overrideWith((ref) => const []),
          favoritesProvider.overrideWith((ref) => const []),
          topGroupsProvider.overrideWith(
            (ref, group) => const [
              TrackGroupSummary(name: 'Nina Simone', trackCount: 9),
            ],
          ),
          currentMediaItemProvider.overrideWith((ref) => Stream.value(null)),
        ],
        child: MaterialApp(
          theme: material
              ? MaterialLookTheme.build(
                  brightness,
                  wallpaper: null,
                  seed: Colors.teal,
                  pureBlack: false,
                  softLight: false,
                  fontFamily: null,
                )
              : buildNocTheme(brightness, NocAccent.values.first),
          home: MediaQuery(
            data: MediaQueryData(
              size: size,
              textScaler: TextScaler.linear(textScale),
              disableAnimations: still,
            ),
            child: const Scaffold(body: RecommendedPage()),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  setUp(
    () => channel = _Channel()
      ..feed = ExtensionHomeFeed(
        forYou: _songs('For', 8),
        becauseArtist: 'Nina Simone',
        trending: _songs('Hit', 3),
      ),
  );

  testWidgets('shows both cards from YouTube Music, with nothing to choose', (
    tester,
  ) async {
    await pump(tester);

    expect(find.text('Based on what you play'), findsOneWidget);
    expect(find.text('Because you listen to Nina Simone'), findsOneWidget);
    expect(find.text('Trending now'), findsOneWidget);
    expect(find.text('For 1'), findsOneWidget);
    expect(find.text('Artist of For 1'), findsOneWidget);

    final asked = channel.asked.single;
    expect(asked.provider, 'ytmusic');
    expect(asked.mood, isNull);
    expect(asked.artists, contains('Nina Simone'));
    expect(find.byType(ChoiceChip), findsNothing);
    expect(find.byType(FilterChip), findsNothing);
  });

  testWidgets('a song plays with the rest of its card after it', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.text('Hit 2'));
    await tester.pump(const Duration(seconds: 1));

    expect(handler.played, ['Hit 1', 'Hit 2', 'Hit 3']);
    expect(handler.from, 1);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('a card plays from its button', (tester) async {
    await pump(tester);
    await tester.tap(find.byTooltip('Play Based on what you play'));
    await tester.pump(const Duration(seconds: 1));

    expect(handler.played, hasLength(8));
    expect(handler.from, 0);
    await tester.pump(const Duration(seconds: 5));
  });

  for (final still in [false, true]) {
    testWidgets('a card opens to all of its songs, still: $still', (
      tester,
    ) async {
      await pump(tester, still: still);
      expect(find.text('For 6'), findsNothing);

      await tester.tap(find.text('Show all 8'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('For 8'), findsOneWidget);

      await tester.tap(find.text('Show less'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('For 6'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('refreshing keeps the songs until the new ones are there', (
    tester,
  ) async {
    await pump(tester);
    channel
      ..wait = Completer()
      ..feed = ExtensionHomeFeed(forYou: _songs('Other', 4));
    await tester.tap(find.byTooltip('Refresh suggestions'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('For 1'), findsOneWidget);

    channel.wait!.complete();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('For 1'), findsNothing);
    expect(find.text('Other 1'), findsOneWidget);
  });

  testWidgets('in the Material look all songs stand under their covers', (
    tester,
  ) async {
    await pump(tester, material: true, size: const Size(390, 3000));
    expect(find.byType(FeedPage), findsOneWidget);
    expect(find.text('For 1'), findsOneWidget);
    expect(find.text('For 8'), findsOneWidget);
    // Trending songs stand among the day's, and not again under them.
    expect(find.text('Hit 1'), findsOneWidget);
    await tester.tap(find.text('For 2'));
    await tester.pump(const Duration(seconds: 1));
    expect(handler.played, contains('For 2'));

    channel.feed = ExtensionHomeFeed(forYou: _songs('Other', 4));
    await tester.tap(find.text('Refresh suggestions'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('For 1'), findsNothing);
    expect(find.text('Other 1'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 5));
  });

  for (final material in [false, true]) {
    testWidgets('a song that is on the phone already is not offered as a '
        'download, material: $material', (tester) async {
      await pump(
        tester,
        material: material,
        library: [
          Track(
            uri: '/music/one.flac',
            fileName: 'one.flac',
            folder: '/music',
            title: 'for 1',
            artist: 'Artist of For 1',
            dateAdded: DateTime(2026),
            dateModified: DateTime(2026),
          ),
        ],
      );
      Finder button(String song, String name) => material
          ? find.descendant(
              of: find.ancestor(
                of: find.text(song),
                matching: find.byWidgetPredicate(
                  (widget) => widget is FeedLeadSong || widget is FeedSongRow,
                ),
              ),
              matching: find.byTooltip(name),
            )
          : find.byTooltip(name == 'Download' ? 'Download $song' : name);
      expect(button('For 1', 'Download'), findsNothing);
      // The Material look offers to play it instead.
      expect(button('For 1', material ? 'Play' : 'Downloaded'), findsOneWidget);
      expect(button('For 2', 'Download'), findsOneWidget);
    });
  }

  testWidgets('offline it says so, and tries again', (tester) async {
    final feed = channel.feed;
    channel.feed = const ExtensionHomeFeed();
    await pump(tester);
    expect(find.text('No recommendations right now'), findsOneWidget);

    channel.feed = feed;
    await tester.tap(find.text('Try again'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('For 1'), findsOneWidget);
  });

  testWidgets('the cards stand side by side where there is room', (
    tester,
  ) async {
    await pump(tester, size: const Size(900, 700));

    expect(
      tester.getTopLeft(find.text('Trending now')).dy,
      tester.getTopLeft(find.text('Based on what you play')).dy,
    );
  });

  for (final brightness in Brightness.values) {
    testWidgets('fits a small ${brightness.name} screen with large text', (
      tester,
    ) async {
      await pump(
        tester,
        size: const Size(320, 568),
        textScale: 2,
        brightness: brightness,
      );
      expect(tester.takeException(), isNull);
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -2000));
      await tester.pump(const Duration(seconds: 1));
      expect(tester.takeException(), isNull);
    });
  }
}
