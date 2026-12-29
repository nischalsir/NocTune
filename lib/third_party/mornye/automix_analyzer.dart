// From Mornye (lib/services/automix_analyzer.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder. Changed for NocTune:
// Android decodes the window straight to memory, with the player's decoder.

import 'package:flutter/foundation.dart';

import 'automix_analysis.dart';
import 'automix_options.dart';

/// Decodes [seconds] of the song at [uri] from [offset] seconds on to 16-bit
/// mono at 11025 Hz. Null where it can't be read.
typedef MixWindowReader = Future<Uint8List?> Function(
  String uri,
  double offset,
  double seconds,
);

/// Only short head/tail windows are decoded, and only the beats found in them
/// are kept, in memory.
class AutoMixAnalyzer {
  AutoMixAnalyzer(this._read);

  final MixWindowReader _read;

  static const windowSeconds = 24.0;
  final _cache = <String, AutoMixBeatGrid>{};

  /// Retry nearby windows only when the first grid is uncertain. Agreement
  /// with its tempo and phase is required before extrapolating back into the
  /// actual transition window, so a later tempo change cannot move its cue.
  /// [matching] sets how uncertain the nearby window itself may be.
  Future<AutoMixBeatGrid?> analyzeTransition(
    String uri, {
    double offset = 0,
    AutoMixMatching matching = AutoMixMatching.standard,
  }) async {
    final first = await analyze(uri, offset: offset);
    if (first == null || first.reliable) return first;
    if (first.bpm < 60 || first.bpm > 180 || first.confidence < 0.25) {
      return first;
    }
    final attempted = <double>{offset};
    for (final distance in [6.0, 12.0]) {
      final nearby = offset > 0
          ? (offset - distance).clamp(0.0, offset)
          : distance;
      if (!attempted.add(nearby)) continue;
      final candidate = await analyze(uri, offset: nearby);
      if (candidate == null || !candidate.confirms(matching)) continue;
      if ((candidate.bpm / first.bpm - 1).abs() > 0.02) continue;
      final phase = candidate.phase + nearby - offset;
      // Check both edges. A coincident first beat with a drifting tempo must
      // not be promoted to a reliable grid across the rest of the window.
      double errorAt(double time) {
        final predicted =
            phase +
            ((time - phase) / candidate.period).round() * candidate.period;
        final measured =
            first.phase +
            ((time - first.phase) / first.period).round() * first.period;
        final difference = predicted - measured;
        return (difference - (difference / first.period).round() * first.period)
            .abs();
      }

      if (errorAt(first.phase) > 0.04 ||
          errorAt(first.beatAtOrAfter(windowSeconds - 1)) > 0.04) {
        continue;
      }
      return AutoMixBeatGrid(
        bpm: candidate.bpm,
        phase: phase,
        confidence: candidate.confidence,
        firstSound: first.firstSound,
        confirmed: true,
      );
    }
    return first;
  }

  Future<AutoMixBeatGrid?> analyze(String uri, {double offset = 0}) async {
    final key = '$uri:$offset';
    final cached = _cache.remove(key);
    if (cached != null) return _cache[key] = cached;
    final window = await _read(uri, offset, windowSeconds);
    if (window == null) return null;
    final grid = await compute(analyzeAutoMixPcm, window);
    _cache[key] = grid;
    while (_cache.length > 16) {
      _cache.remove(_cache.keys.first);
    }
    return grid;
  }
}
