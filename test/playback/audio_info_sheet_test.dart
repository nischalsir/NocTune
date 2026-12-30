import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart' show StateProvider;
import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/app/providers.dart';
import 'package:noctune/core/theme/noc_palette.dart';
import 'package:noctune/core/theme/noc_theme.dart';
import 'package:noctune/data/models/track.dart';
import 'package:noctune/features/equalizer/equalizer_controller.dart';
import 'package:noctune/features/playback/analysis/audio_analysis.dart';
import 'package:noctune/features/playback/analysis/hires_report.dart';
import 'package:noctune/features/playback/audio_capabilities.dart';
import 'package:noctune/features/playback/audio_info_sheet.dart';
import 'package:noctune/features/playback/playback_mapping.dart';
import 'package:noctune/third_party/spotiflac/mornye_chrome.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_analysis.dart';

Track _track({int id = 7, String codec = 'flac', String title = 'Lines'}) =>
    Track(
      id: id,
      uri: '/music/$title.$codec',
      fileName: '$title.$codec',
      folder: '/music',
      title: title,
      artist: 'Bipul Chettri',
      duration: const Duration(seconds: 200),
      sizeBytes: 26000000,
      codec: codec,
      sampleRate: 44100,
      bitDepth: codec == 'flac' ? 16 : null,
      bitrate: 1040000,
      dateAdded: DateTime(2026),
      dateModified: DateTime(2026),
    );

final _playing = StateProvider<Track>((ref) => _track());

const _route = {
  'platform': 'android',
  'mixerSampleRate': 48000,
  'framesPerBuffer': 192,
  'lowLatency': true,
  'proAudio': false,
  'volume': 7,
  'maxVolume': 15,
  'device': {
    'type': 'bluetooth',
    'name': 'Buds',
    'sampleRates': [44100, 48000],
    'bitDepths': [16],
    'float': true,
  },
  'spatializer': {'available': true, 'enabled': false},
};

Future<ProviderContainer> _open(
  WidgetTester tester,
  FakeAnalysisService service, {
  Track? track,
  Map<String, Object> preferences = const {},
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues(preferences);
  final prefs = await SharedPreferences.getInstance();
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    const MethodChannel('noctune/audio_route'),
    (call) async => {
      ..._route,
      if ((call.arguments as Map)['path'] != null)
        'stream': {'mime': 'audio/flac', 'sampleRate': 44100, 'channels': 2},
    },
  );
  final container = ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      audioAnalysisServiceProvider.overrideWithValue(service),
      if (track != null) _playing.overrideWith((ref) => track),
      currentMediaItemProvider.overrideWith(
        (ref) => Stream.value(mediaItemFromTrack(ref.watch(_playing))),
      ),
      currentTrackProvider.overrideWith((ref) => ref.watch(_playing)),
      playbackStateProvider.overrideWith(
        (ref) => Stream.value(PlaybackState()),
      ),
      deviceDecodesAtmosProvider.overrideWith((ref) => false),
      equalizerBandsProvider.overrideWith(
        (ref) => (minDb: -15.0, maxDb: 15.0, centers: [60.0, 14000.0]),
      ),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: buildNocTheme(Brightness.dark, NocAccent.red),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showAudioInfo(context),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
  return container;
}

Future<void> _scrollTo(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(
    finder,
    300,
    scrollable: find.byType(Scrollable).last,
  );
  await tester.pumpAndSettle();
}

/// The value next to [label].
Finder _fact(String label, String value) => find.descendant(
  of: find.ancestor(of: find.text(label), matching: find.byType(Row)).first,
  matching: find.text(value, findRichText: true),
);

void main() {
  testWidgets('is a sheet of glass with every section', (tester) async {
    await _open(
      tester,
      FakeAnalysisService(tags: {'replaygain_track_gain': '-6.52 dB'}),
      preferences: {'equalizer_enabled': true, 'equalizer_preamp': -3.0},
    );

    expect(
      find.ancestor(
        of: find.text('Audio info'),
        matching: find.byType(MornyeGlassPanel),
      ),
      findsOneWidget,
    );
    expect(_fact('Quality', 'Lossless'), findsOneWidget);
    expect(_fact('Channels', 'Stereo'), findsOneWidget);
    expect(_fact('Compression', '74% of uncompressed size'), findsOneWidget);
    expect(_fact('Location', 'Device storage'), findsOneWidget);
    expect(
      _fact('Frequency range', 'Up to 22.05 kHz (Nyquist)'),
      findsOneWidget,
    );
    expect(_fact('Theoretical dynamic range', '96 dB'), findsOneWidget);
    expect(_fact('Track gain', '−6.52 dB'), findsOneWidget);
    expect(
      _fact('Equalizer', 'On · 2 bands · Preamp −3.00 dB'),
      findsOneWidget,
    );
    expect(_fact('Device', 'Bluetooth · Buds'), findsOneWidget);
    expect(
      _fact('Android PCM formats', '16-bit, 32-bit float'),
      findsOneWidget,
    );
    expect(
      _fact('System default buffer', '4.0 ms · 192 frames'),
      findsOneWidget,
    );
    expect(_fact('Volume', '7 / 15'), findsOneWidget);
  });

  testWidgets('analyses the song when asked', (tester) async {
    final service = FakeAnalysisService();
    await _open(tester, service);
    await _scrollTo(tester, find.text('Audio Quality Analysis'));
    expect(service.measuring, isEmpty);

    await tester.tap(find.text('Audio Quality Analysis'));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Analyzing audio...'), findsOneWidget);

    service.measuring.single.complete(analysisOf());
    await tester.pumpAndSettle();
    // Only samples at full scale count as clipped, so not the right channel.
    for (final value in [
      '9.25 dB',
      '-7.1 LUFS',
      '1.20 dBTP',
      '1.5K',
      '19.9 kHz',
    ]) {
      expect(find.text(value), findsOneWidget, reason: value);
    }

    await _scrollTo(tester, find.text('Ch 2'));
    await tester.tap(find.text('Ch 2'));
    await tester.pumpAndSettle();
    expect(service.drawn, [0, 2]);
  });

  testWidgets('shows a kept analysis at once', (tester) async {
    final service = FakeAnalysisService(kept: analysisOf());
    await _open(tester, service);

    await _scrollTo(tester, find.text('Per-channel Stats'));
    expect(service.measuring, isEmpty);
  });

  testWidgets('gives up on a song that is over', (tester) async {
    final service = FakeAnalysisService();
    final container = await _open(tester, service);
    await _scrollTo(tester, find.text('Audio Quality Analysis'));
    await tester.tap(find.text('Audio Quality Analysis'));
    await tester.pump(const Duration(seconds: 1));

    container.read(_playing.notifier).state = _track(id: 8, title: 'Next');
    await tester.pumpAndSettle();
    service.measuring.single.complete(analysisOf());
    await tester.pumpAndSettle();

    expect(service.cancelled, 1);
    expect(find.text('Per-channel Stats'), findsNothing);
    expect(find.text('Audio Quality Analysis'), findsOneWidget);
  });

  testWidgets('says why a song could not be analysed', (tester) async {
    final service = FakeAnalysisService();
    await _open(tester, service, track: _track(codec: 'ac4'));
    await _scrollTo(tester, find.text('Audio Quality Analysis'));
    // A lossy song claims nothing that could be checked.
    expect(find.text('Hi-Res Authenticity'), findsNothing);

    await tester.tap(find.text('Audio Quality Analysis'));
    await tester.pump(const Duration(seconds: 1));
    service.measuring.single.completeError(
      const AudioAnalysisException('The disc is gone'),
    );
    await tester.pumpAndSettle();
    expect(find.text('The disc is gone'), findsOneWidget);

    await tester.tap(find.byTooltip('Re-analyze'));
    await tester.pump(const Duration(seconds: 1));
    service.measuring.last.completeError(
      const UnsupportedAudioException('audio/ac4'),
    );
    await tester.pumpAndSettle();
    expect(find.text('Unsupported audio format: audio/ac4'), findsOneWidget);
  });

  testWidgets('checks a lossless file and copies the report', (tester) async {
    final service = FakeAnalysisService();
    await _open(tester, service);
    await _scrollTo(tester, find.text('Check'));
    await tester.tap(find.text('Check'));
    await tester.pump(const Duration(seconds: 1));
    service.inspecting.single.complete(
      HiResCheckResult.fromJson({
        'verdict': 'standard_definition',
        'declared_sample_rate': 44100,
        'declared_bit_depth': 16,
        'effective_bit_depth': 16,
        'total_duration_s': 200.0,
        'report': {
          'grade': 'lossy',
          'integrity': {'status': 'verified', 'computed_md5': 'abc'},
          'bit_depth': {'status': 'full', 'resolution_bits': 16.0},
          'lossy': {
            'status': 'found',
            'family': 'mp3',
            'frame_samples': 576,
            'score': 116.7,
            'found_score': 15.0,
          },
          'spectrum': {
            'step_hz': 137.8,
            'db': [0.0, -20.0, -90.0],
          },
        },
      }),
    );
    await tester.pumpAndSettle();

    expect(find.text('Made from a lossy file'), findsOneWidget);
    expect(find.text('116.7 (found from 15)'), findsOneWidget);
    expect(
      find.text('The audio matches the checksum stored in the file.'),
      findsOneWidget,
    );

    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    final copy = find.descendant(
      of: find.byTooltip('Copy report'),
      matching: find.byType(Icon),
    );
    await tester.ensureVisible(copy);
    await tester.pumpAndSettle();
    await tester.tap(copy);
    await tester.pump();
    expect(copied, contains('Lines – Bipul Chettri\nMade from a lossy file'));
    await tester.pump(const Duration(seconds: 3));
  });
}
