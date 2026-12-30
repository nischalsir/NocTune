// From Mornye (test/music_haptics_test.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only

import 'dart:math';
import 'dart:typed_data';

import 'package:audio_service/audio_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/third_party/mornye/music_haptics.dart';

Uint8List _pcm(double seconds, double Function(double time) sample) {
  final count = (seconds * musicHapticsSampleRate).round();
  final data = ByteData(count * 2);
  for (var i = 0; i < count; i++) {
    final value = sample(i / musicHapticsSampleRate).clamp(-1.0, 1.0);
    data.setInt16(i * 2, (value * 32767).round(), Endian.little);
  }
  return data.buffer.asUint8List();
}

/// Decaying bursts every [period] seconds, starting at [offset].
double Function(double) _hits(double frequency, double period, double offset) =>
    (time) {
      if (time < offset) return 0;
      final local = (time - offset) % period;
      return 0.8 * exp(-local * 30) * sin(2 * pi * frequency * local);
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('a kick on every beat becomes one deep pulse per beat', () {
    final track = analyzeHapticPcm(_pcm(6, _hits(60, 0.5, 0.25))).select(0.5);
    expect(track.length, inInclusiveRange(11, 12));
    for (var n = 0; n < track.length; n++) {
      final beat = ((track.times[n] - 250) / 500).round();
      expect(
        (track.times[n] - (250 + beat * 500)).abs(),
        lessThanOrEqualTo(30),
      );
      expect(track.sharpness[n], lessThan(128));
    }
  });

  test('bright hits are sharper than bass hits', () {
    final track = analyzeHapticPcm(_pcm(4, _hits(1200, 0.4, 0.2))).select(0.5);
    expect(track.length, greaterThan(6));
    expect(track.sharpness.reduce(min), greaterThan(128));
  });

  test('silence and steady tones produce no pulses', () {
    expect(analyzeHapticPcm(_pcm(3, (_) => 0)).length, 0);
    final tone = analyzeHapticPcm(
      _pcm(3, (time) => 0.5 * sin(2 * pi * 220 * time)),
    ).select(1);
    expect(tone.length, lessThanOrEqualTo(1));
  });

  test('higher sensitivity adds softer hits and keeps the spacing', () {
    // Loud kicks on the beat, quieter ones between them.
    final loud = _hits(60, 0.5, 0.25);
    final soft = _hits(60, 0.5, 0.5);
    HapticTrack candidates(double level) =>
        analyzeHapticPcm(_pcm(6, (time) => loud(time) + level * soft(time)));

    final faint = candidates(0.1);
    expect(faint.select(0.5).length, inInclusiveRange(11, 12));
    final loose = faint.select(1);
    expect(loose.length, greaterThan(20));
    for (var n = 1; n < loose.length; n++) {
      expect(loose.times[n] - loose.times[n - 1], greaterThanOrEqualTo(150));
    }

    final quiet = candidates(0.15);
    expect(quiet.select(0.5).length, greaterThan(20));
    expect(quiet.select(0).length, inInclusiveRange(11, 12));
  });

  test('sensitivity maps to the tuned threshold at its midpoint', () {
    expect(musicHapticsScoreFor(0), closeTo(1.6, 1e-9));
    expect(musicHapticsScoreFor(0.5), closeTo(1, 1e-9));
    expect(musicHapticsScoreFor(1), closeTo(0.5, 1e-9));
  });

  test('pulses follow the song that plays, and stop with it', () async {
    var playing = true;
    final began = DateTime.now();
    final pulses = <int>[];
    var read = 0;
    final haptics = MusicHaptics(
      state: () => PlaybackState(
        playing: playing,
        processingState: AudioProcessingState.ready,
        updatePosition: DateTime.now().difference(began),
      ),
      decode: (source, _, _) async {
        read++;
        return _pcm(6, _hits(60, 0.5, 0.25));
      },
      pulse: (_, _) async =>
          pulses.add(DateTime.now().difference(began).inMilliseconds),
    )..update('/music/song.flac');
    await Future<void>.delayed(const Duration(milliseconds: 2600));
    expect(pulses.length, greaterThanOrEqualTo(2));
    playing = false;
    haptics.update('/music/song.flac');
    final heard = pulses.length;
    await Future<void>.delayed(const Duration(milliseconds: 700));
    expect(pulses.length, heard);
    // Going back to it doesn't read it again.
    haptics
      ..update(null)
      ..update('/music/song.flac');
    await Future<void>.delayed(const Duration(milliseconds: 700));
    expect(read, 1);
    haptics.dispose();
  });
}
