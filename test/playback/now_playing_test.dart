import 'dart:async';
import 'dart:math' as math;

import 'package:audio_service/audio_service.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/core/screen_surface.dart';
import 'package:noctune/app/providers.dart';
import 'package:noctune/core/theme/noc_palette.dart';
import 'package:noctune/core/theme/noc_theme.dart';
import 'package:noctune/data/models/track.dart';
import 'package:noctune/features/lyrics/lyric_fill.dart';
import 'package:noctune/features/lyrics/lyrics.dart';
import 'package:noctune/features/lyrics/lyrics_source.dart';
import 'package:noctune/features/lyrics/lyrics_view.dart';
import 'package:noctune/features/settings/settings_controller.dart';
import 'package:noctune/features/playback/analysis/audio_analysis.dart';
import 'package:noctune/features/playback/audio_capabilities.dart';
import 'package:noctune/features/playback/material_now_playing_screen.dart';
import 'package:noctune/features/playback/noc_audio_handler.dart';
import 'package:noctune/features/playback/now_playing_screen.dart';
import 'package:noctune/features/playback/playback_mapping.dart';
import 'package:noctune/features/playback/playback_options.dart';
import 'package:noctune/features/playback/playing_format.dart';
import 'package:noctune/features/playback/player_seek_bar.dart';
import 'package:noctune/features/playback/sleep_timer.dart';
import 'package:noctune/features/playback/tempo_sheet.dart';
import 'package:noctune/third_party/mornye/lyric_gaps.dart';
import 'package:noctune/third_party/mornye/material/material_look_theme.dart';
import 'package:noctune/third_party/mornye/material/up_next_page.dart';
import 'package:noctune/third_party/mornye/playback_time.dart';
import 'package:noctune/third_party/mornye/lossless_mark.dart';
import 'package:noctune/third_party/mornye/player_lyric_preview.dart';
import 'package:noctune/third_party/mornye/player_queue.dart';
import 'package:noctune/third_party/mornye/player_slider.dart';
import 'package:noctune/third_party/mornye/slider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_analysis.dart';

class _FakeHandler extends Fake implements NocAudioHandler {
  @override
  int queueGeneration = 0;

  @override
  bool resumesSession = false;

  @override
  Duration get position => Duration.zero;

  final calls = <String>[];

  @override
  Future<void> play() async => calls.add('play');

  @override
  Future<void> pause() async => calls.add('pause');

  @override
  Future<void> skipToNext() async => calls.add('next');

  @override
  Future<void> skipToPrevious() async => calls.add('previous');

  @override
  Future<void> seek(Duration position) async =>
      calls.add('seek ${position.inSeconds}');

  @override
  Future<void> setShuffleMode(AudioServiceShuffleMode shuffleMode) async =>
      calls.add('shuffle ${shuffleMode.name}');

  @override
  Future<void> setRepeatMode(AudioServiceRepeatMode repeatMode) async =>
      calls.add('repeat ${repeatMode.name}');

  @override
  Future<void> skipToQueueItem(int index) async => calls.add('jump $index');

  @override
  Future<void> removeQueueItemAt(int index) async => calls.add('remove $index');

  @override
  Future<void> removeQueueItemsAt(List<int> indexes) async =>
      calls.add('remove $indexes');

  @override
  Future<void> moveQueueItem(int from, int to) async =>
      calls.add('move $from $to');

  @override
  Future<void> moveInPlayOrder(int from, int to) async =>
      calls.add('move $from $to');

  @override
  Future<void> Function() takeOutOfPlayOrder(int at) {
    calls.add('take out $at');
    return () async => calls.add('put back $at');
  }

  @override
  Future<void> applyOptions(PlaybackOptions options) async {
    calls.add('autoplay ${options.autoplay}');
    tempo = options.tempo;
  }

  PlaybackTempo? tempo;
  Map<String, PlaybackTempo>? songTempos;

  @override
  Future<void> applySongTempos(Map<String, PlaybackTempo> tempos) async =>
      songTempos = tempos;

  Map<String, double>? songGains;

  @override
  Future<void> applySongGains(Map<String, double> gains) async =>
      songGains = gains;

  @override
  late final sleepTimer = SleepTimer(
    pause: pause,
    setGain: (_) {},
    setPauseAtEnd: (enabled) => calls.add('pause at end $enabled'),
  );

  // Shuffled, three tracks play from last to first.
  @override
  List<int> get playOrder => const [2, 1, 0];

  /// What the player reads from the audio itself.
  PlayingFormat? format;

  @override
  Future<PlayingFormat?> get playingFormat async => format;
}

Track _trackWith({
  int id = 7,
  String title = 'Aashish',
  String? codec = 'flac',
  Duration duration = const Duration(minutes: 4),
}) => Track(
  id: id,
  uri: '/music/$title.flac',
  fileName: '$title.flac',
  folder: '/music',
  title: title,
  artist: 'Bipul Chettri',
  album: 'Maya',
  duration: duration,
  codec: codec,
  sampleRate: 44100,
  bitDepth: 16,
  bitrate: 1011000,
  dateAdded: DateTime(2026),
  dateModified: DateTime(2026),
);

final _syncedLyrics = LoadedLyrics(
  parseLyrics('[00:10.00]First line\n[01:00.00]Second line\n[02:00.00]Third')!,
  LyricsOrigin.embedded,
);

Future<_FakeHandler> _pump(
  WidgetTester tester, {
  Size size = const Size(390, 844),
  Widget child = const NowPlayingScreen(),
  PlaybackState? state,
  Track? track,
  Track? libraryRecord,
  bool nothingLoaded = false,
  bool atmosDecoder = false,
  LoadedLyrics? lyrics,
  Stream<Duration>? lyricsPosition,
  List<MediaItem>? queue,
  Map<String, Object> preferences = const {},
  PlayingFormat? format,
  bool material = false,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues(preferences);
  final prefs = await SharedPreferences.getInstance();
  final handler = _FakeHandler()..format = format;
  final current = track ?? _trackWith();
  final item = mediaItemFromTrack(current);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        audioHandlerProvider.overrideWithValue(handler),
        currentMediaItemProvider.overrideWith(
          (ref) => Stream.value(nothingLoaded ? null : item),
        ),
        // What the library says about the "current" track; a test can make
        // it lag behind, as it briefly does when a track changes.
        currentTrackProvider.overrideWith((ref) => libraryRecord ?? current),
        deviceDecodesAtmosProvider.overrideWith((ref) => atmosDecoder),
        audioAnalysisServiceProvider.overrideWithValue(FakeAnalysisService()),
        lyricsProvider.overrideWith((ref, key) => lyrics),
        playbackStateProvider.overrideWith(
          (ref) => Stream.value(state ?? PlaybackState()),
        ),
        playbackPositionProvider.overrideWith(
          (ref) => Stream.value(const Duration(seconds: 61)),
        ),
        lyricsPositionProvider.overrideWith(
          (ref) => lyricsPosition ?? Stream.value(const Duration(seconds: 61)),
        ),
        queueProvider.overrideWith((ref) => Stream.value(queue ?? [item])),
      ],
      child: MaterialApp(
        theme: material
            ? MaterialLookTheme.build(
                Brightness.dark,
                wallpaper: null,
                seed: const Color(0xFFB3261E),
                pureBlack: false,
                softLight: false,
                fontFamily: null,
              )
            : buildNocTheme(Brightness.dark, NocAccent.red),
        home: Scaffold(body: child),
      ),
    ),
  );
  if (state?.playing ?? false) {
    // The wave seek bar keeps moving while music plays, so this never
    // settles.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
  } else {
    await tester.pumpAndSettle();
  }
  return handler;
}

/// The plain seek bar.
final _track = find.descendant(
  of: find.byType(PlayerSeekBar),
  matching: find.byType(MornyePlayerSlider),
);

/// One of the two clocks under the seek bar.
Finder _clock(int seconds, {bool remaining = false}) => find.byWidgetPredicate(
  (widget) =>
      widget is MornyePlaybackTime &&
      widget.seconds == seconds &&
      widget.remaining == remaining,
);

void main() {
  testWidgets('shows the track and the time played and left', (tester) async {
    await _pump(tester);

    expect(find.text('Aashish'), findsOneWidget);
    expect(find.text('Bipul Chettri'), findsOneWidget);
    expect(_clock(61), findsOneWidget);
    expect(_clock(179, remaining: true), findsOneWidget);
  });

  testWidgets('transport buttons drive the player', (tester) async {
    final handler = await _pump(tester);

    await tester.tap(find.byTooltip('Play'));
    await tester.tap(find.byTooltip('Next'));
    await tester.tap(find.byTooltip('Previous'));
    await tester.pumpAndSettle();

    expect(handler.calls, ['play', 'next', 'previous']);
  });

  testWidgets('while playing, the middle button pauses', (tester) async {
    final handler = await _pump(tester, state: PlaybackState(playing: true));

    await tester.tap(find.byTooltip('Pause'));

    expect(handler.calls, ['pause']);
  });

  testWidgets('a sideways swipe goes to the track beside this one', (
    tester,
  ) async {
    MediaItem song(String title) =>
        MediaItem(id: 'file:///$title.flac', title: title, artist: 'Artist');
    final handler = await _pump(
      tester,
      queue: [song('One'), song('Two'), song('Three')],
      state: PlaybackState(queueIndex: 1),
    );

    await tester.drag(find.text('Aashish'), const Offset(-250, 0));
    await tester.pumpAndSettle();
    await tester.drag(find.text('Aashish'), const Offset(250, 0));
    await tester.pumpAndSettle();

    expect(handler.calls, ['jump 2', 'jump 0']);
  });

  testWidgets('the menu leads to what can be done with the track', (
    tester,
  ) async {
    await _pump(tester);

    await tester.tap(find.byTooltip('More for this track'));
    await tester.pumpAndSettle();

    for (final action in [
      'Add to playlist…',
      'Play next',
      'Add to queue',
      'Go to album',
      'Go to artist',
      'Equalizer',
      'Speed and pitch',
      'Volume',
      'Sleep timer',
      'Share…',
      'Delete from device',
    ]) {
      expect(find.text(action), findsOneWidget, reason: action);
    }
    await tester.tap(find.text('Details'));
    await tester.pumpAndSettle();
    expect(find.text('Track details'), findsOneWidget);
  });

  group('the sleep timer', () {
    Future<void> open(WidgetTester tester) async {
      await tester.tap(find.byTooltip('More for this track'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sleep timer'));
      await tester.pumpAndSettle();
    }

    Future<void> choose(WidgetTester tester, String choice) async {
      await tester.tap(find.text(choice));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pumpAndSettle();
    }

    testWidgets('is set from the menu and turned off again', (tester) async {
      final handler = await _pump(tester);
      await open(tester);
      expect(find.text('Turn off sleep timer'), findsNothing);
      await choose(tester, '15 minutes');
      expect(handler.sleepTimer.state.value.endsAt, isNotNull);
      expect(find.text('Sleep timer set for 15 minutes'), findsOneWidget);

      await open(tester);
      expect(find.textContaining('Ends at '), findsOneWidget);
      await choose(tester, 'Turn off sleep timer');
      expect(handler.sleepTimer.state.value.active, isFalse);
    });

    testWidgets('can wait for the song to end', (tester) async {
      final handler = await _pump(tester);
      await open(tester);
      await choose(tester, 'End of song');
      expect(handler.calls, ['pause at end true']);
      await tester.tap(find.byTooltip('More for this track'));
      await tester.pumpAndSettle();
      expect(find.text('Ends after this song'), findsOneWidget);
    });
  });

  testWidgets('one song can keep a volume of its own', (tester) async {
    final handler = await _pump(tester);
    await tester.tap(find.byTooltip('More for this track'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Volume'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remember for this song'));
    await tester.pumpAndSettle();
    expect(handler.songGains!.values, [0]);

    await tester.drag(find.byType(Slider).last, const Offset(200, 0));
    await tester.pumpAndSettle();
    expect(handler.songGains!.values.single, greaterThan(0));

    await tester.tap(find.text('Remember for this song'));
    await tester.pumpAndSettle();
    expect(handler.songGains, isEmpty);
  });

  group('speed and pitch', () {
    Future<void> open(WidgetTester tester) async {
      await tester.tap(find.byTooltip('More for this track'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Speed and pitch'));
      await tester.pumpAndSettle();
    }

    final badge = find.descendant(
      of: find.byType(TempoBadge),
      matching: find.byType(Text),
    );

    testWidgets('are for every song, and shown on the player', (tester) async {
      final handler = await _pump(tester);
      expect(badge, findsNothing);
      await open(tester);
      await tester.tap(find.text('1.25x'));
      await tester.pumpAndSettle();
      expect(handler.tempo, const PlaybackTempo(speed: 1.25));
      expect(handler.songTempos, isNull);
      expect(tester.widget<Text>(badge).data, '1.25x');

      await tester.ensureVisible(find.text('Reset'));
      await tester.tap(find.text('Reset'));
      await tester.pumpAndSettle();
      expect(handler.tempo, const PlaybackTempo());
      expect(badge, findsNothing);
    });

    testWidgets('can be remembered for one song', (tester) async {
      final handler = await _pump(tester);
      await open(tester);
      await tester.tap(find.text('Remember for this song'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('1.5x'));
      await tester.pumpAndSettle();
      expect(handler.songTempos!.values, [const PlaybackTempo(speed: 1.5)]);
      // Every other song plays as before.
      expect(handler.tempo, isNull);

      await tester.tap(find.text('Remember for this song'));
      await tester.pumpAndSettle();
      expect(handler.songTempos, isEmpty);
    });
  });

  group('seek bar', () {
    testWidgets('dragging it seeks once, on release', (tester) async {
      final handler = await _pump(tester);
      expect(
        tester.widget<PlayerSeekBar>(find.byType(PlayerSeekBar)).wave,
        isFalse,
      );

      await tester.drag(_track, const Offset(120, 0));
      await tester.pumpAndSettle();

      expect(handler.calls, hasLength(1));
      expect(handler.calls.single, startsWith('seek '));
    });

    testWidgets('tapping it seeks to that point', (tester) async {
      final handler = await _pump(tester);

      await tester.tap(_track);
      await tester.pumpAndSettle();

      // Half way through a four-minute track.
      expect(handler.calls, ['seek 120']);
    });

    testWidgets('is a wave when that is switched on', (tester) async {
      final handler = await _pump(tester, preferences: {'wave_seek_bar': true});
      expect(_track, findsNothing);

      final bar = tester.getRect(find.byType(PlayerSeekBar));
      await tester.dragFrom(
        Offset(bar.center.dx, bar.top + 25),
        const Offset(80, 0),
      );
      await tester.pumpAndSettle();

      expect(handler.calls.single, startsWith('seek '));
    });

    testWidgets('a track of unknown length cannot be scrubbed', (tester) async {
      final handler = await _pump(
        tester,
        track: _trackWith(duration: Duration.zero),
      );

      expect(find.text('–:––'), findsOneWidget);
      await tester.drag(_track, const Offset(120, 0));
      await tester.pumpAndSettle();

      expect(handler.calls, isEmpty);
    });
  });

  testWidgets('its wave holds still while something covers the app', (
    tester,
  ) async {
    addTearDown(
      () => tester.binding.handleAppLifecycleStateChanged(
        AppLifecycleState.resumed,
      ),
    );
    await _pump(
      tester,
      state: PlaybackState(playing: true),
      preferences: {'wave_seek_bar': true},
    );
    expect(tester.hasRunningAnimations, isTrue);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(tester.hasRunningAnimations, isFalse);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.hasRunningAnimations, isTrue);
  });

  testWidgets('shows the favourite state', (tester) async {
    await _pump(tester);
    expect(find.byTooltip('Add to favourites'), findsOneWidget);
  });

  testWidgets('the queue opens in place and closes again', (tester) async {
    await _pump(tester);
    final play = tester.getRect(find.byTooltip('Play'));

    await tester.tap(find.byTooltip('Queue'));
    await tester.pumpAndSettle();
    expect(find.byType(MornyePlayerQueue), findsOneWidget);
    // The controls stay where they were.
    expect(tester.getRect(find.byTooltip('Play')), play);

    // The small cover leads back.
    await tester.tap(find.byTooltip('Back to the player'));
    await tester.pumpAndSettle();
    expect(find.byType(MornyePlayerQueue), findsNothing);
  });

  testWidgets('says so when nothing is loaded', (tester) async {
    await _pump(tester, nothingLoaded: true);

    expect(find.text('Nothing is playing'), findsOneWidget);
  });

  group('audio quality pill', () {
    Finder lossless() => find.byType(LosslessMark);

    testWidgets('verified FLAC is described as lossless, never as Atmos', (
      tester,
    ) async {
      await _pump(tester, atmosDecoder: true);

      expect(find.text('Lossless'), findsOneWidget);
      expect(lossless(), findsOneWidget);
      expect(find.text('Dolby Atmos'), findsNothing);
    });

    testWidgets('lossy audio is not called lossless', (tester) async {
      for (final codec in ['aac', 'mp3', 'opus']) {
        await _pump(tester, track: _trackWith(codec: codec));

        expect(lossless(), findsNothing, reason: codec);
        expect(find.textContaining('Lossless'), findsNothing, reason: codec);
        expect(find.text('Dolby Atmos'), findsNothing, reason: codec);
        expect(
          find.bySemanticsLabel(RegExp('^Audio quality')),
          findsOneWidget,
          reason: codec,
        );
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('unknown or unverified formats are not called lossless', (
      tester,
    ) async {
      for (final codec in [null, 'wav', 'm4a']) {
        await _pump(tester, track: _trackWith(codec: codec));

        expect(lossless(), findsNothing, reason: '$codec');
        expect(find.textContaining('Lossless'), findsNothing, reason: '$codec');
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('Atmos content on a device that decodes it is labelled', (
      tester,
    ) async {
      await _pump(
        tester,
        track: _trackWith(codec: 'eac3-joc'),
        atmosDecoder: true,
      );

      expect(find.text('Dolby Atmos'), findsOneWidget);
      expect(find.byIcon(CupertinoIcons.hifispeaker), findsOneWidget);
      expect(lossless(), findsNothing);
    });

    testWidgets('Atmos content without a decoder is described by its codec', (
      tester,
    ) async {
      await _pump(tester, track: _trackWith(codec: 'eac3-joc'));

      expect(find.text('Dolby Atmos'), findsNothing);
      expect(find.byIcon(CupertinoIcons.hifispeaker), findsNothing);
      expect(find.textContaining('Dolby Digital+'), findsOneWidget);
    });

    testWidgets("a previous track's format is never shown for the next", (
      tester,
    ) async {
      // The player has moved to an AAC track, but the library lookup still
      // holds the FLAC track that was playing a moment ago.
      await _pump(
        tester,
        track: _trackWith(id: 8, title: 'Next', codec: 'aac'),
        libraryRecord: _trackWith(),
      );

      expect(find.text('Next'), findsOneWidget);
      expect(find.textContaining('Lossless'), findsNothing);
    });

    testWidgets('sits between the times, above the transport', (tester) async {
      await _pump(tester);

      final pill = tester.getRect(find.text('Lossless'));
      expect(pill.bottom, lessThan(tester.getRect(find.byTooltip('Play')).top));
      expect(pill.left, greaterThan(tester.getRect(_clock(61)).right));
      expect(
        pill.right,
        lessThan(tester.getRect(_clock(179, remaining: true)).left),
      );
    });

    testWidgets('opens the details of the track', (tester) async {
      await _pump(tester);

      await tester.tap(find.text('Lossless'));
      await tester.pumpAndSettle();

      expect(find.text('Audio info'), findsOneWidget);
      expect(find.text('44.1 kHz'), findsOneWidget);
      expect(find.text('16-bit'), findsOneWidget);
    });

    testWidgets('a format nobody knows leaves the place empty', (tester) async {
      await _pump(tester, track: _trackWith(codec: null));

      expect(find.bySemanticsLabel(RegExp('^Audio quality')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    group('of an online track', () {
      final ready = PlaybackState(processingState: AudioProcessingState.ready);
      PlayingFormat read(String uri, {String codec = 'aac', int? depth}) => (
        uri: uri,
        codec: codec,
        sampleRate: 48000,
        bitDepth: depth,
        bitrate: 128000,
      );

      testWidgets('is what the player reads, not what the source claims', (
        tester,
      ) async {
        final track = _trackWith(id: 0);
        await _pump(
          tester,
          track: track,
          state: ready,
          format: read(mediaItemFromTrack(track).id),
        );

        expect(find.text('AAC 128 kbps'), findsOneWidget);
        expect(lossless(), findsNothing);
      });

      testWidgets('is lossless once the player has read that', (tester) async {
        final track = _trackWith(id: 0, codec: null);
        await _pump(
          tester,
          track: track,
          state: ready,
          format: read(mediaItemFromTrack(track).id, codec: 'flac', depth: 24),
        );

        expect(find.text('Hi-Res Lossless'), findsOneWidget);
      });

      testWidgets('does not repeat a lossless claim nobody has checked', (
        tester,
      ) async {
        // One reading is missing, the other is of another track.
        for (final format in [null, read('https://example.com/other')]) {
          await _pump(
            tester,
            track: _trackWith(id: 0),
            state: ready,
            format: format,
          );

          expect(find.textContaining('Lossless'), findsNothing);
          await tester.pumpWidget(const SizedBox());
        }
      });
    });

    testWidgets('the controls sit in the same place whatever the format', (
      tester,
    ) async {
      await _pump(tester);
      final withLossless = tester.getRect(find.byTooltip('Play'));
      await tester.pumpWidget(const SizedBox());

      await _pump(tester, track: _trackWith(codec: 'mp3'));

      expect(tester.getRect(find.byTooltip('Play')), withLossless);
    });
  });

  group('the line under the artist', () {
    late StreamController<Duration> position;

    Future<void> at(WidgetTester tester, int seconds) async {
      position.add(Duration(seconds: seconds));
      await tester.pump();
      await tester.pumpAndSettle();
    }

    Future<void> show(WidgetTester tester, LoadedLyrics? lyrics) async {
      position = StreamController<Duration>.broadcast();
      addTearDown(position.close);
      await _pump(tester, lyrics: lyrics, lyricsPosition: position.stream);
    }

    Finder line(String text) => find.byWidgetPredicate(
      (widget) => widget is LyricFill && widget.text == text,
    );

    // How much of the line is lit, in characters.
    int lit(WidgetTester tester, String text) {
      final fill = tester.widget<LyricFill>(line(text));
      return lyricFillAt(fill.units, fill.position.value).sungEnd;
    }

    testWidgets('follows the song, and dims what is still to come', (
      tester,
    ) async {
      await show(tester, _syncedLyrics);
      expect(lit(tester, 'First line'), 0);

      await at(tester, 11);
      final fill = tester.widget<LyricFill>(line('First line'));
      expect(
        lyricFillAt(fill.units, fill.position.value).fraction,
        inExclusiveRange(0, 1),
      );
      await at(tester, 20);
      expect(lit(tester, 'First line'), 10);

      await at(tester, 61);
      expect(line('Second line'), findsOneWidget);
      expect(line('First line'), findsNothing);

      // Back again, as after a seek.
      await at(tester, 12);
      expect(line('First line'), findsOneWidget);

      final artist = tester.getRect(find.text('Bipul Chettri'));
      final shown = tester.getRect(line('First line'));
      expect(shown.top, greaterThanOrEqualTo(artist.bottom));
      expect(shown.left, artist.left);
    });

    testWidgets('opens the lyrics', (tester) async {
      await show(tester, _syncedLyrics);
      await at(tester, 61);
      await tester.tap(line('Second line'));
      await tester.pumpAndSettle();

      expect(find.byType(LyricsPanel), findsOneWidget);
    });

    testWidgets('slides a line too long for its room along with the fill', (
      tester,
    ) async {
      final text = List.filled(14, 'singing').join(' ');
      position = StreamController<Duration>.broadcast();
      addTearDown(position.close);
      await _pump(
        tester,
        lyrics: LoadedLyrics(
          parseLyrics('[00:10.00]$text\n[00:20.00]Next')!,
          LyricsOrigin.embedded,
        ),
        lyricsPosition: position.stream,
        state: PlaybackState(
          playing: true,
          processingState: AudioProcessingState.ready,
          updatePosition: const Duration(seconds: 10),
        ),
      );
      double left() => tester.getTopLeft(line(text)).dx;

      position.add(const Duration(milliseconds: 10100));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      final start = left();
      var last = start;
      for (var ms = 10200; ms <= 19800; ms += 200) {
        position.add(Duration(milliseconds: ms));
        await tester.pump(const Duration(milliseconds: 200));
        expect(left(), lessThanOrEqualTo(last + 0.01), reason: 'at $ms');
        last = left();
      }
      expect(last, lessThan(start - 200));
      expect(lit(tester, text), text.length);
    });

    // The line that leaves fades where it is, whatever the width of the one
    // that comes, and nothing around the row moves.
    for (final (kind, before, after) in [
      ('short', 'The harbour sleeps beneath rain', 'Oh'),
      ('longer', 'Oh', 'The harbour sleeps beneath rain'),
      ('short after a sliding', List.filled(14, 'singing').join(' '), 'Oh'),
      ('sliding', 'Oh', List.filled(14, 'singing').join(' ')),
    ]) {
      testWidgets('gives way to a $kind line without a jump', (tester) async {
        position = StreamController<Duration>.broadcast();
        addTearDown(position.close);
        await _pump(
          tester,
          lyrics: LoadedLyrics(
            parseLyrics('[00:10.00]$before\n[00:14.00]$after\n[00:24.00]End')!,
            LyricsOrigin.embedded,
          ),
          lyricsPosition: position.stream,
          state: PlaybackState(
            playing: true,
            processingState: AudioProcessingState.ready,
            updatePosition: const Duration(seconds: 10),
          ),
        );
        for (var ms = 10000; ms < 13900; ms += 50) {
          position.add(Duration(milliseconds: ms));
          await tester.pump(const Duration(milliseconds: 50));
        }
        final left = tester.getTopLeft(line(before));
        final row = tester.getRect(find.byType(PlayerLyricPreview));
        var together = 0;
        double? arriving;
        for (var ms = 13900; ms < 14400; ms += 10) {
          position.add(Duration(milliseconds: ms));
          await tester.pump(const Duration(milliseconds: 10));
          if (line(before).evaluate().isNotEmpty) {
            final now = tester.getTopLeft(line(before));
            expect(now.dy, left.dy, reason: 'at $ms');
            expect(now.dx, moreOrLessEquals(left.dx, epsilon: 2));
            if (line(after).evaluate().isNotEmpty) together++;
          }
          if (line(after).evaluate().isNotEmpty) {
            final now = tester.getTopLeft(line(after));
            expect(now.dy, lessThanOrEqualTo(arriving ?? now.dy));
            arriving = now.dy;
          }
          expect(
            tester.getRect(find.byType(PlayerLyricPreview)).height,
            row.height,
            reason: 'at $ms',
          );
        }
        expect(together, inInclusiveRange(5, 14));
        expect(arriving, left.dy);
      });
    }

    testWidgets('takes no room without synced lyrics', (tester) async {
      final plain = LoadedLyrics(
        parseLyrics('Just the words\nand no times')!,
        LyricsOrigin.embedded,
      );
      for (final lyrics in [null, plain]) {
        await show(tester, lyrics);
        expect(tester.getSize(find.byType(PlayerLyricPreview)).height, 0);
        await tester.pumpWidget(const SizedBox());
      }
    });
  });

  group('lyrics', () {
    Future<_FakeHandler> open(WidgetTester tester, LoadedLyrics? lyrics) async {
      final handler = await _pump(tester, lyrics: lyrics);
      await tester.tap(find.byTooltip('Show lyrics'));
      await tester.pumpAndSettle();
      return handler;
    }

    // Position is 1:01 in every test here.
    // How bright a line is drawn: its colour, dimmed by whatever fades it.
    double alpha(WidgetTester tester, String line) => tester
        .widgetList<Opacity>(
          find.ancestor(of: find.text(line), matching: find.byType(Opacity)),
        )
        .fold(
          // The line being sung is drawn by its fill, over a text that only
          // gives it its size.
          tester
                  .widgetList<LyricFill>(find.byType(LyricFill))
                  .any((fill) => fill.text == line)
              ? 1
              : tester.widget<Text>(find.text(line)).style!.color!.a,
          (shown, fade) => shown * fade.opacity,
        );
    Future<void> choose(WidgetTester tester, String option) async {
      await tester.tap(find.byTooltip('Lyrics options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(option));
      await tester.pumpAndSettle();
    }

    testWidgets('take over the player and hand it back', (tester) async {
      await open(tester, _syncedLyrics);

      expect(find.text('Second line'), findsOneWidget);
      // No label about the timing or where the lyrics came from.
      expect(find.textContaining('SYNC'), findsNothing);
      expect(find.textContaining('Embedded in the audio file'), findsNothing);
      // The player's own controls stay under them.
      expect(find.byTooltip('Play'), findsOneWidget);
      expect(_clock(61), findsOneWidget);

      await tester.tap(find.byTooltip('Back to the player'));
      await tester.pumpAndSettle();
      expect(find.byType(LyricsPanel), findsNothing);
      expect(find.byTooltip('Play'), findsOneWidget);
    });

    for (final material in [false, true]) {
      final look = material ? 'Material' : 'Glass';
      testWidgets('left alone, only lyrics hide the controls: $look', (
        tester,
      ) async {
        for (final lyrics in [_syncedLyrics, null]) {
          await _pump(
            tester,
            lyrics: lyrics,
            material: material,
            child: material
                ? const MaterialNowPlayingScreen()
                : const NowPlayingScreen(),
            state: PlaybackState(playing: true),
          );
          await tester.tap(find.byTooltip('Show lyrics'));
          for (var i = 0; i < 14; i++) {
            await tester.pump(const Duration(milliseconds: 500));
          }
          expect(
            find.byTooltip('Pause').hitTestable(),
            lyrics == null ? findsOneWidget : findsNothing,
          );
          await tester.pumpWidget(const SizedBox());
        }
      });
    }

    testWidgets('close from the button that opened them', (tester) async {
      await open(tester, _syncedLyrics);

      await tester.tap(find.byTooltip('Hide lyrics'));
      await tester.pumpAndSettle();
      expect(find.byType(LyricsPanel), findsNothing);
      expect(find.byTooltip('Show lyrics'), findsOneWidget);
    });

    testWidgets('light up the line at the playback position, word by word', (
      tester,
    ) async {
      await open(tester, _syncedLyrics);

      // The line being sung is the brightest and is the one being filled.
      expect(
        alpha(tester, 'Second line'),
        greaterThan(alpha(tester, 'First line')),
      );
      expect(alpha(tester, 'Second line'), greaterThan(alpha(tester, 'Third')));
      final filling = tester.widgetList<LyricFill>(find.byType(LyricFill));
      expect(filling.map((fill) => fill.text), contains('Second line'));
      expect(filling.map((fill) => fill.text), isNot(contains('Third')));
    });

    testWidgets('with reduced motion the line lights up at once', (
      tester,
    ) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await open(tester, _syncedLyrics);

      expect(alpha(tester, 'Second line'), 1);
      expect(find.byType(LyricFill), findsNothing);
    });
    group('moving to the next line', () {
      // Fourteen lines ten seconds apart: enough to scroll.
      final long = LoadedLyrics(
        parseLyrics(
          [for (var i = 0; i < 14; i++) '[0${i ~/ 6}:${i % 6}0.00]Line $i']
              .join('\n'),
        )!,
        LyricsOrigin.embedded,
      );

      // Music is playing, so nothing ever settles: frames are pumped by hand.
      Future<StreamController<Duration>> play(WidgetTester tester) async {
        final position = StreamController<Duration>.broadcast();
        addTearDown(position.close);
        await _pump(
          tester,
          lyrics: long,
          state: PlaybackState(playing: true),
          lyricsPosition: position.stream,
        );
        await tester.tap(find.byTooltip('Show lyrics'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
        position.add(const Duration(seconds: 61));
        await tester.pump();
        await tester.pump(const Duration(seconds: 2));
        await tester.pump(const Duration(seconds: 2));
        return position;
      }

      ScrollPosition list(WidgetTester tester) => tester
          .state<ScrollableState>(
            find
                .descendant(
                  of: find.byType(LyricsPanel),
                  matching: find.byType(Scrollable),
                )
                .first,
          )
          .position;

      const frame = Duration(milliseconds: 16);

      // Where each of lines 4 to 11 is drawn. While a line is changing how
      // sharp it is, two pictures of it are on screen; either will do.
      List<double> tops(WidgetTester tester) => [
        for (var line = 4; line <= 11; line++)
          tester.getTopLeft(find.text('Line $line').first).dy,
      ];

      testWidgets('no line moves in a single step, or backwards', (
        tester,
      ) async {
        final position = await play(tester);

        final start = tops(tester);
        var before = start;
        var largest = 0.0;
        var furthestBack = 0.0;
        position.add(const Duration(seconds: 71));
        for (var i = 0; i < 110; i++) {
          await tester.pump(frame);
          final now = tops(tester);
          for (var line = 0; line < now.length; line++) {
            largest = math.max(largest, (now[line] - before[line]).abs());
            furthestBack = math.max(furthestBack, now[line] - before[line]);
          }
          before = now;
        }

        // Every line has gone up a row. None jumped on the way, and none
        // was pushed down first.
        for (var line = 0; line < start.length; line++) {
          expect(start[line] - before[line], greaterThan(60));
        }
        expect(largest, lessThan(9));
        expect(furthestBack, lessThan(1.5));
      });

      testWidgets('the lines below trail behind and catch up', (tester) async {
        final position = await play(tester);
        final start = tops(tester);
        // Lines 7 (the one about to be sung) and 11, four below it.
        double risen(int line) => start[line - 4] - tops(tester)[line - 4];

        position.add(const Duration(seconds: 71));
        await tester.pump(frame);
        await tester.pump(const Duration(milliseconds: 200));
        expect(risen(11), lessThan(risen(7) - 8));
        // Each line further down is further behind.
        expect(risen(11), lessThan(risen(10)));
        expect(risen(10), lessThan(risen(9)));

        await tester.pump(const Duration(seconds: 2));
        expect(risen(11), closeTo(risen(8), 1));
      });

      testWidgets('lines away from the one being sung are out of focus', (
        tester,
      ) async {
        await play(tester);
        // A blur, as opposed to the stretch a scrolling list can be given.
        Finder soft(int line) => find.ancestor(
          of: find.text('Line $line'),
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is ImageFiltered &&
                '${widget.imageFilter}'.contains('blur'),
          ),
        );
        String blur(int line) =>
            '${tester.widget<ImageFiltered>(soft(line)).imageFilter}';

        expect(soft(6), findsNothing);
        expect(soft(5), findsOneWidget);
        expect(soft(7), findsOneWidget);
        // The further away, the softer.
        expect(blur(9), isNot(blur(7)));
        // Blurred once and kept as a picture, not blurred on every frame.
        expect(
          find.ancestor(
            of: find.text('Line 9'),
            matching: find.byType(SnapshotWidget),
          ),
          findsOneWidget,
        );

        // A picture made without a screen to draw on would end the app.
        bool kept() => tester
            .widget<SnapshotWidget>(
              find.ancestor(
                of: find.text('Line 9'),
                matching: find.byType(SnapshotWidget),
              ),
            )
            .controller
            .allowSnapshotting;
        expect(kept(), isTrue);
        addTearDown(() => drawsOnScreen.value = true);
        drawsOnScreen.value = false;
        await tester.pump();
        expect(kept(), isFalse);
        drawsOnScreen.value = true;
        await tester.pump();
        expect(kept(), isTrue);

        // Moving the list by hand brings the lines into focus to be read.
        final finger = await tester.startGesture(
          tester.getCenter(find.text('Line 8')),
        );
        await finger.moveBy(const Offset(0, -30));
        await tester.pump(frame);
        await finger.moveBy(const Offset(0, -30));
        await tester.pump(const Duration(milliseconds: 600));
        expect(soft(7), findsNothing);
        expect(soft(9), findsNothing);

        // Let go, and they wait to be read before going out of focus again.
        await finger.up();
        await tester.pump(frame);
        await tester.pump(const Duration(seconds: 2));
        expect(soft(7), findsNothing);
        await tester.pump(const Duration(seconds: 3));
        await tester.pump(const Duration(milliseconds: 600));
        expect(soft(7), findsOneWidget);
      });

      testWidgets('a line that arrives mid-glide does not stop the list', (
        tester,
      ) async {
        final position = await play(tester);
        final scroll = list(tester);

        position.add(const Duration(seconds: 71));
        await tester.pump(frame);
        await tester.pump(const Duration(milliseconds: 104));
        var at = scroll.pixels;
        await tester.pump(frame);
        final before = scroll.pixels - at;

        position.add(const Duration(seconds: 81));
        await tester.pump(frame);
        final steps = <double>[];
        for (var i = 0; i < 4; i++) {
          at = scroll.pixels;
          await tester.pump(frame);
          steps.add(scroll.pixels - at);
        }

        expect(before, greaterThan(1));
        // It carries on from the speed it had instead of starting again
        // from rest.
        for (final step in steps) {
          expect(step, greaterThan(before * 0.6));
          expect(step, lessThan(before * 2.2));
        }
      });

      testWidgets('a line changes size as a picture, and is text at rest', (
        tester,
      ) async {
        final position = await play(tester);
        // A line changing how sharp it is has two pictures of itself on
        // screen for a moment; they share the one scale.
        FilterQuality? resizing(int line) => tester
            .widget<AnimatedScale>(
              find
                  .ancestor(
                    of: find.text('Line $line').first,
                    matching: find.byType(AnimatedScale),
                  )
                  .first,
            )
            .filterQuality;
        expect(resizing(6), isNull);

        position.add(const Duration(seconds: 71));
        await tester.pump(frame);
        await tester.pump(frame);

        // The line coming in and the one going out are resizing.
        expect(resizing(7), isNotNull);
        expect(resizing(6), isNotNull);
        // A line far away keeps its size.
        expect(resizing(12), isNull);

        await tester.pump(const Duration(seconds: 2));
        await tester.pump(frame);
        expect(resizing(7), isNull);
        expect(resizing(6), isNull);
      });
    });

    testWidgets('blurs nothing over its backdrop', (tester) async {
      await open(tester, _syncedLyrics);

      // The backdrop is already blurred; a blur per button on every frame
      // would add nothing but work.
      expect(find.byType(BackdropFilter), findsNothing);
    });

    testWidgets('tapping a line seeks to it', (tester) async {
      final handler = await open(tester, _syncedLyrics);

      await tester.tap(find.text('Third'));
      await tester.pumpAndSettle();

      expect(handler.calls, ['seek 120']);
    });

    testWidgets('plain lyrics are shown without pretending to be synced', (
      tester,
    ) async {
      await open(
        tester,
        LoadedLyrics(
          parseLyrics('Just words\nNo times')!,
          LyricsOrigin.imported,
        ),
      );

      expect(find.text('Just words\nNo times'), findsOneWidget);
      expect(find.text('Lyrics not time-synced'), findsOneWidget);
      expect(find.textContaining('LINE SYNC'), findsNothing);
    });

    testWidgets('a track without lyrics offers a local import', (tester) async {
      await open(tester, null);

      expect(find.text('No lyrics'), findsOneWidget);
      expect(find.text('Import lyrics file'), findsOneWidget);
    });

    testWidgets('text size follows the slider and can be reset', (
      tester,
    ) async {
      await open(tester, _syncedLyrics);
      double size() =>
          tester.widget<Text>(find.text('Second line')).style!.fontSize!;
      final before = size();

      await choose(tester, 'Text size');
      expect(find.text('Lyrics size: 100%'), findsOneWidget);

      await tester.drag(
        find.descendant(
          of: find.byType(LyricsOptions),
          matching: find.byType(Slider),
        ),
        const Offset(100, 0),
      );
      await tester.pumpAndSettle();
      expect(size(), greaterThan(before));
      final preferences = await SharedPreferences.getInstance();
      expect(preferences.getDouble('lyrics_scale'), greaterThan(1));

      await tester.tap(find.text('Reset'));
      await tester.pumpAndSettle();
      expect(size(), before);
    });

    testWidgets('can have the whole screen until they are tapped', (
      tester,
    ) async {
      await open(tester, _syncedLyrics);
      final line = tester.getTopLeft(find.text('Second line'));

      await choose(tester, 'Full screen');
      expect(find.byTooltip('Play').hitTestable(), findsNothing);
      expect(find.byTooltip('Lyrics options').hitTestable(), findsNothing);
      // Nothing moves when the controls go.
      expect(tester.getTopLeft(find.text('Second line')), line);

      await tester.tap(find.text('Second line'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Play').hitTestable(), findsOneWidget);
    });

    group('the controls over them', () {
      Finder play() => find.byTooltip('Pause').hitTestable();

      Future<void> openPlaying(WidgetTester tester) async {
        await _pump(
          tester,
          lyrics: _syncedLyrics,
          state: PlaybackState(playing: true),
        );
        await tester.tap(find.byTooltip('Show lyrics'));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
      }

      testWidgets('go after a while, and a tap brings them back', (
        tester,
      ) async {
        await openPlaying(tester);
        await tester.pump(const Duration(seconds: 3));
        expect(play(), findsOneWidget);

        await tester.pump(const Duration(seconds: 2));
        await tester.pump(const Duration(seconds: 1));
        expect(play(), findsNothing);

        await tester.tap(find.text('Third'));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(play(), findsOneWidget);
      });

      testWidgets('stay while music is paused', (tester) async {
        await open(tester, _syncedLyrics);
        await tester.pump(const Duration(seconds: 10));
        expect(find.byTooltip('Play').hitTestable(), findsOneWidget);
      });

      testWidgets('stay when that is turned off', (tester) async {
        await openPlaying(tester);
        ProviderScope.containerOf(tester.element(find.byType(LyricsPanel)))
            .read(settingsProvider.notifier)
            .setAutoHideLyricsControls(false);
        await tester.pump(const Duration(seconds: 10));
        await tester.pump(const Duration(seconds: 1));
        expect(play(), findsOneWidget);
      });

      testWidgets('go as the lyrics are read on, and come back', (
        tester,
      ) async {
        await openPlaying(tester);
        final finger = await tester.startGesture(
          tester.getCenter(find.text('Third').first),
        );
        for (var i = 0; i < 3; i++) {
          await finger.moveBy(const Offset(0, -20));
          await tester.pump();
        }
        await tester.pump(const Duration(seconds: 1));
        expect(play(), findsNothing);

        for (var i = 0; i < 3; i++) {
          await finger.moveBy(const Offset(0, 20));
          await tester.pump();
        }
        await finger.up();
        await tester.pump(const Duration(seconds: 1));
        expect(play(), findsOneWidget);
      });

      testWidgets('hide a line behind them from taps', (tester) async {
        final handler = await open(tester, _syncedLyrics);
        // Between the transport and the timeline there is no button.
        final gap = tester.getRect(find.byTooltip('Play')).topCenter;
        await tester.tapAt(gap - const Offset(0, 6));
        await tester.pumpAndSettle();
        expect(handler.calls, isEmpty);
      });
    });

    testWidgets('an instrumental break is counted down by dots', (
      tester,
    ) async {
      await open(
        tester,
        LoadedLyrics(
          parseLyrics('[00:10.00]First\n[00:50.00]\n[01:20.00]Second')!,
          LyricsOrigin.embedded,
        ),
      );
      // One before the first line, and the one marked in the file.
      expect(find.byType(LyricGapDots), findsNWidgets(2));
      final now = tester.widget<LyricGapDots>(find.byType(LyricGapDots).last);
      expect(now.start, const Duration(seconds: 50));
      expect(now.end, const Duration(seconds: 80));
      expect(now.position.value, const Duration(seconds: 61));
    });

    testWidgets('keep the screen on while they are open', (tester) async {
      final asked = <Object?>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('noctune/screen'),
        (call) async {
          asked.add(call.arguments);
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          const MethodChannel('noctune/screen'),
          null,
        ),
      );
      await open(tester, _syncedLyrics);
      expect(asked, [true]);

      await tester.tap(find.byTooltip('Hide lyrics'));
      await tester.pumpAndSettle();
      expect(asked, [true, false]);
    });

    testWidgets('a saved sync offset moves the highlight, not playback', (
      tester,
    ) async {
      // "Late" starts half a second after the playback position.
      final handler = await open(
        tester,
        LoadedLyrics(
          parseLyrics('[00:10.00]Early\n[01:01.50]Late\n[02:00.00]End')!,
          LyricsOrigin.sidecar,
        ),
      );
      expect(alpha(tester, 'Early'), greaterThan(alpha(tester, 'Late')));

      await choose(tester, 'Lyrics timing');
      expect(find.text('In sync'), findsNWidgets(2));
      // The song's own slider is the first; its middle is no change.
      await tester.tapAt(
        tester.getRect(find.byType(MornyeSlider).first).center -
            const Offset(60, 0),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('s earlier'), findsOneWidget);
      await tester.tapAt(const Offset(20, 20));
      await tester.pumpAndSettle();

      expect(alpha(tester, 'Late'), greaterThan(alpha(tester, 'Early')));
      expect(handler.calls, isEmpty);
      final preferences = await SharedPreferences.getInstance();
      expect(
        preferences.getKeys().where((key) => key.startsWith('lyrics_offset_')),
        hasLength(1),
      );
    });

    testWidgets('plain lyrics offer no sync offset', (tester) async {
      await open(
        tester,
        LoadedLyrics(parseLyrics('Just words')!, LyricsOrigin.imported),
      );

      await tester.tap(find.byTooltip('Lyrics options'));
      await tester.pumpAndSettle();
      expect(find.text('Lyrics timing'), findsNothing);

      expect(find.text('Import lyrics file…'), findsOneWidget);
      expect(find.text('Remove imported lyrics'), findsOneWidget);
    });
  });

  for (final (name, size, scale) in [
    ('a small phone', const Size(320, 568), 1.0),
    ('a small phone with large text', const Size(320, 568), 2.0),
    ('a phone in landscape', const Size(844, 390), 1.0),
    ('a tablet in portrait', const Size(800, 1200), 1.0),
    ('a tablet in landscape', const Size(1280, 800), 1.0),
  ]) {
    testWidgets('lays out without overflow on $name', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      await _pump(
        tester,
        size: size,
        lyrics: _syncedLyrics,
        // Both beside the quality, the widest the badges get.
        preferences: {'playback_speed': 1.25, 'playback_pitch': -11.0},
      );
      expect(tester.takeException(), isNull);
      // A title too long for the line is drawn twice, to scroll round.
      expect(find.text('Aashish'), findsWidgets);

      await tester.tap(find.byTooltip('Show lyrics'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }

  group('queue', () {
    final queue = [
      for (final title in ['One', 'Two', 'Three'])
        MediaItem(id: 'file:///$title.flac', title: title, artist: 'Artist'),
    ];
    Future<_FakeHandler> open(
      WidgetTester tester, {
      PlaybackState? state,
      List<MediaItem>? items,
    }) async {
      final handler = await _pump(tester, queue: items ?? queue, state: state);
      await tester.tap(find.byTooltip('Queue'));
      await tester.pumpAndSettle();
      return handler;
    }

    testWidgets('lists what comes next and jumps to a tapped track', (
      tester,
    ) async {
      final handler = await open(tester, state: PlaybackState(queueIndex: 0));

      expect(find.text('One'), findsNothing);
      expect(find.text('Two'), findsOneWidget);
      await tester.tap(find.text('Three'));

      expect(handler.calls, ['jump 2']);
    });

    testWidgets('shows the shuffled order, which cannot be rearranged', (
      tester,
    ) async {
      final handler = await open(
        tester,
        state: PlaybackState(
          queueIndex: 2,
          shuffleMode: AudioServiceShuffleMode.all,
        ),
      );

      expect(
        tester.getCenter(find.text('Two')).dy,
        lessThan(tester.getCenter(find.text('One')).dy),
      );
      expect(find.byType(ReorderableDragStartListener), findsNothing);
      await tester.tap(find.text('One'));
      expect(handler.calls, ['jump 0']);
    });

    testWidgets('swiping a track away removes it at once', (tester) async {
      final handler = await open(tester, state: PlaybackState(queueIndex: 0));

      await tester.drag(find.text('Two'), const Offset(-300, 0));
      await tester.pumpAndSettle();

      expect(handler.calls, ['remove 1']);
      expect(find.text('Two'), findsNothing);
      // The next one has taken its place in the queue.
      await tester.tap(find.text('Three'));
      expect(handler.calls.last, 'jump 1');
    });

    testWidgets('shuffle and repeat say what they are set to', (tester) async {
      final handler = await open(
        tester,
        state: PlaybackState(
          shuffleMode: AudioServiceShuffleMode.all,
          repeatMode: AudioServiceRepeatMode.one,
        ),
      );

      await tester.tap(find.byTooltip('Shuffle on'));
      await tester.tap(find.byTooltip('Repeat one'));

      expect(handler.calls, ['shuffle none', 'repeat none']);
    });

    testWidgets('goes on with the library once autoplay is on', (tester) async {
      final handler = await open(tester);
      expect(find.text('Autoplay from your library'), findsNothing);
      await tester.tap(find.byTooltip('Autoplay off'));
      await tester.pumpAndSettle();
      expect(handler.calls, ['autoplay true']);
      expect(find.byTooltip('Autoplay on'), findsOneWidget);
      expect(find.text('Autoplay from your library'), findsOneWidget);
    });

    testWidgets('what comes next can be cleared', (tester) async {
      final handler = await open(tester, state: PlaybackState(queueIndex: 0));

      await tester.tap(find.byTooltip('Queue options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Clear what comes next'));
      await tester.pumpAndSettle();

      expect(handler.calls, ['remove [1, 2]']);
    });

    testWidgets('locked, keeps every track where it is', (tester) async {
      final handler = await open(tester, state: PlaybackState(queueIndex: 0));
      await tester.tap(find.byTooltip('Queue options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lock queue'));
      await tester.pumpAndSettle();
      handler.calls.clear();

      expect(find.byType(ReorderableDragStartListener), findsNothing);
      await tester.drag(find.text('Two'), const Offset(-300, 0));
      await tester.pumpAndSettle();
      expect(handler.calls, isEmpty);

      await tester.tap(find.byTooltip('Queue options'));
      await tester.pumpAndSettle();
      expect(find.text('Clear what comes next'), findsNothing);
      expect(find.text('Unlock queue'), findsOneWidget);
    });

    testWidgets('says when nothing comes next', (tester) async {
      await open(tester, state: PlaybackState(queueIndex: 2));

      expect(find.text('Nothing is queued after this track.'), findsOneWidget);
    });
  });

  group('the Material look', () {
    // Its wave and loaders keep moving, so it is never waited for.
    Future<void> wait(WidgetTester tester) async {
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    MediaItem song(String title) =>
        MediaItem(id: 'file:///$title.flac', title: title, artist: 'Artist');

    bool queueOpen(WidgetTester tester) => tester
        .state<UpNextHostState>(find.byType(UpNextHost))
        .stage
        .awake
        .value;

    testWidgets('has the song, and its buttons drive the player', (
      tester,
    ) async {
      final handler = await _pump(tester, material: true);
      expect(find.text('Aashish'), findsOneWidget);
      expect(find.text('Bipul Chettri'), findsOneWidget);
      await tester.tap(find.byTooltip('Play'));
      await tester.tap(find.byTooltip('Next track'));
      await tester.tap(find.byTooltip('Previous track'));
      await wait(tester);
      expect(handler.calls, ['play', 'next', 'previous']);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a swipe up folds it into the queue, and Back unfolds it', (
      tester,
    ) async {
      final handler = await _pump(
        tester,
        material: true,
        queue: [song('One'), song('Two'), song('Three')],
        state: PlaybackState(queueIndex: 0),
      );
      expect(queueOpen(tester), isFalse);
      await tester.flingFrom(
        const Offset(195, 800),
        const Offset(0, -300),
        1500,
      );
      await wait(tester);
      expect(queueOpen(tester), isTrue);
      // Its rows are painted, so they are found by place.
      await tester.tapAt(const Offset(150, 394));
      await wait(tester);
      expect(handler.calls, ['jump ${handler.playOrder[2]}']);

      await tester.binding.handlePopRoute();
      await wait(tester);
      expect(queueOpen(tester), isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets('lyrics left alone take the whole page until a tap', (
      tester,
    ) async {
      await _pump(
        tester,
        material: true,
        lyrics: _syncedLyrics,
        state: PlaybackState(playing: true),
      );
      await tester.tap(find.byTooltip('Show lyrics'));
      await wait(tester);
      expect(find.byType(LyricsPanel), findsOneWidget);
      expect(find.byTooltip('Pause').hitTestable(), findsOneWidget);

      await tester.pump(const Duration(seconds: 5));
      await wait(tester);
      expect(find.byTooltip('Pause').hitTestable(), findsNothing);

      await tester.tapAt(const Offset(195, 700));
      await wait(tester);
      expect(find.byTooltip('Pause').hitTestable(), findsOneWidget);

      await tester.tap(find.byTooltip('Hide lyrics'));
      await wait(tester);
      expect(find.byType(LyricsPanel), findsNothing);
    });

    testWidgets('the menu shows the volume and opens the queue', (
      tester,
    ) async {
      await _pump(tester, material: true, queue: [song('One'), song('Two')]);
      await tester.tap(find.byTooltip('More for this track'));
      await wait(tester);
      expect(find.text('Add to favourites'), findsOneWidget);
      await tester.tap(find.text('Queue'));
      await wait(tester);
      expect(queueOpen(tester), isTrue);
    });

    for (final (name, size) in const [
      ('on its side', Size(844, 390)),
      ('in a short window', Size(390, 420)),
      ('on a small phone', Size(320, 568)),
      ('on a tablet', Size(1280, 800)),
    ]) {
      testWidgets('fits $name, and the queue opens', (tester) async {
        await _pump(
          tester,
          size: size,
          material: true,
          lyrics: _syncedLyrics,
          queue: [song('One'), song('Two')],
        );
        expect(tester.takeException(), isNull);
        await tester.tap(find.byTooltip('More for this track'));
        await wait(tester);
        await tester.dragUntilVisible(
          find.text('Queue').hitTestable(),
          find.byType(Scrollable).last,
          const Offset(0, -60),
        );
        await wait(tester);
        await tester.tap(find.text('Queue'));
        await wait(tester);
        // Folded into the queue, or with its sheet up where there is no room.
        expect(
          queueOpen(tester) || find.text('Two').evaluate().isNotEmpty,
          isTrue,
        );
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('says so when nothing plays', (tester) async {
      await _pump(tester, material: true, nothingLoaded: true);
      expect(find.text('Nothing is playing'), findsOneWidget);
    });
  });
}
