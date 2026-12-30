
import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app/app.dart';
import 'app/device_profile.dart';
import 'app/licenses.dart';
import 'app/providers.dart';
import 'core/app_log.dart';
import 'core/language.dart';
import 'core/screen_surface.dart';
import 'core/theme/app_look.dart';
import 'core/theme/noc_theme.dart';
import 'core/tr.dart';
import 'third_party/mornye/app_icon/app_icon_provider.dart';
import 'third_party/mornye/custom_font.dart';
import 'third_party/mornye/frame_boost.dart';
import 'data/db/app_database.dart';
import 'data/models/track.dart';
import 'data/online_leftovers.dart';
import 'core/interface_scale.dart';
import 'data/repositories/library_repository.dart';
import 'features/lyrics/lock_screen_lyrics_feed.dart';
import 'features/audio_output/audio_output_settings.dart';
import 'features/equalizer/equalizer_settings.dart';
import 'features/library/song_files.dart';
import 'features/playback/analysis/audio_analysis.dart';
import 'features/playback/autoplay.dart';
import 'features/playback/autoplay_learning.dart';
import 'features/playback/haptics.dart';
import 'features/playback/noc_audio_handler.dart';
import 'features/playback/online_plays.dart';
import 'features/playback/play_history_recorder.dart';
import 'features/playback/playback_mapping.dart';
import 'features/playback/playback_options.dart';
import 'features/playback/playback_session.dart';
import 'features/playback/scrobbling.dart';
import 'features/playback/player_widget.dart';
import 'features/playback/system_volume.dart';
import 'features/playback/volume_leveller.dart';
import 'features/settings/settings_controller.dart';
import 'third_party/mornye/lock_player/lock_screen_main.dart';
import 'third_party/mornye/lyrics/lock_screen_lyrics.dart';
import 'third_party/mornye/lyrics/lyrics_output.dart';
import 'third_party/mornye/song_analysis.dart';
import 'third_party/mornye/song_feature_extractor.dart';
import 'third_party/mornye/track_artwork_folder.dart';

/// Done once Android takes its splash screen off the app. Elsewhere nothing
/// tells, and the first frame replaces it.
Future<void> _openingShown() {
  if (!Platform.isAndroid) return Future.value();
  final shown = Completer<void>();
  const MethodChannel('noctune/opening').setMethodCallHandler((call) async {
    if (call.method == 'shown' && !shown.isCompleted) shown.complete();
  });
  return shown.future;
}

/// The page over the phone's lock screen, in an engine of its own.
@pragma('vm:entry-point')
void lockScreenMain() => runLockScreen();

Future<void> main() async {
  InterfaceBinding.ensureInitialized();
  AppLog.instance.catchUnhandledErrors();
  followScreenSurface();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  registerBundledLicenses();
  final openingShown = _openingShown();
  final output = LyricsOutputWatcher.instance.current;
  final lockScreenLyrics = installLockScreenLyrics(
    outputChanges: output,
    carAudioActive: () => output.value?.type == 'car',
  );

  // The few things the first screen can't be drawn without, started together
  // rather than one after another. Nothing here touches the network or scans
  // the library.
  final (
    database,
    preferences,
    cacheDir,
    documentsDir,
    supportDir,
    audioHandler,
  ) = await (
    AppDatabase.open(),
    SharedPreferences.getInstance(),
    getApplicationCacheDirectory(),
    getApplicationDocumentsDirectory(),
    getApplicationSupportDirectory(),
    // Registers the media session and background playback service with the OS.
    AudioService.init(
      builder: NocAudioHandler.new,
      config: const AudioServiceConfig(
        androidNotificationChannelId: 'com.nischalpandey.noctune.playback',
        androidNotificationChannelName: 'Playback',
        androidNotificationChannelDescription:
            'Controls for the music that is playing',
        androidNotificationIcon: 'drawable/ic_stat_noctune',
        // Stay a foreground service while paused: Android refuses to bring
        // it back to the foreground when play is pressed from the lock
        // screen or notification, and the system may then close the app
        // mid-song. Stop, or swiping the app away while paused, still ends
        // it.
        androidStopForegroundOnPause: false,
      ),
    ),
  ).wait;

  await settleFirstLook(preferences);
  appLanguage = resolveLanguage(
    preferences.getString(languageOption.key) ?? systemLanguage,
  );

  // These two live for the whole process, not just while the UI is showing,
  // so listening history and the saved session stay correct in the background.
  final repository = LibraryRepository(database);
  final session = PlaybackSession(
    preferences: preferences,
    repository: repository,
    handler: audioHandler,
  );
  final onlinePlays = OnlinePlays(preferences);
  unawaited(TrackArtworkFolder.instance.initialize());
  unawaited(repository.adoptOnlinePlays(onlinePlays.value));
  final recorder = PlayHistoryRecorder(
    repository: repository,
    mediaItems: audioHandler.mediaItem,
    playing: audioHandler.playbackState
        .map((state) => state.playing)
        .distinct(),
    resumedTrackId: session.resumedTrackId,
    recording: () =>
        preferences.getBool(SettingsController.recordListeningKey) ?? true,
    onOnlinePlay: onlinePlays.add,
  );
  audioHandler.taskRemovalIgnored = AppIconService.taskRemovalFromIconChange;
  audioHandler.stopWhenCleared = () =>
      preferences.getBool(SettingsController.stopWhenClearedKey) ?? false;
  final analysis = AudioAnalysisService(
    p.join(supportDir.path, 'audio_analysis_cache'),
  );
  Track at(String uri) =>
      mediaItemToTrack(MediaItem(id: uri, title: p.basename(uri)));
  audioHandler.leveller = VolumeLeveller(
    store: File(p.join(supportDir.path, 'song_loudness.tsv')),
    readTags: (uri) => analysis.gainTags(at(uri)),
    measure: (uri) => analysis.loudness(at(uri)),
  );
  unawaited(audioHandler.applySongTempos(SongTempos.load(preferences)));
  unawaited(audioHandler.applySongGains(SongGains.load(preferences)));
  audioHandler.shuffleLibrary = () async => audioHandler.playTracks(
    await repository.tracks()
      ..shuffle(),
  );
  if (FineVolume.load(preferences) case final percent?) {
    unawaited(audioHandler.setFineVolume(percent / 100));
  }
  unawaited(audioHandler.applyOptions(PlaybackOptions.load(preferences)));
  followMusicWithHaptics(audioHandler, analysis);
  final scrobbling = Scrobbling()..follow(audioHandler);
  final learning = AutoplayLearning(
    handler: audioHandler,
    repository: repository,
    model: File(p.join(supportDir.path, 'autoplay_model.json')),
    analysis: SongAnalysis(
      librarySongs: () async => [
        for (final track in await repository.tracks())
          (source: '${track.playbackUri}', duration: track.duration),
      ],
      read: (source, offset, seconds) =>
          analysis.window(source, offset, seconds, rate: songFeatureRate),
      isCharging: analysis.charging,
    ),
    recording: () =>
        preferences.getBool(SettingsController.recordListeningKey) ?? true,
  );
  Autoplay(repository: repository, handler: audioHandler, learning: learning);
  // The equaliser as the user left it. It finishes once a first track is
  // loaded, so it is not waited for here.
  unawaited(audioHandler.applyEqualizer(EqualizerSettings.load(preferences)));
  // The decoder and output rate as the user left them, before the first
  // track loads.
  await audioHandler.applyAudioOutput(
    AudioOutputSettings.load(preferences),
    reload: false,
  );

  customFontFamily = await CustomFont.restore(
    preferences.getString(SettingsController.customFontKey) ?? '',
  );
  final AppPaths paths = (
    artworkDir: p.join(cacheDir.path, 'artwork'),
    musicDir: documentsDir.path,
    coverDir: p.join(supportDir.path, 'covers'),
  );
  final wallpaperColors = await readWallpaperColors();
  await SongFiles.recover(paths);
  startFrameBoost();
  LyricsOutputWatcher.instance.start();
  runApp(
    ProviderScope(
      overrides: [
        libraryRepositoryProvider.overrideWithValue(repository),
        sharedPreferencesProvider.overrideWithValue(preferences),
        wallpaperColorsProvider.overrideWith(
          () => WallpaperColorsController(wallpaperColors),
        ),
        audioHandlerProvider.overrideWithValue(audioHandler),
        playHistoryRecorderProvider.overrideWithValue(recorder),
        onlinePlaysProvider.overrideWithValue(onlinePlays),
        autoplayLearningProvider.overrideWithValue(learning),
        scrobblingProvider.overrideWithValue(scrobbling),
        appPathsProvider.overrideWithValue(paths),
        openingShownProvider.overrideWithValue(openingShown),
        lockScreenLyricsProvider.overrideWithValue(lockScreenLyrics),
        ...deviceProfileOverrides,
      ],
      child: const NocTuneApp(),
    ),
  );

  // Reloading the last queue means opening every file in it; do that once
  // the first frame is up, not before it. Songs the old online search
  // downloaded are removed first, once, so the queue doesn't bring them back.
  WidgetsBinding.instance.addPostFrameCallback((_) async {
    await removeOnlineLeftovers(
      preferences: preferences,
      repository: repository,
      musicDir: documentsDir.path,
      artworkDir: p.join(cacheDir.path, 'artwork'),
    );
    await session.restoreAndTrack();
    if (Platform.isAndroid) {
      await PlayerWidget(handler: audioHandler, repository: repository).start();
    }
  });
}
