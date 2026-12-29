import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:noctune/data/models/track.dart';
import 'package:noctune/features/playback/analysis/audio_analysis.dart';
import 'package:noctune/features/playback/analysis/hires_report.dart';

/// Answers in place of the phone's decoder.
class FakeAnalysisService extends AudioAnalysisService {
  FakeAnalysisService({this.kept, this.tags = const {}}) : super('nowhere');

  AudioAnalysis? kept;
  Map<String, Object?> tags;
  final measuring = <Completer<AudioAnalysis>>[];
  final inspecting = <Completer<HiResCheckResult>>[];
  final drawn = <int>[];
  int cancelled = 0;

  @override
  Future<AudioAnalysis?> cached(Track track) async => kept;

  @override
  AnalysisRequest<AudioAnalysis> measure(Track track) {
    final done = Completer<AudioAnalysis>();
    measuring.add(done);
    return AnalysisRequest(done.future, () => cancelled++);
  }

  @override
  AnalysisRequest<HiResCheckResult> inspect(Track track) {
    final done = Completer<HiResCheckResult>();
    inspecting.add(done);
    return AnalysisRequest(done.future, () => cancelled++);
  }

  @override
  Future<Map<String, Object?>> gainTags(Track track) async => tags;

  @override
  Future<ui.Image> picture(AudioAnalysis analysis, int plane) async {
    drawn.add(plane);
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawColor(const ui.Color(0xFF402060), ui.BlendMode.src);
    return recorder.endRecording().toImageSync(8, 4);
  }
}

AudioAnalysis analysisOf({int sampleRate = 44100}) => AudioAnalysis(
  mime: 'audio/flac',
  sampleRate: sampleRate,
  bitDepth: 16,
  frames: sampleRate * 200,
  peakDb: -0.05,
  rmsDb: -9.3,
  lufs: -7.1,
  truePeakDb: 1.2,
  channels: const [
    (peakDb: -0.05, rmsDb: -9.2, peakCount: 1500),
    (peakDb: -3.0, rmsDb: -9.4, peakCount: 20),
  ],
  rows: 4,
  columns: 8,
  planes: [Uint8List(32), Uint8List(32), Uint8List(32)],
  cutoffHz: 19950,
);
