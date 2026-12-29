// From Mornye (rust_backend/crates/core/src/music_signature/tests.rs),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune: written in Dart.

import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/third_party/mornye/music_signature.dart';

const _rate = signatureSampleRate;

/// Short tone bursts with a smooth envelope, one per second, centered at half
/// a second past each second. A steady tone has no peak in time.
Int16List _bursts(double hz, int seconds) {
  const length = 0.3 * _rate;
  return Int16List.fromList([
    for (var i = 0; i < seconds * _rate; i++)
      switch (i % _rate - 0.35 * _rate) {
        final at when at >= 0 && at < length =>
          ((0.5 - 0.5 * math.cos(2 * math.pi * at / length)) *
                  math.sin(2 * math.pi * hz * i / _rate) *
                  12000)
              .round(),
        _ => 0,
      },
  ]);
}

SignaturePeak _peak(int pass) => SignaturePeak(pass, 0x1234, 0x0ABC);

MusicSignature _of(Map<int, List<SignaturePeak>> bands, {int samples = 0}) =>
    MusicSignature(samples, [for (var i = 0; i < 4; i++) bands[i] ?? const []]);

/// Reads a container back, checking its header and checksum.
(int, List<(int, List<int>)>) _decode(Uint8List bytes) {
  final data = ByteData.sublistView(bytes);
  int u32(int at) => data.getUint32(at, Endian.little);
  expect(u32(0), 0xCAFE2580);
  expect(u32(4), crc32(bytes.sublist(8)));
  expect(u32(8), bytes.length - 48);
  expect(u32(12), 0x94119C00);
  expect(bytes.sublist(16, 28), everyElement(0));
  expect(u32(28), 3 << 27);
  expect(bytes.sublist(32, 40), everyElement(0));
  expect(u32(44), (15 << 19) + 0x40000);
  expect(u32(48), 0x40000000);
  expect(u32(52), u32(8));
  final entries = <(int, List<int>)>[];
  var at = 56;
  while (at < bytes.length) {
    final length = u32(at + 4);
    entries.add((u32(at), bytes.sublist(at + 8, at + 8 + length)));
    at += 8 + (length + 3) ~/ 4 * 4;
  }
  expect(at, bytes.length);
  return (u32(40) - 3840, entries);
}

void main() {
  test('crc32 matches zlib', () {
    expect(crc32(const []), 0);
    expect(crc32(utf8.encode('123456789')), 0xCBF43926);
    expect(
      crc32(utf8.encode('The quick brown fox jumps over the lazy dog')),
      0x414FA339,
    );
  });

  test('header and bands follow the container layout', () {
    final bytes = _of({
      0: [_peak(0), _peak(2)],
      2: [_peak(7)],
    }, samples: 64000).encode();
    final (samples, entries) = _decode(bytes);
    expect(samples, 64000);
    expect([for (final (tag, _) in entries) tag], [0x60030040, 0x60030042]);
    // Ten bytes of peaks pad to twelve; five pad to eight.
    expect(bytes.length, 48 + 8 + (8 + 12) + (8 + 8));
    expect(entries[0].$2, [
      0,
      0x34,
      0x12,
      0xBC,
      0x0A,
      2,
      0x34,
      0x12,
      0xBC,
      0x0A,
    ]);
    expect(entries[1].$2, hasLength(5));

    final empty = _of({}).encode();
    expect(empty.length, 48 + 8);
    expect(_decode(empty).$2, isEmpty);
  });

  test('large gaps are written with the absolute pass', () {
    const rest = [0x34, 0x12, 0xBC, 0x0A];
    final (_, entries) = _decode(
      _of({
        1: [_peak(3), _peak(257), _peak(258), _peak(1000)],
      }).encode(),
    );
    expect(entries.single.$2, [
      ...[3, ...rest],
      ...[254, ...rest],
      ...[1, ...rest],
      ...[0xFF, 0xE8, 0x03, 0, 0],
      ...[0, ...rest],
    ]);
  });

  test('tone bursts land in their band at their frequency', () {
    for (final (hz, band) in [
      (400.0, 0),
      (1000.0, 1),
      (2500.0, 2),
      (4500.0, 3),
    ]) {
      final found = signatureOf(_bursts(hz, 4));
      expect(found.sampleCount, 4 * _rate);
      for (final (index, peaks) in found.bands.indexed) {
        if (index != band) expect(peaks, isEmpty, reason: '$hz in $index');
      }
      final peaks = found.bands[band];
      expect(peaks.length, inInclusiveRange(2, 4));
      for (final (second, peak) in peaks.indexed) {
        expect(peak.hz, closeTo(hz, _rate / 2048));
        final pass = ((second + 0.5) * _rate + 1024) / 128 - 1;
        expect(peak.pass, closeTo(pass, 3.5));
      }
    }
  });

  test('silence, steady tones and tones out of the bands have no peaks', () {
    expect(signatureOf(Int16List(4 * _rate)).peakCount, 0);
    expect(signatureOf(_bursts(150, 4)).peakCount, 0);
    expect(signatureOf(_bursts(7000, 4)).peakCount, 0);
    final steady = Int16List.fromList([
      for (var i = 0; i < 4 * _rate; i++)
        (math.sin(2 * math.pi * 1000 * i / _rate) * 12000).toInt(),
    ]);
    expect(signatureOf(steady).peakCount, 0);
  });

  test('reads twelve seconds at most, and whole hops only', () {
    final random = math.Random(7);
    final noisy = Int16List.fromList([
      for (var i = 0; i < 14 * _rate; i++)
        ((random.nextDouble() - 0.5) * 6000 +
                math.sin(2 * math.pi * 700 * i / _rate) *
                    math.sin(math.pi * i / _rate) *
                    10000)
            .toInt(),
    ]);
    final all = signatureOf(noisy);
    expect(all.sampleCount, 12 * _rate);
    expect(all.length, const Duration(seconds: 12));
    expect(
      all.dataUri,
      signatureOf(Int16List.sublistView(noisy, 0, 12 * _rate)).dataUri,
    );
    expect(all.peakCount, greaterThan(0));
    expect(signatureOf(Int16List.sublistView(noisy, 0, 1000)).sampleCount, 896);
  });
}
