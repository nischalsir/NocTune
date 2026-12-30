import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/app/providers.dart';
import 'package:noctune/core/theme/noc_palette.dart';
import 'package:noctune/core/theme/noc_theme.dart';
import 'package:noctune/data/db/app_database.dart';
import 'package:noctune/data/models/track.dart';
import 'package:noctune/data/repositories/library_repository.dart';
import 'package:noctune/features/extensions/extension_channel.dart';
import 'package:noctune/features/extensions/extension_controller.dart';
import 'package:noctune/features/extensions/extension_models.dart';
import 'package:noctune/features/extensions/extensions_screen.dart';
import 'package:noctune/features/lyrics/lyrics_source.dart';
import 'package:noctune/features/playback/noc_audio_handler.dart';
import 'package:noctune/features/search/search_screen.dart';
import 'package:noctune/third_party/mornye/switch.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _FakeExtensionChannel extends ExtensionChannel {
  _FakeExtensionChannel({
    List<InstalledExtension>? initial,
    this.searchResults = const [],
    this.lyricsText,
  }) : _installed = List<InstalledExtension>.of(initial ?? const []);

  List<InstalledExtension> _installed;
  final List<ExtensionTrackResult> searchResults;
  final String? lyricsText;
  final List<String> downloadedTitles = [];

  /// Thrown by the next downloads.
  Object? refusal;

  @override
  bool get isSupported => true;

  @override
  Future<List<InstalledExtension>> init({required String musicDir}) async =>
      List.unmodifiable(_installed);

  @override
  Future<List<InstalledExtension>> list() async =>
      List.unmodifiable(_installed);

  @override
  Future<List<InstalledExtension>> installFile(String path) async {
    _installed = [
      ..._installed,
      const InstalledExtension(
        id: 'mornye-lossless',
        name: 'mornye-lossless',
        displayName: 'Mornye Lossless',
        version: '1.2.0',
        hasMetadataProvider: true,
        hasDownloadProvider: true,
        hasLyricsProvider: true,
      ),
    ];
    return List.unmodifiable(_installed);
  }

  @override
  Future<List<InstalledExtension>> setEnabled(String id, bool enabled) async {
    _installed = [
      for (final ext in _installed)
        if (ext.id == id)
          InstalledExtension(
            id: ext.id,
            name: ext.name,
            displayName: ext.displayName,
            version: ext.version,
            description: ext.description,
            enabled: enabled,
            hasMetadataProvider: ext.hasMetadataProvider,
            hasDownloadProvider: ext.hasDownloadProvider,
            hasLyricsProvider: ext.hasLyricsProvider,
            hasCustomSearch: ext.hasCustomSearch,
            hasUrlHandler: ext.hasUrlHandler,
          )
        else
          ext,
    ];
    return List.unmodifiable(_installed);
  }

  @override
  Future<List<InstalledExtension>> remove(String id) async {
    _installed = [
      for (final ext in _installed)
        if (ext.id != id) ext,
    ];
    return List.unmodifiable(_installed);
  }

  @override
  Future<List<ExtensionTrackResult>> search(
    String query, {
    int limit = 20,
    String? filter,
    String? providerId,
  }) async {
    return [
      for (final item in searchResults)
        if ((providerId == null ||
                providerId == 'all' ||
                item.providerId == providerId) &&
            (filter == null ||
                filter == 'all' ||
                (filter == 'tracks' && item.isTrack) ||
                (filter == 'albums' && item.isAlbum) ||
                (filter == 'artists' && item.isArtist)) &&
            (item.title.toLowerCase().contains(query.toLowerCase()) ||
                item.artist.toLowerCase().contains(query.toLowerCase())))
          item,
    ];
  }

  @override
  Future<String?> download(
    ExtensionTrackResult track, {
    required String musicDir,
    String? providerId,
    String? quality,
  }) async {
    final effectiveProvider = providerId ?? track.providerId;
    if (refusal case final refusal?) {
      // Asking the service takes a while.
      await Future<void>.delayed(const Duration(seconds: 1));
      throw refusal;
    }
    downloadedTitles.add(
      '$effectiveProvider:${track.title}:${quality ?? 'default'}',
    );
    return '$musicDir/Extensions/${track.title}.flac';
  }

  @override
  Future<String?> resolveStream(
    ExtensionTrackResult track, {
    required String musicDir,
  }) async {
    return 'http://127.0.0.1:43210/ytstream/${track.id}';
  }

  @override
  Future<String?> fetchLyrics({
    required String title,
    required String artist,
    required String album,
    required Duration duration,
  }) async {
    return lyricsText;
  }
}

class _FakeHandler extends Fake implements NocAudioHandler {
  int _asked = 0;

  @override
  int ask() => ++_asked;

  @override
  bool isLatest(int ask) => ask == _asked;

  final played = <String>[];
  List<Track> lastQueuedTracks = const [];
  int currentIndex = 0;

  @override
  Future<void> playTracks(List<Track> tracks, {int initialIndex = 0}) async {
    lastQueuedTracks = tracks;
    currentIndex = initialIndex;
    played.add(tracks[initialIndex].title);
  }

  @override
  Future<void> skipToNext() async {
    if (lastQueuedTracks.isEmpty) return;
    currentIndex = (currentIndex + 1) % lastQueuedTracks.length;
    played.add(lastQueuedTracks[currentIndex].title);
  }
}

Track _track(int id, String title) => Track(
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
  setUpAll(sqfliteFfiInit);

  testWidgets(
    'Search lists extension results below library matches and downloads on tap',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final preferences = await SharedPreferences.getInstance();
      final channel = _FakeExtensionChannel(
        initial: const [
          InstalledExtension(
            id: 'qobuz-ext',
            name: 'qobuz-ext',
            displayName: 'Qobuz Lossless',
            version: '1.0.0',
            hasMetadataProvider: true,
            hasDownloadProvider: true,
          ),
        ],
        searchResults: const [
          ExtensionTrackResult(
            id: 'ext-1',
            title: 'Starlight FLAC',
            artist: 'Muse',
            album: 'Black Holes',
            duration: Duration(minutes: 4),
            providerId: 'qobuz-ext',
            providerName: 'Qobuz Lossless',
          ),
          ExtensionTrackResult(
            id: 'ext-2',
            title: 'Starlight Acoustic',
            artist: 'Muse',
            album: 'Black Holes',
            duration: Duration(minutes: 4),
            providerId: 'qobuz-ext',
            providerName: 'Qobuz Lossless',
          ),
        ],
      );
      final library = [_track(1, 'Starlight Local')];
      final fakeHandler = _FakeHandler();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(preferences),
            audioHandlerProvider.overrideWithValue(fakeHandler),
            extensionChannelProvider.overrideWithValue(channel),
            currentMediaItemProvider.overrideWith((ref) => Stream.value(null)),
            allTracksProvider.overrideWith((ref) => library),
            searchResultsProvider.overrideWith(
              (ref, query) => [
                for (final t in library)
                  if (t.title.toLowerCase().contains(query.toLowerCase())) t,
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

      await tester.enterText(find.byType(TextField), 'starlight');
      await tester.pumpAndSettle();

      expect(find.text('In your library'), findsOneWidget);
      expect(find.text('Starlight Local'), findsOneWidget);
      // Beside the category of that name.
      expect(find.text('Songs'), findsNWidgets(2));
      expect(find.text('Starlight FLAC'), findsOneWidget);
      expect(find.text('Starlight Acoustic'), findsOneWidget);
      expect(find.byTooltip('Download Starlight FLAC'), findsOneWidget);

      // Tapping a song queues all online search results so Next advances to the next track.
      await tester.tap(find.text('Starlight FLAC'));
      await tester.pumpAndSettle();
      expect(fakeHandler.lastQueuedTracks.map((t) => t.title), [
        'Starlight FLAC',
        'Starlight Acoustic',
      ]);
      await fakeHandler.skipToNext();
      expect(fakeHandler.played, ['Starlight FLAC', 'Starlight Acoustic']);

      await tester.tap(find.byTooltip('Download Starlight FLAC'));
      await tester.pumpAndSettle();

      // Format & quality picker sheet appears for the selected provider without provider switching in the middle.
      expect(find.text('Download from'), findsNothing);
      expect(find.text('Select format & quality'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('picker-quality-LOSSLESS')));
      await tester.pumpAndSettle();

      expect(
        channel.downloadedTitles,
        ['qobuz-ext:Starlight FLAC:LOSSLESS'],
      );
      // After the message that it has started.
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(
        find.text('Downloaded "Starlight FLAC" to library.'),
        findsOneWidget,
      );

      // Open the Download queue page from Search and verify the completed track is listed.
      await tester.tap(find.byTooltip('Download queue'));
      await tester.pumpAndSettle();

      expect(find.text('Download queue'), findsOneWidget);
      expect(find.text('Completed (1)'), findsOneWidget);
      expect(find.text('Starlight FLAC'), findsOneWidget);

      await tester.tap(find.byTooltip('Clear finished'));
      await tester.pumpAndSettle();
      expect(find.text('No downloads in queue'), findsOneWidget);
    },
  );

  testWidgets('ExtensionsScreen shows installed extensions and toggles them', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    final channel = _FakeExtensionChannel(
      initial: const [
        InstalledExtension(
          id: 'tidal-ext',
          name: 'tidal-ext',
          displayName: 'Tidal HiRes',
          version: '2.1.0',
          description: 'Lossless FLAC downloads',
          hasMetadataProvider: true,
          hasDownloadProvider: true,
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(preferences),
          extensionChannelProvider.overrideWithValue(channel),
        ],
        child: MaterialApp(
          theme: buildNocTheme(Brightness.dark, NocAccent.red),
          home: const ExtensionsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Tidal HiRes'), findsOneWidget);
    expect(find.text('v2.1.0'), findsOneWidget);

    await tester.tap(find.byType(MornyeSwitch));
    await tester.pumpAndSettle();

    final container = ProviderScope.containerOf(
      tester.element(find.byType(ExtensionsScreen)),
    );
    expect(
      container.read(extensionControllerProvider).extensions.single.enabled,
      isFalse,
    );
    debugDefaultTargetPlatformOverride = null;
  });

  test(
    'loadLyrics falls back to an enabled lyrics extension and caches the LRC',
    () async {
      final db = await AppDatabase.open(
        path: inMemoryDatabasePath,
        factory: databaseFactoryFfi,
      );
      addTearDown(db.close);
      final repository = LibraryRepository(db);
      await repository.upsertTracks([_track(1, 'Runaway')]);
      final track = (await repository.tracks()).single;
      final channel = _FakeExtensionChannel(
        lyricsText: '[00:01.00] First line\n[00:05.00] Second line',
      );

      final loaded = await loadLyrics(
        track,
        repository,
        extensionChannel: channel,
      );

      expect(loaded, isNotNull);
      expect(loaded!.lyrics.lines, hasLength(2));
      expect(loaded.lyrics.lines.first.text, 'First line');
      // Cached into importedLyrics so future plays work offline.
      expect(
        await repository.importedLyrics(track.id),
        contains('First line'),
      );
    },
  );

  testWidgets(
    'Search filters by All, Songs, Albums, Artists and switches extension source',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final preferences = await SharedPreferences.getInstance();
      final channel = _FakeExtensionChannel(
        initial: const [
          InstalledExtension(
            id: 'deezer',
            name: 'deezer',
            displayName: 'Deezer',
            version: '1.3.7',
            hasMetadataProvider: true,
            hasDownloadProvider: true,
            hasCustomSearch: true,
          ),
          InstalledExtension(
            id: 'jiosaavn',
            name: 'jiosaavn',
            displayName: 'JioSaavn',
            version: '1.0.8',
            hasMetadataProvider: true,
            hasDownloadProvider: true,
            hasCustomSearch: true,
          ),
        ],
        searchResults: const [
          ExtensionTrackResult(
            id: 'dz-track-1',
            title: 'Midnight Song',
            artist: 'Aurora',
            providerId: 'deezer',
            providerName: 'Deezer',
            itemType: 'track',
          ),
          ExtensionTrackResult(
            id: 'dz-album-1',
            title: 'Midnight Album',
            artist: 'Aurora',
            providerId: 'deezer',
            providerName: 'Deezer',
            itemType: 'album',
          ),
          ExtensionTrackResult(
            id: 'dz-artist-1',
            title: 'Midnight Artist',
            artist: 'Aurora',
            providerId: 'deezer',
            providerName: 'Deezer',
            itemType: 'artist',
          ),
          ExtensionTrackResult(
            id: 'js-track-1',
            title: 'Midnight Saavn',
            artist: 'Aurora',
            providerId: 'jiosaavn',
            providerName: 'JioSaavn',
            itemType: 'track',
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(preferences),
            audioHandlerProvider.overrideWithValue(_FakeHandler()),
            extensionChannelProvider.overrideWithValue(channel),
            currentMediaItemProvider.overrideWith((ref) => Stream.value(null)),
            allTracksProvider.overrideWith((ref) => const <Track>[]),
            searchResultsProvider.overrideWith(
              (ref, query) => const <Track>[],
            ),
          ],
          child: MaterialApp(
            theme: buildNocTheme(Brightness.dark, NocAccent.red),
            home: Scaffold(body: SearchScreen(onOpenSettings: () {})),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // The categories belong to a search, and come with it.
      expect(find.byKey(const ValueKey('search-category-all')), findsNothing);
      await tester.enterText(find.byType(TextField), 'midnight');
      await tester.pumpAndSettle();

      // Category chips All, Songs, Albums, Artists and search icon dropdown are shown.
      expect(find.byKey(const ValueKey('search-category-all')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('search-category-songs')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('search-category-albums')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('search-category-artists')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('search-provider-dropdown')),
        findsOneWidget,
      );

      // Default source is Deezer (first active extension); All shows song, album, artist.
      expect(find.text('Midnight Song'), findsOneWidget);
      expect(find.text('Midnight Album'), findsOneWidget);
      expect(find.text('Midnight Artist'), findsOneWidget);
      expect(find.text('Midnight Saavn'), findsNothing);

      // Filter to Albums only.
      await tester.tap(find.byKey(const ValueKey('search-category-albums')));
      await tester.pumpAndSettle();
      expect(find.text('Midnight Album'), findsOneWidget);
      expect(find.text('Midnight Song'), findsNothing);

      // Switch back to Songs and switch extension to JioSaavn via the search icon dropdown.
      await tester.tap(find.byKey(const ValueKey('search-category-songs')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('search-provider-dropdown')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('search-source-jiosaavn')));
      await tester.pumpAndSettle();
      expect(find.text('Midnight Saavn'), findsOneWidget);
      expect(find.text('Midnight Song'), findsNothing);

      // Selected search provider is persisted in SharedPreferences.
      expect(
        preferences.getString(kSelectedSearchProviderPrefKey),
        'jiosaavn',
      );

      // Tap Download on Midnight Saavn: the Download Extension Selector opens
      // showing all enabled download extensions with their icons and versions,
      // allowing the user to select Deezer (or any compatible extension) to
      // handle the actual download independently of the search provider.
      await tester.tap(find.byTooltip('Download Midnight Saavn'));
      await tester.pumpAndSettle();
      expect(find.text('Download extension'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('picker-provider-jiosaavn')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('picker-provider-deezer')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('picker-provider-deezer')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('picker-quality-LOSSLESS')));
      await tester.pumpAndSettle();
      expect(
        channel.downloadedTitles,
        ['deezer:Midnight Saavn:LOSSLESS'],
      );

      // Rebuild a fresh SearchScreen with the same SharedPreferences to simulate
      // closing and reopening the app: JioSaavn remains selected and active.
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(preferences),
            audioHandlerProvider.overrideWithValue(_FakeHandler()),
            extensionChannelProvider.overrideWithValue(channel),
            currentMediaItemProvider.overrideWith((ref) => Stream.value(null)),
            allTracksProvider.overrideWith((ref) => const <Track>[]),
            searchResultsProvider.overrideWith(
              (ref, query) => const <Track>[],
            ),
          ],
          child: MaterialApp(
            theme: buildNocTheme(Brightness.dark, NocAccent.red),
            home: Scaffold(body: SearchScreen(onOpenSettings: () {})),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'midnight');
      await tester.pumpAndSettle();
      expect(find.text('Midnight Saavn'), findsOneWidget);
      expect(find.text('Midnight Song'), findsNothing);
    },
  );

  testWidgets(
    'Metadata-only search provider communicates direct download limitation before allowing download',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        kSelectedSearchProviderPrefKey: 'spotify-web',
      });
      final preferences = await SharedPreferences.getInstance();
      final channel = _FakeExtensionChannel(
        initial: const [
          InstalledExtension(
            id: 'spotify-web',
            name: 'spotify-web',
            displayName: 'Spotify Web',
            version: '1.2.4',
            hasMetadataProvider: true,
            hasDownloadProvider: false,
            hasCustomSearch: true,
          ),
          InstalledExtension(
            id: 'tidal-web',
            name: 'tidal-web',
            displayName: 'TIDAL',
            version: '1.5.5',
            hasMetadataProvider: true,
            hasDownloadProvider: true,
            hasCustomSearch: true,
          ),
        ],
        searchResults: const [
          ExtensionTrackResult(
            id: 'sp-1',
            title: 'Eclipse Track',
            artist: 'Aurora',
            providerId: 'spotify-web',
            providerName: 'Spotify Web',
            itemType: 'track',
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(preferences),
            audioHandlerProvider.overrideWithValue(_FakeHandler()),
            extensionChannelProvider.overrideWithValue(channel),
            currentMediaItemProvider.overrideWith((ref) => Stream.value(null)),
            allTracksProvider.overrideWith((ref) => const <Track>[]),
            searchResultsProvider.overrideWith(
              (ref, query) => const <Track>[],
            ),
          ],
          child: MaterialApp(
            theme: buildNocTheme(Brightness.dark, NocAccent.red),
            home: Scaffold(body: SearchScreen(onOpenSettings: () {})),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'eclipse');
      await tester.pumpAndSettle();
      expect(find.text('Eclipse Track'), findsOneWidget);

      await tester.tap(find.byTooltip('Download Eclipse Track'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining(
          'Spotify Web only supports search & metadata and cannot download audio directly.',
        ),
        findsOneWidget,
      );
      // Unsupported search-only provider (spotify-web) is NOT listed in the
      // download extension selector chips, while download-capable TIDAL is listed.
      expect(
        find.byKey(const ValueKey('picker-provider-spotify-web')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('picker-provider-tidal-web')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'YouTube Music search displays results and downloads via selected Mornye extension in Download Extension Selector',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        kSelectedSearchProviderPrefKey: 'ytmusic-spotiflac',
      });
      final preferences = await SharedPreferences.getInstance();
      final channel = _FakeExtensionChannel(
        initial: const [
          InstalledExtension(
            id: 'ytmusic-spotiflac',
            name: 'ytmusic-spotiflac',
            displayName: 'YouTube Music',
            version: '2.4.8',
            hasMetadataProvider: true,
            hasDownloadProvider: true,
            hasCustomSearch: true,
          ),
          InstalledExtension(
            id: 'mornye-lossless',
            name: 'mornye-lossless',
            displayName: 'Mornye',
            version: '1.2.0',
            hasMetadataProvider: true,
            hasDownloadProvider: true,
            hasCustomSearch: true,
          ),
          InstalledExtension(
            id: 'deezer',
            name: 'deezer',
            displayName: 'Deezer',
            version: '1.3.12',
            hasMetadataProvider: true,
            hasDownloadProvider: true,
            hasCustomSearch: true,
          ),
        ],
        searchResults: const [
          ExtensionTrackResult(
            id: 'dQw4w9WgXcQ',
            title: 'Blinding Lights',
            artist: 'The Weeknd',
            album: 'After Hours',
            coverUrl: 'https://lh3.googleusercontent.com/sample=w544-h544-l90-rj',
            duration: Duration(minutes: 3, seconds: 20),
            providerId: 'ytmusic-spotiflac',
            providerName: 'YouTube Music',
            itemType: 'track',
          ),
          ExtensionTrackResult(
            id: 'SaveYourTears',
            title: 'Save Your Tears',
            artist: 'The Weeknd',
            album: 'After Hours',
            coverUrl: 'https://lh3.googleusercontent.com/sample2=w544-h544-l90-rj',
            duration: Duration(minutes: 3, seconds: 35),
            providerId: 'ytmusic-spotiflac',
            providerName: 'YouTube Music',
            itemType: 'track',
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(preferences),
            audioHandlerProvider.overrideWithValue(_FakeHandler()),
            extensionChannelProvider.overrideWithValue(channel),
            currentMediaItemProvider.overrideWith((ref) => Stream.value(null)),
            allTracksProvider.overrideWith((ref) => const <Track>[]),
            searchResultsProvider.overrideWith(
              (ref, query) => const <Track>[],
            ),
          ],
          child: MaterialApp(
            theme: buildNocTheme(Brightness.dark, NocAccent.red),
            home: Scaffold(body: SearchScreen(onOpenSettings: () {})),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'weeknd');
      await tester.pumpAndSettle();

      // Both YouTube Music tracks display properly with artist and album metadata.
      expect(find.text('Blinding Lights'), findsOneWidget);
      expect(find.text('Save Your Tears'), findsOneWidget);
      expect(find.textContaining('The Weeknd'), findsWidgets);

      // Press Download on Blinding Lights -> opens Download Extension Selector
      // showing YouTube Music, Mornye, and Deezer.
      await tester.tap(find.byTooltip('Download Blinding Lights'));
      await tester.pumpAndSettle();

      expect(find.text('Download extension'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('picker-provider-ytmusic-spotiflac')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('picker-provider-mornye-lossless')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('picker-provider-deezer')),
        findsOneWidget,
      );

      // Select Mornye in the Download Extension Selector -> routes download through Mornye!
      await tester.tap(
        find.byKey(const ValueKey('picker-provider-mornye-lossless')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('picker-quality-LOSSLESS')));
      await tester.pumpAndSettle();

      expect(
        channel.downloadedTitles,
        ['mornye-lossless:Blinding Lights:LOSSLESS'],
      );

      // What stops a download is said in plain words, here and in the queue.
      const reason =
          "Mornye needs a verification NocTune doesn't support. "
          'Choose another provider.';
      channel.refusal = PlatformException(
        code: 'extension_error',
        message: reason,
      );
      await tester.tap(find.byTooltip('Download Save Your Tears'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('picker-provider-mornye-lossless')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('picker-quality-LOSSLESS')));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.text('Download failed: $reason'), findsOneWidget);
      final queue = ProviderScope.containerOf(
        tester.element(find.byType(SearchScreen)),
      ).read(extensionControllerProvider).downloadQueue;
      expect(
        [for (final item in queue) item.errorMessage],
        contains(reason),
      );
    },
  );
}
