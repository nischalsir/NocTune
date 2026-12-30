import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/data/models/track.dart';
import 'package:noctune/features/playback/analysis/audio_analysis.dart';

const _rows = 512;
const _columns = 60;

/// Music falling off towards [cutoff], over a low floor.
Uint8List _plane(double cutoff, double nyquist) {
  final random = math.Random(1);
  final plane = Uint8List(_rows * _columns);
  for (var y = 0; y < _rows; y++) {
    final hz = (y + 0.5) * nyquist / _rows;
    final level = hz < cutoff ? 200 - 90 * hz / nyquist : 12.0;
    for (var x = 0; x < _columns; x++) {
      plane[y * _columns + x] = (level + random.nextInt(8)).round();
    }
  }
  return plane;
}

Track _track({int size = 1000}) => Track(
  id: 1,
  uri: '/music/a.flac',
  fileName: 'a.flac',
  folder: '/music',
  title: 'A',
  duration: const Duration(seconds: 10),
  sizeBytes: size,
  codec: 'flac',
  dateAdded: DateTime(2026),
  dateModified: DateTime(2026),
);

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  late Directory folder;
  late AudioAnalysisService service;
  late List<MethodCall> calls;
  late Future<Object?> Function(MethodCall) answer;

  setUp(() async {
    folder = await Directory.systemTemp.createTemp('noctune_analysis');
    service = AudioAnalysisService('${folder.path}/cache');
    calls = [];
    answer = (_) async => {
      'mime': 'audio/flac',
      'sampleRate': 44100,
      'channels': 1,
      'bits': 16,
      'frames': 441000,
      'peakDb': -1.5,
      'rmsDb': double.negativeInfinity,
      'lufs': null,
      'truePeakDb': -1.2,
      'channelStats': [
        {'peakDb': -1.5, 'rmsDb': double.negativeInfinity, 'peakCount': 2},
      ],
      'rows': _rows,
      'columns': _columns,
      'planes': [_plane(16000, 22050)],
    };
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('noctune/audio_analysis'),
      (call) {
        calls.add(call);
        return answer(call);
      },
    );
  });
  tearDown(() => folder.delete(recursive: true));

  test('reads a song once and keeps what it found', () async {
    expect(await service.cached(_track()), isNull);

    final found = await service.measure(_track()).result;
    expect(found.cutoffHz, closeTo(16000, 300));
    expect(found.rmsDb, isNull);
    expect(found.clipped, 0);

    AudioAnalysis? kept;
    for (var i = 0; i < 100 && kept == null; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
      kept = await service.cached(_track());
    }
    expect(kept!.cutoffHz, found.cutoffHz);
    expect(kept.planes.single, found.planes.single);
    expect(kept.channels.single.peakDb, -1.5);
    expect(calls, hasLength(1));
    // The file was replaced by another.
    expect(await service.cached(_track(size: 2000)), isNull);

    expect((await service.cacheSize()).bytes, greaterThan(0));
    expect((await service.cacheSize()).files, 1);
    await service.clearCache();
    expect(await service.cached(_track()), isNull);
  });

  test('keeps what the check of a lossless file found', () async {
    answer = (_) async => {
      'verdict': 'fake_hires',
      'cutoff_frequency_hz': 20000.0,
      'report': {
        'grade': 'bad',
        'bandwidth': {'lowpass_drop_db': double.negativeInfinity},
      },
    };
    expect(await service.cachedReport(_track()), isNull);
    await service.inspect(_track()).result;
    await Future<void>.delayed(const Duration(milliseconds: 200));

    final kept = await service.cachedReport(_track());
    expect(kept!.isFake, isTrue);
    expect(kept.cutoffFrequencyHz, 20000);
    expect(kept.report.grade, 'bad');
    expect(await service.cachedReport(_track(size: 2000)), isNull);
  });

  test('music up to the top has the whole range', () async {
    final base = await answer(const MethodCall('')) as Map;
    answer = (_) async => {
      ...base,
      'planes': [_plane(30000, 22050)],
    };
    expect((await service.measure(_track()).result).cutoffHz, 22050);
  });

  test('says what could not be decoded', () async {
    answer = (_) async =>
        throw PlatformException(code: 'unsupported', message: 'audio/ac4');
    await expectLater(
      service.measure(_track()).result,
      throwsA(isA<UnsupportedAudioException>()),
    );
    expect(await service.gainTags(_track()), isEmpty);
  });

  test('a request can be given up', () async {
    service.inspect(_track()).cancel();
    await pumpEventQueue();
    expect(calls.last.method, 'cancel');
    expect(
      (calls.last.arguments as Map)['id'],
      (calls.first.arguments as Map)['id'],
    );
    // The answer that came all the same is still being kept.
    await Future<void>.delayed(const Duration(milliseconds: 200));
  });
}
