// From Mornye (rust_backend/crates/core/src/native_audio_features.rs),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder. Changed for NocTune:
// written in Dart, with an FFT of its own.

import 'dart:math';
import 'dart:typed_data';

import 'automix_analysis.dart';
import 'song_features.dart';

/// The rate of the mono 16-bit windows [describeSong] reads.
const songFeatureRate = 22050;

const _frame = 2048;
const _hop = 512;
const _bins = _frame ~/ 2 + 1;
const _binHz = songFeatureRate / _frame;
const _melBands = 40;

/// Frames quieter than this stay out of the spectral statistics.
const _silentDb = -60.0;

/// Less audible audio than this describes nothing reliably.
const _minAudibleSeconds = 3.0;

// Krumhansl-Kessler key profiles, tonic first.
const _majorProfile = [
  6.35, 2.23, 3.48, 2.33, 4.38, 4.09, 2.52, 5.19, 2.39, 3.66, 2.29, 2.88, //
];
const _minorProfile = [
  6.33, 2.68, 3.52, 5.38, 2.60, 3.53, 2.54, 4.75, 3.98, 2.69, 3.34, 3.17, //
];

/// Describes a song from one or two short [windows] of it, in the layout of
/// [SongFeatures]. Null means too little audible audio to describe.
Float32List? describeSong(List<Uint8List> windows) {
  final spectra = _Spectra();
  final tempos = <(double, double)>[];
  for (final window in windows) {
    final pcm = ByteData.sublistView(window);
    final samples = Float64List(window.length ~/ 2);
    for (var i = 0; i < samples.length; i++) {
      samples[i] = pcm.getInt16(2 * i, Endian.little) / 32768;
    }
    spectra.addWindow(samples);
    // The AutoMix beat grid runs at half this rate.
    final grid = analyzeAutoMixPcm(_halved(samples));
    if (grid.bpm > 0) tempos.add((grid.bpm, grid.confidence));
  }
  return spectra.finish(tempos, windows.length);
}

/// Averages sample pairs, a gentle low-pass before halving the rate.
Uint8List _halved(Float64List samples) {
  final data = ByteData(samples.length ~/ 2 * 2);
  for (var i = 0; i < samples.length ~/ 2; i++) {
    final value = (samples[2 * i] + samples[2 * i + 1]) * 0.5 * 32768;
    data.setInt16(2 * i, value.round().clamp(-32768, 32767), Endian.little);
  }
  return data.buffer.asUint8List();
}

double _mel(double hz) => 2595 * log(1 + hz / 700) / ln10;
double _hz(double mel) => 700 * (pow(10, mel / 2595) - 1).toDouble();

/// Triangular mel filters from 20 Hz to Nyquist, each as its first bin and
/// the weights from there.
final List<(int, List<double>)> _melFilters = () {
  final low = _mel(20), high = _mel(songFeatureRate / 2);
  final points = [
    for (var i = 0; i < _melBands + 2; i++)
      _hz(low + (high - low) * i / (_melBands + 1)),
  ];
  return [
    for (var band = 0; band < _melBands; band++)
      () {
        final left = points[band];
        final center = points[band + 1];
        final right = points[band + 2];
        final first = max((left / _binHz).ceil(), 1);
        final last = min((right / _binHz).floor(), _bins - 1);
        final weights = [
          for (var bin = first; bin <= max(last, first); bin++)
            max(
              0.0,
              bin * _binHz <= center
                  ? (bin * _binHz - left) / (center - left)
                  : (right - bin * _binHz) / (right - center),
            ),
        ];
        // A filter narrower than a bin still takes its nearest bin.
        return weights.every((weight) => weight == 0)
            ? ((center / _binHz).round(), const [1.0])
            : (first, weights);
      }(),
  ];
}();

final _hann = Float64List.fromList([
  for (var i = 0; i < _frame; i++) 0.5 - 0.5 * cos(2 * pi * i / _frame),
]);

/// Orthonormal DCT-II rows 1 to 13; row 0 is overall level.
final _dct = [
  for (var row = 1; row <= SongFeatures.mfccCount; row++)
    Float64List.fromList([
      for (var band = 0; band < _melBands; band++)
        sqrt(2 / _melBands) * cos(pi * row * (band + 0.5) / _melBands),
    ]),
];

final _cosines = Float64List.fromList([
  for (var i = 0; i < _frame ~/ 2; i++) cos(2 * pi * i / _frame),
]);
final _sines = Float64List.fromList([
  for (var i = 0; i < _frame ~/ 2; i++) -sin(2 * pi * i / _frame),
]);

/// A radix-2 FFT of [_frame] points, in place.
void _transform(Float64List re, Float64List im) {
  for (var i = 1, j = 0; i < _frame; i++) {
    var bit = _frame >> 1;
    for (; j & bit != 0; bit >>= 1) {
      j ^= bit;
    }
    j ^= bit;
    if (i < j) {
      final real = re[i], imaginary = im[i];
      re[i] = re[j];
      im[i] = im[j];
      re[j] = real;
      im[j] = imaginary;
    }
  }
  for (var size = 2; size <= _frame; size <<= 1) {
    final half = size >> 1, step = _frame ~/ size;
    for (var start = 0; start < _frame; start += size) {
      for (var k = 0; k < half; k++) {
        final c = _cosines[k * step], s = _sines[k * step];
        final a = start + k, b = a + half;
        final real = re[b] * c - im[b] * s;
        final imaginary = re[b] * s + im[b] * c;
        re[b] = re[a] - real;
        im[b] = im[a] - imaginary;
        re[a] += real;
        im[a] += imaginary;
      }
    }
  }
}

class _Spectra {
  double _seconds = 0, _rolloff = 0, _flatness = 0, _flux = 0;
  int _onsets = 0;
  final _loudness = <double>[], _centroid = <double>[];
  final _bands = Float64List(3);
  final _mfcc = Float64List(SongFeatures.mfccCount);
  final _mfccSquares = Float64List(SongFeatures.mfccCount);
  final _chroma = Float64List(12);

  void addWindow(Float64List samples) {
    _seconds += samples.length / songFeatureRate;
    final re = Float64List(_frame), im = Float64List(_frame);
    final power = Float64List(_bins), magnitudes = Float64List(_bins);
    // Log-compressed magnitudes of this frame and the one before.
    var current = Float64List(_bins), previous = Float64List(_bins);
    final flux = <double>[];
    for (var start = 0; start + _frame <= samples.length; start += _hop) {
      var squares = 0.0;
      for (var i = 0; i < _frame; i++) {
        final value = samples[start + i];
        squares += value * value;
        re[i] = value * _hann[i];
      }
      im.fillRange(0, _frame, 0);
      _transform(re, im);
      var rise = 0.0;
      for (var bin = 0; bin < _bins; bin++) {
        final p = re[bin] * re[bin] + im[bin] * im[bin];
        final m = sqrt(p);
        power[bin] = p;
        magnitudes[bin] = m;
        // About the amplitude of a sine at this bin, compressed.
        current[bin] = log(1 + 100 * m * 4 / _frame);
        rise += max(0, current[bin] - previous[bin]);
      }
      rise /= _bins;
      (current, previous) = (previous, current);
      // The first frame rises from nothing.
      flux.add(start == 0 ? 0 : rise);
      final db = 20 * log(max(sqrt(squares / _frame), 1e-9)) / ln10;
      if (db < _silentDb) continue;
      _loudness.add(db);
      _flux += rise;
      _describe(power, magnitudes);
    }
    _onsets += _countOnsets(flux);
  }

  void _describe(Float64List power, Float64List magnitudes) {
    var total = 0.0, totalMagnitudes = 0.0;
    for (var bin = 1; bin < _bins; bin++) {
      total += power[bin];
      totalMagnitudes += magnitudes[bin];
    }
    if (total <= 1e-12) return;
    // Brightness weighs magnitudes, as power would let the bass decide.
    final mean = total / (_bins - 1), floor = mean * 1e-10;
    var weighted = 0.0, cumulative = 0.0, logs = 0.0, peak = 0.0;
    double? rolloff;
    for (var bin = 1; bin < _bins; bin++) {
      final frequency = bin * _binHz, value = power[bin];
      weighted += frequency * magnitudes[bin];
      cumulative += magnitudes[bin];
      if (rolloff == null && cumulative >= 0.85 * totalMagnitudes) {
        rolloff = frequency;
      }
      _bands[frequency < 250
              ? 0
              : frequency < 4000
              ? 1
              : 2] +=
          value;
      logs += log(value + floor);
      peak = max(peak, value);
    }
    _centroid.add(weighted / totalMagnitudes);
    _rolloff += rolloff ?? 0;
    _flatness += min(1, exp(logs / (_bins - 1)) / mean);

    final logMel = Float64List(_melBands);
    for (final (band, (first, weights)) in _melFilters.indexed) {
      var energy = 0.0;
      for (var i = 0; i < weights.length; i++) {
        energy += weights[i] * power[first + i];
      }
      logMel[band] = log(energy + 1e-10);
    }
    for (final (row, factors) in _dct.indexed) {
      var coefficient = 0.0;
      for (var band = 0; band < _melBands; band++) {
        coefficient += factors[band] * logMel[band];
      }
      _mfcc[row] += coefficient;
      _mfccSquares[row] += coefficient * coefficient;
    }

    // Pitch classes of the spectral peaks, their frequencies refined by
    // parabolic interpolation, between 80 Hz and 5 kHz.
    final chroma = Float64List(12);
    for (var bin = 80 ~/ _binHz; bin < 5000 ~/ _binHz; bin++) {
      final value = power[bin];
      if (value < peak * 1e-4 ||
          value < power[bin - 1] ||
          value <= power[bin + 1]) {
        continue;
      }
      final left = log(power[bin - 1] + 1e-20);
      final center = log(value + 1e-20);
      final right = log(power[bin + 1] + 1e-20);
      final curvature = left - 2 * center + right;
      final offset = curvature < 0
          ? (0.5 * (left - right) / curvature).clamp(-0.5, 0.5)
          : 0.0;
      final note = 69 + 12 * log((bin + offset) * _binHz / 440) / ln2;
      chroma[note.round() % 12] += magnitudes[bin];
    }
    final strongest = chroma.reduce(max);
    if (strongest > 0) {
      for (var i = 0; i < 12; i++) {
        _chroma[i] += chroma[i] / strongest;
      }
    }
  }

  Float32List? finish(List<(double, double)> tempos, int windows) {
    final frames = _loudness.length, count = _centroid.length;
    if (count == 0 || frames * _hop / songFeatureRate < _minAudibleSeconds) {
      return null;
    }
    final (loudness, loudnessSpread) = _meanSpread(_loudness);
    final (centroid, centroidSpread) = _meanSpread(_centroid);
    final bandTotal = max(_bands[0] + _bands[1] + _bands[2], 1e-12);
    final (key, major, keyStrength) = _estimateKey(_chroma);
    final (tempo, tempoConfidence) = _combineTempos(tempos, windows);
    return Float32List.fromList([
      tempo,
      tempoConfidence,
      loudness,
      loudnessSpread,
      centroid,
      centroidSpread,
      _rolloff / count,
      _flatness / count,
      _onsets / max(_seconds, 1),
      _flux / frames,
      for (final band in _bands) band / bandTotal,
      key.toDouble(),
      major ? 1 : 0,
      keyStrength,
      for (final sum in _mfcc) sum / count,
      for (var i = 0; i < SongFeatures.mfccCount; i++)
        sqrt(max(0, _mfccSquares[i] / count - pow(_mfcc[i] / count, 2))),
    ]);
  }
}

(double, double) _meanSpread(List<double> values) {
  final mean = values.reduce((a, b) => a + b) / values.length;
  final squares = values.fold(0.0, (sum, v) => sum + (v - mean) * (v - mean));
  return (mean, sqrt(squares / values.length));
}

/// Local spectral flux peaks that stand out from their surroundings, at
/// least four frames (93 ms) apart.
int _countOnsets(List<double> flux) {
  const radius = 3, context = 16, floor = 0.002;
  var onsets = 0;
  int? last;
  for (final (index, value) in flux.indexed) {
    if (value < floor) continue;
    final near = flux.sublist(
      max(0, index - radius),
      min(flux.length, index + radius + 1),
    );
    if (near.any((other) => other > value)) continue;
    final around = flux.sublist(
      max(0, index - context),
      min(flux.length, index + context + 1),
    );
    final local = around.reduce((a, b) => a + b) / around.length;
    if (value < 1.5 * local || (last != null && index - last <= radius)) {
      continue;
    }
    onsets++;
    last = index;
  }
  return onsets;
}

/// The key whose Krumhansl-Kessler profile correlates best with [chroma]:
/// its tonic, whether it is major, and how well (-1 to 1).
(int, bool, double) _estimateKey(List<double> chroma) {
  final meanChroma = chroma.reduce((a, b) => a + b) / 12;
  var best = (0, true, double.negativeInfinity);
  for (var tonic = 0; tonic < 12; tonic++) {
    for (final (major, profile) in const [
      (true, _majorProfile),
      (false, _minorProfile),
    ]) {
      final meanProfile = profile.reduce((a, b) => a + b) / 12;
      var dot = 0.0, left = 0.0, right = 0.0;
      for (var pitch = 0; pitch < 12; pitch++) {
        final a = chroma[pitch] - meanChroma;
        final b = profile[(pitch + 12 - tonic) % 12] - meanProfile;
        dot += a * b;
        left += a * a;
        right += b * b;
      }
      final strength = dot / max(sqrt(left * right), 1e-12);
      if (strength > best.$3) best = (tonic, major, strength);
    }
  }
  return best;
}

/// One tempo for the song: windows that agree reinforce each other; a
/// disagreement keeps the surer one at reduced confidence.
(double, double) _combineTempos(List<(double, double)> tempos, int windows) {
  if (tempos.isEmpty) return (0, 0);
  if (tempos.length == 1) {
    final (bpm, confidence) = tempos.single;
    return (bpm, windows > 1 ? confidence * 0.8 : confidence);
  }
  final firstIsSurer = tempos[0].$2 >= tempos[1].$2;
  final best = tempos[firstIsSurer ? 0 : 1];
  final other = tempos[firstIsSurer ? 1 : 0];
  if ((other.$1 / best.$1 - 1).abs() >= 0.03) return (best.$1, best.$2 * 0.8);
  final weight = max(best.$2 + other.$2, 1e-9);
  return ((best.$1 * best.$2 + other.$1 * other.$2) / weight, best.$2);
}
