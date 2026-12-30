import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/app/providers.dart';
import 'package:noctune/core/theme/app_look.dart';
import 'package:noctune/core/theme/noc_palette.dart';
import 'package:noctune/core/theme/noc_theme.dart';
import 'package:noctune/data/models/playlist.dart';
import 'package:noctune/data/models/track.dart';
import 'package:noctune/data/repositories/library_repository.dart';
import 'package:noctune/features/audio_output/audio_output_settings.dart';
import 'package:noctune/features/equalizer/equalizer_settings.dart';
import 'package:noctune/features/library/scan/scan_controller.dart';
import 'package:noctune/features/playback/audio_capabilities.dart';
import 'package:noctune/features/playback/noc_audio_handler.dart';
import 'package:noctune/features/playback/playback_options.dart';
import 'package:noctune/features/playback/scrobbling.dart';
import 'package:noctune/features/settings/pages/notifications_page.dart';
import 'package:noctune/features/settings/storage.dart';
import 'package:noctune/features/startup/startup_prompts.dart';
import 'package:noctune/features/startup/update_service.dart';
import 'package:noctune/third_party/mornye/app_icon/app_icon_provider.dart';
import 'package:noctune/third_party/mornye/material/material_look_theme.dart';
import 'package:noctune/third_party/mornye/scrobbling/lastfm_service.dart';
import 'package:noctune/third_party/mornye/scrobbling/listenbrainz_service.dart';
import 'package:noctune/third_party/mornye/settings_rows.dart';
import 'package:noctune/third_party/mornye/switch.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../scrobbling/support/lastfm_fakes.dart';
import '../scrobbling/support/scrobble_fakes.dart';

class FakeRepository extends Fake implements LibraryRepository {
  int historyCleared = 0;
  List<({int trackId, DateTime at})> plays = [];

  @override
  Future<void> clearListeningHistory() async => historyCleared++;

  @override
  Future<List<({int trackId, DateTime at})>> playTimes(
    DateTime start,
    DateTime end,
  ) async => [
    for (final play in plays)
      if (!play.at.isBefore(start) && play.at.isBefore(end)) play,
  ];

  List<OnlinePlay> online = [];

  @override
  Future<List<OnlinePlay>> onlinePlays() async => online;

  @override
  Future<DateTime?> firstPlay() async => plays.isEmpty
      ? null
      : plays.map((play) => play.at).reduce((a, b) => a.isBefore(b) ? a : b);
}

class FakeHandler extends Fake implements NocAudioHandler {
  @override
  int queueGeneration = 0;

  @override
  bool resumesSession = false;

  @override
  Duration get position => Duration.zero;

  final outputs = <AudioOutputSettings>[];
  final equalizers = <EqualizerSettings>[];
  List<Track>? played;
  int? playedIndex;

  @override
  Future<void> applyAudioOutput(
    AudioOutputSettings settings, {
    bool reload = true,
  }) async => outputs.add(settings);

  PlaybackOptions? applied;

  @override
  Future<void> setFineVolume(double volume) async => fineVolume = volume;
  double? fineVolume;

  @override
  Future<void> applyOptions(PlaybackOptions options) async => applied = options;

  @override
  Future<void> applyEqualizer(EqualizerSettings settings) async =>
      equalizers.add(settings);

  @override
  Future<void> playTracks(
    List<Track> tracks, {
    int initialIndex = 0,
    bool shuffle = false,
  }) async {
    played = tracks;
    playedIndex = initialIndex;
  }
}

class FakeScanController extends ScanController {
  FakeScanController(this.calls);

  final List<String> calls;

  @override
  ScanState build() => const ScanIdle();

  @override
  DateTime? get lastScanAt => null;

  @override
  Future<void> scan({bool full = false, String? folder}) async =>
      calls.add(full ? 'full' : 'scan');

  @override
  Future<void> importFiles() async => calls.add('import');
}

class FakeStorage extends Fake implements StorageService {
  final cleared = <CacheKind>[];
  bool fails = false;

  @override
  bool downloading = false;

  @override
  Future<StorageUse> measure() async {
    if (fails) throw Exception('no storage');
    return {
      for (final kind in CacheKind.values)
        kind: cleared.contains(kind)
            ? (files: 0, bytes: 0)
            : (files: 2, bytes: 2500000),
    };
  }

  @override
  Future<void> clear(CacheKind kind) async => cleared.add(kind);

  @override
  Future<int> removeUnused() async => 3;
}

const installed = AppVersion(1, 2, 0, 3);

class SettingsHarness {
  SettingsHarness({this.kept = const {}});

  /// What the app kept from before.
  final Map<String, Object> kept;

  /// Answers as ListenBrainz does; nothing is connected at first.
  final listenBrainz = FakeListenBrainzServer();
  late final scrobbling = Scrobbling(
    librefm: LastfmService(
      api: FakeLastfmApi(),
      store: MemoryLastfmStore()..session = null,
    ),
    listenBrainz: ListenBrainzService(
      api: listenBrainz.api(),
      store: MemoryScrobbleStore(),
    ),
  );
  final repository = FakeRepository();
  final handler = FakeHandler();
  final storage = FakeStorage();
  final scans = <String>[];
  late SharedPreferences preferences;
  late ProviderContainer container;

  Future<void> pump(
    WidgetTester tester,
    Widget page, {
    Future<String> Function(Uri url)? fetch,
    List<Track> tracks = const [],
    List<Override> overrides = const [],
    bool settle = true,
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues(kept);
    preferences = await SharedPreferences.getInstance();

    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          sharedPreferencesProvider.overrideWithValue(preferences),
          libraryRepositoryProvider.overrideWithValue(repository),
          audioHandlerProvider.overrideWithValue(handler),
          scrobblingProvider.overrideWithValue(scrobbling),
          storageServiceProvider.overrideWithValue(storage),
          allTracksProvider.overrideWith((ref) => tracks),
          libraryStatsProvider.overrideWith(
            (ref) => const LibraryStats(
              trackCount: 319,
              albumCount: 40,
              artistCount: 25,
              totalDuration: Duration(hours: 21, minutes: 4),
            ),
          ),
          notificationAccessProvider.overrideWith((ref) => true),
          deviceDecodesAtmosProvider.overrideWith((ref) => false),
          scanControllerProvider.overrideWith(() => FakeScanController(scans)),
          installedVersionProvider.overrideWith((ref) => installed),
          appIconSupportedProvider.overrideWith((ref) => true),
          updateServiceProvider.overrideWith(
            (ref) => UpdateService(
              manifestUrl: fetch == null
                  ? ''
                  : 'https://example.com/update.json',
              installed: installed,
              preferences: preferences,
              isIos: false,
              fetch: fetch ?? (_) async => '',
            ),
          ),
          ...overrides,
        ],
        child: Consumer(
          builder: (context, ref, _) => MaterialApp(
            theme: switch (ref.watch(materialLookProvider)) {
              null => buildNocTheme(Brightness.dark, NocAccent.red),
              final look => MaterialLookTheme.build(
                Brightness.dark,
                wallpaper: null,
                seed: look.seed,
                pureBlack: look.pureBlack,
                softLight: look.softLight,
                fontFamily: null,
              ),
            },
            themeAnimationStyle: AnimationStyle.noAnimation,
            home: page,
          ),
        ),
      ),
    );
    settle ? await tester.pumpAndSettle() : await tester.pump();
    container = ProviderScope.containerOf(
      tester.element(find.byType(MaterialApp)),
    );
  }
}

/// Brings [finder] on screen, so it can be tapped.
Future<void> reveal(WidgetTester tester, Finder finder) async {
  if (finder.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      finder,
      250,
      scrollable: find.byType(Scrollable).first,
    );
  }
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
}

Future<void> tapText(WidgetTester tester, String text) async {
  await reveal(tester, find.text(text));
  await tester.tap(find.text(text));
  // A choice shows its tick for a moment before its sheet closes.
  await tester.pump(const Duration(milliseconds: 200));
  await tester.pumpAndSettle();
}

/// The switch in the row called [title].
Finder switchOf(String title) => find.descendant(
  of: find.ancestor(
    of: find.text(title),
    matching: find.byType(SettingsSwitchItem),
  ),
  matching: find.byType(MornyeSwitch),
);
