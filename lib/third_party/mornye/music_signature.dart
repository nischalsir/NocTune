// From Mornye (rust_backend/crates/core/src/music_signature.rs),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder. Changed for NocTune:
// written in Dart.

import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

/// Fingerprints for recognizing a song heard through the microphone: the
/// spectral peaks of 16 kHz mono audio in four bands, packed the way Shazam's
/// service reads them. The audio itself is not in them.
const signatureSampleRate = 16000;

/// The service reads twelve seconds at most.
const maxSignatureSamples = signatureSampleRate * 12;

const _hop = 128;
const _window = 2048;
const _bins = _window ~/ 2 + 1;

/// Frames kept for the look back and look ahead of the peak tests.
const _history = 256;

/// A frame is tested for peaks once later frames have spread over it.
const _peakDelay = 46;
const _spreadDelay = 49;
const _minEnergy = 1 / 64;
const _neighborBins = [-10, -7, -4, -3, 1, 2, 5, 8];
const _neighborFrames = [
  -53, -45, 165, 172, 179, 186, 193, 200, 214, 221, 228, 235, 242, 249, //
];

/// Spread frames that each new frame also raises, counted back from it.
const _spreadBack = [1, 3, 6];

/// Band edges in Hz; peaks outside them are not sent.
const _bands = [(250, 520), (520, 1450), (1450, 3500), (3500, 5500)];

/// Hz per unit of a peak's corrected bin (64 steps per FFT bin).
const _hzPerCorrectedBin = signatureSampleRate / 2 / 1024 / 64;

class SignaturePeak {
  const SignaturePeak(this.pass, this.magnitude, this.correctedBin);

  /// The hop the peak belongs to, counted from the first tested frame.
  final int pass;
  final int magnitude;

  /// The FFT bin times 64, refined between bins by a parabola.
  final int correctedBin;

  double get hz => correctedBin * _hzPerCorrectedBin;
}

class MusicSignature {
  MusicSignature(this.sampleCount, this.bands);

  final int sampleCount;

  /// The peaks of each band, in the order they were heard.
  final List<List<SignaturePeak>> bands;

  int get peakCount => bands.fold(0, (sum, peaks) => sum + peaks.length);

  Duration get length =>
      Duration(milliseconds: sampleCount * 1000 ~/ signatureSampleRate);

  /// A 48 byte header, a contents tag, then one tag, length and value for
  /// each band that has peaks.
  Uint8List encode() {
    final contents = BytesBuilder();
    for (final (band, peaks) in bands.indexed) {
      if (peaks.isEmpty) continue;
      final payload = _encodePeaks(peaks);
      contents
        ..add(_u32(0x60030040 + band))
        ..add(_u32(payload.length))
        ..add(payload)
        ..add(Uint8List(-payload.length % 4));
    }
    final size = contents.length + 8;
    final out =
        (BytesBuilder()
              ..add(_u32(0xCAFE2580))
              ..add(_u32(0))
              ..add(_u32(size))
              ..add(_u32(0x94119C00))
              ..add(Uint8List(12))
              ..add(_u32(3 << 27))
              ..add(Uint8List(8))
              // A quarter second of lead in is expected on top.
              ..add(_u32(sampleCount + signatureSampleRate * 24 ~/ 100))
              ..add(_u32((15 << 19) + 0x40000))
              ..add(_u32(0x40000000))
              ..add(_u32(size))
              ..add(contents.takeBytes()))
            .takeBytes();
    out.setRange(4, 8, _u32(crc32(Uint8List.sublistView(out, 8))));
    return out;
  }

  String get dataUri =>
      'data:audio/vnd.shazam.sig;base64,${base64Encode(encode())}';
}

/// Each peak is a pass delta byte, its magnitude and its corrected bin. A
/// delta of 255 or more is written as 0xFF and the absolute pass, after which
/// the peak's own delta is 0.
Uint8List _encodePeaks(List<SignaturePeak> peaks) {
  final out = BytesBuilder();
  var pass = 0;
  for (final peak in peaks) {
    if (peak.pass - pass >= 255) {
      out
        ..addByte(0xFF)
        ..add(_u32(peak.pass));
      pass = peak.pass;
    }
    out
      ..addByte(peak.pass - pass)
      ..addByte(peak.magnitude & 0xFF)
      ..addByte(peak.magnitude >> 8)
      ..addByte(peak.correctedBin & 0xFF)
      ..addByte(peak.correctedBin >> 8);
    pass = peak.pass;
  }
  return out.takeBytes();
}

Uint8List _u32(int value) =>
    Uint8List(4)..buffer.asByteData().setUint32(0, value, Endian.little);

/// The zlib CRC32.
int crc32(List<int> bytes) {
  var crc = 0xFFFFFFFF;
  for (final byte in bytes) {
    crc ^= byte;
    for (var i = 0; i < 8; i++) {
      crc = (crc >> 1) ^ (crc.isOdd ? 0xEDB88320 : 0);
    }
  }
  return crc ^ 0xFFFFFFFF;
}

/// Fingerprints 16 kHz mono [samples], twelve seconds of them at most; a
/// trailing partial hop is ignored.
MusicSignature signatureOf(Int16List samples) {
  final generator = _Generator();
  final end = math.min(samples.length, maxSignatureSamples);
  for (var start = 0; start + _hop <= end; start += _hop) {
    generator.pushHop(samples, start);
  }
  return MusicSignature(generator.sampleCount, generator.peaks);
}

class _Generator {
  final _samples = Float64List(_window);
  var _sampleCursor = 0;

  /// Power spectra of the latest frames, the oldest overwritten first.
  final _spectra = [for (var i = 0; i < _history; i++) Float64List(_bins)];

  /// The same frames after spreading each peak over nearby bins and frames.
  final _spread = [for (var i = 0; i < _history; i++) Float64List(_bins)];
  var _cursor = 0;
  var _frames = 0;
  final _fft = _Fft(_window);
  final _weights = Float64List.fromList([
    for (var i = 0; i < _window; i++)
      0.5 - 0.5 * math.cos(2 * math.pi * (i + 1) / (_window + 1)),
  ]);
  final _re = Float64List(_window);
  final _im = Float64List(_window);

  var sampleCount = 0;
  final peaks = [for (final _ in _bands) <SignaturePeak>[]];

  int _frame(int back) => (_cursor + back) % _history;

  void pushHop(Int16List samples, int start) {
    for (var i = 0; i < _hop; i++) {
      _samples[_sampleCursor] = samples[start + i].toDouble();
      _sampleCursor = (_sampleCursor + 1) % _window;
    }
    sampleCount += _hop;
    _transform();
    _spreadLatest();
    _cursor = (_cursor + 1) % _history;
    _frames++;
    if (_frames >= _peakDelay) _findPeaks();
  }

  /// Turns the latest 2048 samples, oldest first, into a power spectrum.
  void _transform() {
    for (var i = 0; i < _window; i++) {
      _re[i] = _samples[(_sampleCursor + i) % _window] * _weights[i];
      _im[i] = 0;
    }
    _fft.transform(_re, _im);
    final spectrum = _spectra[_cursor];
    for (var bin = 0; bin < _bins; bin++) {
      final power = (_re[bin] * _re[bin] + _im[bin] * _im[bin]) / (1 << 17);
      spectrum[bin] = math.max(power, 1e-10);
    }
  }

  /// Spreads the new spectrum over the next two bins, then raises three
  /// earlier spread frames to it, so a peak must beat its surroundings.
  void _spreadLatest() {
    final current = _spread[_cursor]..setAll(0, _spectra[_cursor]);
    for (var bin = 0; bin < _bins - 2; bin++) {
      current[bin] = math.max(
        current[bin],
        math.max(current[bin + 1], current[bin + 2]),
      );
    }
    for (final back in _spreadBack) {
      final earlier = _spread[_frame(-back)];
      for (var bin = 0; bin < _bins; bin++) {
        if (current[bin] > earlier[bin]) earlier[bin] = current[bin];
      }
    }
  }

  static double _magnitude(double value) =>
      math.log(math.max(value, _minEnergy)) * 1477.3 + 6144;

  void _findPeaks() {
    // The cursor already points past the newest frame.
    final spectrum = _spectra[_frame(-_peakDelay)];
    final spread = _spread[_frame(-_spreadDelay)];
    final around = [
      for (final offset in _neighborFrames) _spread[_frame(offset)],
    ];
    final pass = _frames - _peakDelay;
    for (var bin = 10; bin <= 1014; bin++) {
      final energy = spectrum[bin];
      if (energy < _minEnergy || energy < spread[bin - 1]) continue;
      if (_neighborBins.any((offset) => energy <= spread[bin + offset])) {
        continue;
      }
      if (around.any((frame) => energy <= frame[bin - 1])) continue;
      final before = _magnitude(spectrum[bin - 1]);
      final peak = _magnitude(energy);
      final after = _magnitude(spectrum[bin + 1]);
      final curvature = 2 * peak - before - after;
      if (curvature <= 0) continue;
      final corrected = bin * 64 + (after - before) * 32 / curvature;
      final hz = corrected * _hzPerCorrectedBin;
      final band = _bands.indexWhere(
        (edges) => hz >= edges.$1 && hz < edges.$2,
      );
      if (band < 0) continue;
      peaks[band].add(
        SignaturePeak(
          pass,
          peak.toInt().clamp(0, 0xFFFF),
          corrected.toInt().clamp(0, 0xFFFF),
        ),
      );
    }
  }
}

/// An in-place radix-2 Fourier transform of [size], a power of two.
class _Fft {
  _Fft(this.size)
    : _cos = Float64List(size ~/ 2),
      _sin = Float64List(size ~/ 2) {
    for (var i = 0; i < size ~/ 2; i++) {
      _cos[i] = math.cos(2 * math.pi * i / size);
      _sin[i] = -math.sin(2 * math.pi * i / size);
    }
  }

  final int size;
  final Float64List _cos;
  final Float64List _sin;

  void transform(Float64List re, Float64List im) {
    for (var i = 1, j = 0; i < size; i++) {
      var bit = size >> 1;
      for (; j & bit != 0; bit >>= 1) {
        j ^= bit;
      }
      j ^= bit;
      if (i < j) {
        final (r, m) = (re[i], im[i]);
        re[i] = re[j];
        im[i] = im[j];
        re[j] = r;
        im[j] = m;
      }
    }
    for (var length = 2; length <= size; length <<= 1) {
      final half = length >> 1;
      final step = size ~/ length;
      for (var start = 0; start < size; start += length) {
        for (var k = 0; k < half; k++) {
          final (c, s) = (_cos[k * step], _sin[k * step]);
          final (a, b) = (start + k, start + k + half);
          final r = re[b] * c - im[b] * s;
          final m = re[b] * s + im[b] * c;
          re[b] = re[a] - r;
          im[b] = im[a] - m;
          re[a] += r;
          im[a] += m;
        }
      }
    }
  }
}
