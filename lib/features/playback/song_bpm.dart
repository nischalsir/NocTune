// Parts from Mornye. See lib/third_party/mornye/LICENSE. Changed for NocTune:
// Android decodes the parts of a song straight to memory.

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../third_party/mornye/song_tempo_estimate.dart';
import 'analysis/audio_analysis.dart';
import 'playback_mapping.dart';

/// The slowest and fastest tempo a song can be said to have.
const minSongBpm = 20;
const maxSongBpm = 400;

/// The songs whose beats a minute the listener tapped, by where they are.
class SongBpms extends Notifier<Map<String, int>> {
  static const _key = 'song_bpms';

  @override
  Map<String, int> build() {
    final saved = ref.watch(sharedPreferencesProvider).getString(_key);
    if (saved == null) return const {};
    return {
      for (final MapEntry(:key, :value)
          in (jsonDecode(saved) as Map<String, Object?>).entries)
        if (value is int && value >= minSongBpm && value <= maxSongBpm)
          key: value,
    };
  }

  void set(String id, int bpm) {
    state = {...state, id: bpm};
    ref.read(sharedPreferencesProvider).setString(_key, jsonEncode(state));
  }
}

final songBpmsProvider = NotifierProvider<SongBpms, Map<String, int>>(
  SongBpms.new,
);

/// The playing song, where it is on this phone and its beats can be found.
final playingBpmSongProvider = Provider<String?>((ref) {
  final item = ref.watch(currentMediaItemProvider).value;
  return item?.extras?[kTrackIdExtra] == null ? null : item!.id;
});

/// Where the parts start, in seconds, past most intros.
List<double> bpmPartOffsets(Duration? duration) {
  final seconds = (duration?.inMilliseconds ?? 0) / 1000;
  if (seconds <= 0) return const [30, 75, 120];
  if (seconds < songTempoWindowSeconds * 2) return const [0];
  return [
    for (final share in const [0.2, 0.45, 0.75]) seconds * share,
  ];
}

/// The playing song's tempo from its tags or else its sound, in whole beats
/// a minute. Null for one from the internet or without a steady beat.
final measuredBpmProvider = FutureProvider.autoDispose<int?>((ref) async {
  // Weaker pulses are more often noise than a beat to follow.
  const minimumStrength = 0.08;
  final uri = ref.watch(playingBpmSongProvider);
  if (uri == null || defaultTargetPlatform != TargetPlatform.android) {
    return null;
  }
  final service = ref.watch(audioAnalysisServiceProvider);
  final item = ref.read(currentMediaItemProvider).value!;
  final tag = (await service.gainTags(mediaItemToTrack(item)))['bpm'];
  final tagged = tag is String ? double.tryParse(tag.trim())?.round() : null;
  if (tagged != null && tagged >= minSongBpm && tagged <= maxSongBpm) {
    return tagged;
  }
  final parts = <Uint8List>[];
  for (final offset in bpmPartOffsets(item.duration)) {
    if (!ref.mounted) return null;
    final part = await service.window(
      uri,
      offset,
      songTempoWindowSeconds.toDouble(),
    );
    if (part != null) parts.add(part);
  }
  if (parts.isEmpty || !ref.mounted) return null;
  final tempo = await compute(estimateSongTempo, parts);
  if (!ref.mounted) return null;
  final found = tempo != null && tempo.strength >= minimumStrength;
  // It is not measured again while the app runs.
  if (found) ref.keepAlive();
  return found ? tempo.bpm.round() : null;
});

/// The playing song's beats a minute: what the listener tapped, else what
/// was measured.
final playingBpmProvider = Provider.autoDispose<AsyncValue<int?>>((ref) {
  final tapped = ref.watch(songBpmsProvider)[ref.watch(playingBpmSongProvider)];
  return tapped != null ? AsyncData(tapped) : ref.watch(measuredBpmProvider);
});
