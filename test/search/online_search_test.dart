import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/app/providers.dart';
import 'package:noctune/core/theme/noc_palette.dart';
import 'package:noctune/core/theme/noc_theme.dart';
import 'package:noctune/data/models/playlist.dart';
import 'package:noctune/data/models/track.dart';
import 'package:noctune/data/repositories/library_repository.dart';
import 'package:noctune/features/extensions/extension_channel.dart';
import 'package:noctune/features/extensions/extension_controller.dart';
import 'package:noctune/features/extensions/extension_models.dart';
import 'package:noctune/features/home/taste_artists_shelf.dart';
import 'package:noctune/features/playback/noc_audio_handler.dart';
import 'package:noctune/features/search/online_results.dart';
import 'package:noctune/features/search/link_results.dart';
import 'package:noctune/features/search/search_screen.dart';
import 'package:noctune/third_party/mornye/search_rows.dart';
import 'package:noctune/third_party/mornye/search_sort.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Answers searches, albums and artists from what it is given.
class _Source extends ExtensionChannel {
  _Source(
    this.results, {
    this.album,
    this.artist,
    this.playlist,
    this.related = const [],
    this.installed = const [_deezer, _youtube],
  });

  final List<ExtensionTrackResult> results;
  final ExtensionAlbumDetails? album;
  final ExtensionArtistDetails? artist;
  final ExtensionAlbumDetails? playlist;
  final List<ExtensionTrackResult> related;
  final List<InstalledExtension> installed;

  /// Thrown by the next search.
  Object? failure;
  final asked = <String>[];

  /// Holds the next song back until it completes.
  Completer<void>? loading;

  @override
  Future<String?> resolveStream(
    ExtensionTrackResult track, {
    required String musicDir,
  }) async {
    await loading?.future;
    return 'http://127.0.0.1/${track.id}';
  }

  @override
  bool get isSupported => true;

  @override
  Future<List<InstalledExtension>> init({required String musicDir}) async =>
      installed;

  @override
  Future<List<InstalledExtension>> list() async => installed;

  @override
  Future<List<ExtensionTrackResult>> search(
    String query, {
    int limit = 20,
    String? filter,
    String? providerId,
  }) async {
    asked.add('$providerId:$query');
    if (failure case final failure?) throw failure;
    return results;
  }

  final opened = <String>[];

  /// What is behind any link.
  OpenedLink? link;

  @override
  Future<OpenedLink?> openLink(String url) async {
    opened.add(url);
    if (failure case final failure?) throw failure;
    return link;
  }

  @override
  Future<ExtensionAlbumDetails?> getAlbum({
    required String providerId,
    required String albumId,
  }) async => album;

  @override
  Future<ExtensionAlbumDetails?> getPlaylist({
    required String providerId,
    required String playlistId,
  }) async => playlist;

  final seeds = <Object?>[];

  @override
  Future<List<ExtensionTrackResult>> relatedTracks(
    String providerId,
    List<Map<String, Object?>> seeds, {
    int limit = 25,
  }) async {
    this.seeds.addAll([for (final seed in seeds) seed['name']]);
    return related;
  }

  @override
  Future<ExtensionArtistDetails?> getArtist({
    required String providerId,
    required String artistId,
  }) async => artist;
}

const _deezer = InstalledExtension(
  id: 'deezer',
  name: 'deezer',
  displayName: 'Deezer',
  version: '1.0.0',
  hasCustomSearch: true,
);
const _youtube = InstalledExtension(
  id: 'ytmusic-spotiflac',
  name: 'ytmusic-spotiflac',
  displayName: 'YouTube Music',
  version: '1.0.0',
  hasCustomSearch: true,
);

class _Library extends Fake implements LibraryRepository {}

class _FakeHandler extends Fake implements NocAudioHandler {
  int _asked = 0;

  @override
  int ask() => ++_asked;

  @override
  bool isLatest(int ask) => ask == _asked;

  final calls = <String>[];

  @override
  Future<void> playTracks(List<Track> tracks, {int initialIndex = 0}) async =>
      calls.add(
        'play ${[for (final track in tracks) track.title].join(', ')} '
        'from $initialIndex',
      );

  @override
  Future<void> pause() async => calls.add('pause');

  @override
  Future<void> play() async => calls.add('resume');

  @override
  Future<void> playNext(Track track) async => calls.add('next ${track.title}');

  @override
  Future<void> addQueueItem(MediaItem mediaItem) async =>
      calls.add('queue ${mediaItem.title}');
}

ExtensionTrackResult _online(
  String title, {
  String type = 'track',
  String artist = 'Aurora',
  int seconds = 180,
  String date = '',
  Map<String, Object?> raw = const {},
}) => ExtensionTrackResult(
  id: 'id-$title',
  title: title,
  artist: artist,
  album: 'Night Sky',
  duration: Duration(seconds: seconds),
  releaseDate: date,
  providerId: 'ytmusic-spotiflac',
  providerName: 'YouTube Music',
  itemType: type,
  raw: raw,
);

Track _local(int id, String title) => Track(
  id: id,
  uri: '/music/$title.flac',
  fileName: '$title.flac',
  folder: '/music',
  title: title,
  artist: 'Aurora',
  duration: const Duration(minutes: 3),
  dateAdded: DateTime(2026),
  dateModified: DateTime(2026),
);

void main() {
  Future<_FakeHandler> pump(
    WidgetTester tester,
    _Source source, {
    List<Track> library = const [],
    ExtensionHomeFeed feed = const ExtensionHomeFeed(),
    MediaItem? playing,
    Map<String, Object> preferences = const {},
    List<Playlist> playlists = const [],
  }) async {
    SharedPreferences.setMockInitialValues(preferences);
    final prefs = await SharedPreferences.getInstance();
    final handler = _FakeHandler();
    tester.view
      ..physicalSize = const Size(400, 1000)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          audioHandlerProvider.overrideWithValue(handler),
          libraryRepositoryProvider.overrideWithValue(_Library()),
          extensionChannelProvider.overrideWithValue(source),
          homeDiscoveryFeedProvider.overrideWith((ref) => feed),
          currentMediaItemProvider.overrideWith((ref) => Stream.value(playing)),
          playbackStateProvider.overrideWith(
            (ref) => Stream.value(PlaybackState(playing: playing != null)),
          ),
          allTracksProvider.overrideWith((ref) => library),
          playlistsProvider.overrideWith((ref) => playlists),
          searchResultsProvider.overrideWith(
            (ref, query) => [
              for (final track in library)
                if (track.title.toLowerCase().contains(query)) track,
            ],
          ),
        ],
        child: MaterialApp(
          theme: buildNocTheme(Brightness.dark, NocAccent.red),
          home: Scaffold(body: SearchScreen(onOpenSettings: () {})),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return handler;
  }

  Future<void> search(WidgetTester tester, String words) async {
    await tester.enterText(find.byType(TextField), words);
    await tester.pumpAndSettle();
  }

  testWidgets('asks YouTube Music until another source is chosen', (
    tester,
  ) async {
    final source = _Source([_online('Moon')]);
    await pump(tester, source);

    await search(tester, 'moon');
    expect(source.asked.toSet(), {'ytmusic-spotiflac:moon'});

    await tester.tap(find.byKey(const ValueKey('search-provider-dropdown')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('search-source-deezer')));
    await tester.pumpAndSettle();
    expect(source.asked.last, 'deezer:moon');
  });

  testWidgets('searching the library alone asks nothing online', (
    tester,
  ) async {
    final source = _Source([_online('Moon')]);
    await pump(
      tester,
      source,
      library: [_local(1, 'Moonlight')],
      preferences: {kSelectedSearchProviderPrefKey: kSearchLibraryOnly},
    );

    await search(tester, 'moon');

    expect(find.text('Moonlight'), findsOneWidget);
    expect(find.text('Moon'), findsNothing);
    expect(source.asked, isEmpty);
  });

  testWidgets('lists the library first, then artists, albums and songs', (
    tester,
  ) async {
    await pump(
      tester,
      _Source([
        _online('Moon'),
        _online('Moon Album', type: 'album'),
        _online('Moon Artist', type: 'artist'),
      ]),
      library: [_local(1, 'Moonlight')],
    );
    await search(tester, 'moon');

    final tops = [
      for (final title in ['Moonlight', 'Moon Artist', 'Moon Album', 'Moon'])
        tester.getTopLeft(find.text(title)).dy,
    ];
    expect(tops, [...tops]..sort());
  });

  testWidgets('a long list from the library starts short', (tester) async {
    await pump(
      tester,
      _Source([_online('Moon')]),
      library: [for (var i = 1; i <= 8; i++) _local(i, 'Moonlight $i')],
    );
    await search(tester, 'moon');
    expect(find.text('Moonlight 5'), findsOneWidget);
    expect(find.text('Moonlight 6'), findsNothing);
    expect(find.text('Moon'), findsOneWidget);

    await tester.tap(find.text('Show all 8'));
    await tester.pumpAndSettle();
    expect(find.text('Moonlight 8'), findsOneWidget);
  });

  testWidgets('a tap plays the song with the rest after it, in the order '
      'shown', (tester) async {
    final handler = await pump(
      tester,
      _Source([_online('Moon'), _online('Comet'), _online('Sun')]),
    );
    await search(tester, 'aurora');

    await tester.tap(find.text('Sort'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Title (A–Z)'));
    // The sheet stays until the tick has been seen.
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Moon'));
    await tester.pumpAndSettle();

    expect(handler.calls, ['play Comet, Moon, Sun from 1']);
  });

  testWidgets('a song still starts when its row is gone before it has loaded', (
    tester,
  ) async {
    final source = _Source([_online('Moon')])..loading = Completer();
    final handler = await pump(tester, source);
    await search(tester, 'moon');
    await tester.tap(find.text('Moon'));
    await tester.pumpAndSettle();
    expect(handler.calls, isEmpty);

    await tester.tap(find.byTooltip('Clear search'));
    await tester.pumpAndSettle();
    expect(find.byType(OnlineSongRow), findsNothing);
    source.loading!.complete();
    await tester.pumpAndSettle();

    expect(handler.calls, ['play Moon from 0']);
  });

  testWidgets('a slow song does not replace one picked after it', (
    tester,
  ) async {
    final slow = Completer<void>();
    final source = _Source([_online('Moon'), _online('Sun')])..loading = slow;
    final handler = await pump(tester, source);
    await search(tester, 'o');
    await tester.tap(find.text('Moon'));
    await tester.pumpAndSettle();

    source.loading = null;
    await tester.tap(find.text('Sun'));
    await tester.pumpAndSettle();
    slow.complete();
    await tester.pumpAndSettle();

    expect(handler.calls, ['play Moon, Sun from 1']);
  });

  testWidgets('a tap on the song that plays pauses it', (tester) async {
    final handler = await pump(
      tester,
      _Source([_online('Moon')]),
      playing: const MediaItem(id: 'x', title: 'Moon', artist: 'Aurora'),
    );
    await search(tester, 'moon');

    await tester.tap(
      find.descendant(
        of: find.byType(OnlineSongRow),
        matching: find.text('Moon'),
      ),
    );
    await tester.pumpAndSettle();

    expect(handler.calls, ['pause']);
  });

  testWidgets('the menu queues a song without playing it', (tester) async {
    final handler = await pump(tester, _Source([_online('Moon')]));
    await search(tester, 'moon');

    await tester.tap(find.byTooltip('More for Moon'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Play next'));
    await tester.pumpAndSettle();
    expect(find.text('Playing next: Moon'), findsOneWidget);

    await tester.longPress(find.text('Moon').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add to queue'));
    await tester.pumpAndSettle();

    expect(handler.calls, ['next Moon', 'queue Moon']);
  });

  testWidgets('a song the library has gets the menu of the library', (
    tester,
  ) async {
    await pump(
      tester,
      _Source([_online('Moon')]),
      library: [_local(1, 'Moon')],
    );
    await search(tester, 'aurora');

    expect(find.byTooltip('Download Moon'), findsNothing);
    await tester.tap(find.byTooltip('More for Moon').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('playlist'), findsWidgets);
  });

  testWidgets('a search that fails says so and can be tried again', (
    tester,
  ) async {
    final source = _Source([_online('Moon')])..failure = 'No connection';
    await pump(tester, source);
    await search(tester, 'moon');
    // Riverpod tries a few more times by itself.
    await tester.pump(const Duration(minutes: 2));
    await tester.pumpAndSettle();
    expect(find.text('Search unavailable'), findsOneWidget);

    source.failure = null;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('Search unavailable'), findsNothing);
    expect(find.text('Moon'), findsOneWidget);
  });

  testWidgets('music to start from makes way for recent searches, which can '
      'be removed one by one', (tester) async {
    final handler = await pump(
      tester,
      _Source(const []),
      feed: ExtensionHomeFeed(
        forYou: [for (var i = 1; i <= 7; i++) _online('Pick $i')],
        // The first is in the shelf above already.
        trending: [_online('Pick 1'), _online('Hit')],
      ),
      preferences: {
        'search_history': ['moon', 'sun'],
      },
    );
    expect(find.text('Quick picks'), findsOneWidget);
    expect(find.text('Trending now'), findsOneWidget);
    expect(find.text('Pick 1'), findsOneWidget);
    expect(find.text('Recent searches'), findsNothing);

    await tester.tap(find.text('Pick 2'));
    await tester.pumpAndSettle();
    expect(handler.calls.single, endsWith('from 1'));

    await tester.drag(find.byType(MornyeQuickPicks), const Offset(-350, 0));
    await tester.pumpAndSettle();
    expect(find.text('Pick 7'), findsOneWidget);

    await tester.tap(find.byType(TextField));
    await tester.pumpAndSettle();
    expect(find.text('Quick picks'), findsNothing);
    await tester.tap(find.byIcon(CupertinoIcons.xmark).first);
    await tester.pumpAndSettle();
    expect(find.text('moon'), findsNothing);
    expect(find.text('sun'), findsOneWidget);

    // Beside the rows.
    await tester.tapAt(const Offset(200, 900));
    await tester.pumpAndSettle();
    expect(find.text('Quick picks'), findsOneWidget);
  });

  testWidgets('an album opens on its own page and plays from there', (
    tester,
  ) async {
    final handler = await pump(
      tester,
      _Source(
        [_online('Moon Album', type: 'album')],
        album: ExtensionAlbumDetails(
          id: 'a',
          name: 'Moon Album',
          artist: 'Aurora',
          tracks: [_online('One'), _online('Two')],
        ),
      ),
    );
    await search(tester, 'moon');
    await tester.tap(find.text('Moon Album'));
    await tester.pumpAndSettle();

    expect(find.byType(OnlineAlbumPage), findsOneWidget);
    expect(find.textContaining('2 songs ·'), findsOneWidget);
    await tester.tap(find.text('Play'));
    await tester.tap(find.text('Two'));
    await tester.pumpAndSettle();
    expect(handler.calls, ['play One, Two from 0', 'play One, Two from 1']);
    expect(find.byTooltip('Download album'), findsOneWidget);
  });

  testWidgets('a playlist opens on its own page, with songs like its own', (
    tester,
  ) async {
    final source = _Source(
      [_online('Moon List', type: 'playlist')],
      playlist: ExtensionAlbumDetails(
        id: 'p',
        name: 'Moon List',
        artist: 'The source',
        tracks: [_online('One'), _online('Two')],
      ),
      related: [_online('Two'), _online('Like them')],
      installed: const [
        InstalledExtension(
          id: 'ytmusic-spotiflac',
          name: 'ytmusic-spotiflac',
          displayName: 'YouTube Music',
          version: '1.0.0',
          hasCustomSearch: true,
          hasRelatedTracks: true,
        ),
      ],
    );
    final handler = await pump(tester, source);
    await search(tester, 'moon');
    expect(find.text('Playlist · Aurora · YouTube Music'), findsOneWidget);
    await tester.tap(find.text('Moon List'));
    await tester.pumpAndSettle();

    expect(find.text('2 songs · 6 min · YouTube Music'), findsOneWidget);
    expect(find.text('Download'), findsOneWidget);
    expect(find.byTooltip('Share'), findsOneWidget);
    await tester.tap(find.byTooltip('Play'));
    await tester.tap(find.text('Two'));
    expect(handler.calls, ['play One, Two from 0', 'play One, Two from 1']);

    await tester.drag(find.text('Two'), const Offset(0, -500));
    await tester.pumpAndSettle();
    expect(find.text('2 songs, 6 minutes'), findsOneWidget);
    expect(find.text('Based on the songs above'), findsOneWidget);
    expect(find.text('Like them'), findsOneWidget);
    expect(find.text('Two'), findsOneWidget);
    expect(source.seeds, ['One', 'Two']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an artist opens with their songs and albums', (tester) async {
    await pump(
      tester,
      _Source(
        [_online('Aurora', type: 'artist')],
        artist: ExtensionArtistDetails(
          id: 'a',
          name: 'Aurora',
          topTracks: [_online('One')],
          albums: [_online('Moon Album', type: 'album')],
        ),
      ),
    );
    await search(tester, 'aurora');
    await tester.tap(
      find.descendant(
        of: find.byType(OnlineCollectionRow),
        matching: find.text('Aurora'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(OnlineArtistPage), findsOneWidget);
    expect(find.text('Top songs'), findsOneWidget);
    await tester.tap(find.text('Moon Album'));
    await tester.pumpAndSettle();
    // The source has no such album.
    expect(find.text("Couldn't load this album"), findsOneWidget);
  });

  group('a pasted link', () {
    void clipboard(WidgetTester tester, String? text) =>
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async => call.method == 'Clipboard.getData' && text != null
              ? {'text': text}
              : null,
        );

    testWidgets('is opened, played from, and not kept as a search', (
      tester,
    ) async {
      final source = _Source([])
        ..link = OpenedLink(
          name: 'Evening mix',
          tracks: [_online('Moon'), _online('Tide')],
        );
      final handler = await pump(tester, source);
      clipboard(
        tester,
        'Listen to this: https://music.example/p/1\nSent by me',
      );

      await tester.tap(find.byTooltip('Paste'));
      await tester.pumpAndSettle();

      expect(source.opened, ['https://music.example/p/1']);
      expect(source.asked, isEmpty);
      expect(find.text('Evening mix'), findsOneWidget);
      expect(find.byKey(const ValueKey('search-category-songs')), findsNothing);
      await tester.tap(find.text('Tide'));
      await tester.pumpAndSettle();
      expect(handler.calls, ['play Moon, Tide from 1']);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getStringList('search_history'), isNull);
    });

    testWidgets('that no extension knows says so', (tester) async {
      final source = _Source([]);
      await pump(tester, source);
      await search(tester, 'https://music.example/p/1');
      expect(find.text('Nothing found'), findsOneWidget);

      source.failure = Exception('no');
      await search(tester, 'https://music.example/p/2');
      expect(find.text("Couldn't open the link"), findsOneWidget);
      expect(source.opened, hasLength(2));
    });

    testWidgets('stays unopened while only the library is searched', (
      tester,
    ) async {
      final source = _Source([]);
      await pump(
        tester,
        source,
        preferences: {kSelectedSearchProviderPrefKey: kSearchLibraryOnly},
      );
      await search(tester, 'https://music.example/p/1');
      expect(source.opened, isEmpty);
      expect(find.text('Links open online'), findsOneWidget);
    });

    testWidgets('with nothing to paste it says so', (tester) async {
      await pump(tester, _Source([]));
      clipboard(tester, null);
      await tester.tap(find.byTooltip('Paste'));
      await tester.pump();
      expect(find.text('Nothing to paste'), findsOneWidget);
      await tester.pumpAndSettle(const Duration(seconds: 1));
    });

    test('is told from words', () {
      expect(linkOf(' https://a.b/c '), 'https://a.b/c');
      expect(linkOf('spotify:track:1x'), 'spotify:track:1x');
      expect(linkOf('http is a protocol'), isNull);
      expect(linkOf('https://a.b/c and more'), isNull);
      expect(searchFromClipboard('Moon Aurora\nmore'), 'Moon Aurora');
    });
  });

  testWidgets("finds the library's playlists, without asking online for them", (
    tester,
  ) async {
    final source = _Source([_online('Moon')]);
    await pump(
      tester,
      source,
      playlists: [
        Playlist(
          id: 1,
          name: 'Moonlit walks',
          createdAt: DateTime(2026),
          trackCount: 3,
        ),
        Playlist(id: 2, name: 'Gym', createdAt: DateTime(2026), trackCount: 9),
      ],
    );
    await search(tester, 'moon');
    expect(find.text('Moonlit walks'), findsOneWidget);
    expect(find.text('Playlist · 3 songs'), findsOneWidget);
    expect(find.text('Gym'), findsNothing);

    source.asked.clear();
    final chip = find.byKey(const ValueKey('search-category-playlists'));
    await tester.ensureVisible(chip);
    await tester.tap(chip);
    await tester.pumpAndSettle();
    expect(find.text('Moonlit walks'), findsOneWidget);
    expect(find.text('Moon'), findsNothing);
    expect(source.asked, isEmpty);

    await search(tester, 'zzz');
    expect(find.text('None of your playlists matches "zzz".'), findsOneWidget);
  });

  test('sorting keeps what has no date last, either way', () {
    final items = [
      _online('Old', date: '1999', seconds: 30),
      _online('None', seconds: 20),
      _online('New', date: '2020-01-02', seconds: 10),
    ];
    List<String> by(SearchSort sort) => [
      for (final item in sort.apply(
        items,
        title: (item) => item.title,
        artist: (item) => item.artist,
        duration: (item) => item.duration,
        date: (item) => item.releaseDate,
      ))
        item.title,
    ];

    expect(by(SearchSort.dateAsc), ['Old', 'New', 'None']);
    expect(by(SearchSort.dateDesc), ['New', 'Old', 'None']);
    expect(by(SearchSort.durationAsc), ['New', 'None', 'Old']);
    expect(by(SearchSort.defaultOrder), ['Old', 'None', 'New']);
  });
}
