import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';

const _keyPrefix = 'lyrics_offset_';

/// Furthest the lyrics of a track can be nudged either way.
const kMaxLyricsOffsetMs = 5000;

/// Per-track corrections to lyric timing, in milliseconds, saved on the
/// device. Positive shows lyrics earlier. The state holds the offsets
/// changed since launch; everything else is read from storage.
class LyricsOffsetController extends Notifier<Map<int, int>> {
  @override
  Map<int, int> build() => const {};

  void set(int trackId, int milliseconds) {
    final value = milliseconds.clamp(-kMaxLyricsOffsetMs, kMaxLyricsOffsetMs);
    final prefs = ref.read(sharedPreferencesProvider);
    if (value == 0) {
      prefs.remove('$_keyPrefix$trackId');
    } else {
      prefs.setInt('$_keyPrefix$trackId', value);
    }
    state = {...state, trackId: value};
  }
}

final lyricsOffsetProvider =
    NotifierProvider<LyricsOffsetController, Map<int, int>>(
      LyricsOffsetController.new,
    );

/// The timing correction saved for one track, zero if there is none.
final lyricsOffsetOfProvider = Provider.family<int, int>(
  (ref, trackId) =>
      ref.watch(lyricsOffsetProvider)[trackId] ??
      ref.watch(sharedPreferencesProvider).getInt('$_keyPrefix$trackId') ??
      0,
);
