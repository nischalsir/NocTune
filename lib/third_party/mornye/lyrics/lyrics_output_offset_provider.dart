// From Mornye (lib/providers/lyrics_output_offset_provider.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder. Changed for NocTune:
// the timing for every output is one of NocTune's lyrics settings, and the timings are read before the app starts.

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../features/lyrics/lyrics_settings.dart';
import 'lyrics_output.dart';

/// Where each audio output's own lyrics timing is kept: one JSON object of
/// `{"<output key>": [offsetMs, "<type>", "<name>"]}`, oldest edit first.
const String kLyricsOutputOffsetsKey = 'lyrics_output_offsets_v1';

/// Most outputs that keep their own timing; past it the one set longest ago
/// gives its timing up.
const int kMaxLyricsOutputOffsets = 50;

/// [value] within what the timing of every song allows.
int normalizeLyricsOffsetMs(num? value) => value != null && value.isFinite
    ? value.round().clamp(
        -LyricsSettings.maxOffsetMs,
        LyricsSettings.maxOffsetMs,
      )
    : 0;

/// An output's own lyrics timing, with the output it was set on.
@immutable
class LyricsOutputOffset {
  const LyricsOutputOffset(this.output, this.offsetMs);

  final LyricsOutput output;
  final int offsetMs;

  @override
  bool operator ==(Object other) =>
      other is LyricsOutputOffset &&
      other.output == output &&
      other.offsetMs == offsetMs;

  @override
  int get hashCode => Object.hash(output, offsetMs);
}

/// Parses the stored timings, skipping anything damaged.
Map<String, LyricsOutputOffset> decodeLyricsOutputOffsets(String? raw) {
  if (raw == null || raw.isEmpty) return const {};
  try {
    final json = jsonDecode(raw);
    if (json is! Map) return const {};
    final offsets = <String, LyricsOutputOffset>{};
    for (final MapEntry(:key, :value) in json.entries) {
      if (key is! String || value is! List || value.length < 3) continue;
      final [ms, type, name, ...] = value;
      if (ms is! num || type is! String || name is! String) continue;
      final output = LyricsOutput(type, name);
      if (output.key != key) continue;
      offsets[key] = LyricsOutputOffset(output, normalizeLyricsOffsetMs(ms));
    }
    return offsets;
  } on FormatException {
    return const {};
  }
}

String _encode(Map<String, LyricsOutputOffset> offsets) => jsonEncode({
  for (final MapEntry(:key, :value) in offsets.entries)
    key: [value.offsetMs, value.output.type, value.output.name],
});

/// Each audio output's own lyrics timing, for a car or speaker whose sound
/// arrives later than the phone's. It belongs to this device and never
/// syncs. An output without one follows the app-wide timing.
class LyricsOutputOffsetsNotifier
    extends Notifier<Map<String, LyricsOutputOffset>> {
  @override
  Map<String, LyricsOutputOffset> build() => decodeLyricsOutputOffsets(
    ref.watch(sharedPreferencesProvider).getString(kLyricsOutputOffsetsKey),
  );

  void _save() {
    final prefs = ref.read(sharedPreferencesProvider);
    if (state.isEmpty) {
      prefs.remove(kLyricsOutputOffsetsKey);
    } else {
      prefs.setString(kLyricsOutputOffsetsKey, _encode(state));
    }
  }

  /// Sets [output]'s own timing. The app-wide timing's value stores nothing,
  /// since the output follows it anyway.
  void setOffsetMs(LyricsOutput output, int value) {
    final offsetMs = normalizeLyricsOffsetMs(value);
    // Set last, so the output set longest ago is first to give way.
    final next = {...state}..remove(output.key);
    if (offsetMs != ref.read(lyricsSettingsProvider).lyricsOffsetMs) {
      next[output.key] = LyricsOutputOffset(output, offsetMs);
    }
    while (next.length > kMaxLyricsOutputOffsets) {
      next.remove(next.keys.first);
    }
    state = Map.unmodifiable(next);
    _save();
  }

  /// Forgets the timing kept under [key]; its output follows the app-wide
  /// timing again.
  void forget(String key) {
    state = Map.unmodifiable({...state}..remove(key));
    _save();
  }
}

final lyricsOutputOffsetsProvider =
    NotifierProvider<
      LyricsOutputOffsetsNotifier,
      Map<String, LyricsOutputOffset>
    >(LyricsOutputOffsetsNotifier.new);

/// What [lyricsOutputProvider] follows: the app's output watcher, or a
/// test's own.
final lyricsOutputSourceProvider = Provider<ValueListenable<LyricsOutput?>>(
  (ref) => LyricsOutputWatcher.instance.current,
);

/// The audio output music plays on now; null where it is not known, such
/// as on a computer.
final lyricsOutputProvider =
    NotifierProvider<LyricsOutputNotifier, LyricsOutput?>(
      LyricsOutputNotifier.new,
    );

class LyricsOutputNotifier extends Notifier<LyricsOutput?> {
  @override
  LyricsOutput? build() {
    final source = ref.watch(lyricsOutputSourceProvider);
    void changed() => state = source.value;
    source.addListener(changed);
    ref.onDispose(() => source.removeListener(changed));
    return source.value;
  }
}

/// The lyrics timing of every song on the output playing now: the output's
/// own, else the app-wide timing.
final lyricsOutputOffsetMsProvider = Provider<int>((ref) {
  final appOffsetMs = ref.watch(
    lyricsSettingsProvider.select((settings) => settings.lyricsOffsetMs),
  );
  final output = ref.watch(lyricsOutputProvider);
  if (output == null) return appOffsetMs;
  return ref.watch(
        lyricsOutputOffsetsProvider.select(
          (offsets) => offsets[output.key]?.offsetMs,
        ),
      ) ??
      appOffsetMs;
});
