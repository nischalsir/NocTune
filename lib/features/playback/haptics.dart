import 'dart:io';
import 'dart:math' as math;

import '../../third_party/mornye/music_haptics.dart';
import 'analysis/audio_analysis.dart';
import 'noc_audio_handler.dart';
import 'playback_mapping.dart';

/// Vibrates along with the beat of the library's songs while the options say
/// so. Lives as long as the player.
void followMusicWithHaptics(
  NocAudioHandler handler,
  AudioAnalysisService analysis,
) {
  if (!Platform.isAndroid) return;
  final haptics = MusicHaptics(
    state: () => handler.playbackState.value,
    decode: (source, seconds, rate) {
      final item = handler.mediaItem.value;
      final length = item?.id == source ? item?.duration : null;
      return analysis.window(
        source,
        0,
        length == null ? seconds : math.min(seconds, length.inSeconds + 2.0),
        rate: rate,
        whole: true,
      );
    },
  );
  void update() {
    final options = handler.options.value;
    haptics.configure(
      sensitivity: options.hapticsSensitivity,
      strength: options.hapticsStrength,
    );
    final item = handler.mediaItem.value;
    final inLibrary = item?.extras?[kTrackIdExtra] != null;
    haptics.update(options.musicHaptics && inLibrary ? item!.id : null);
  }

  handler.mediaItem.listen((_) => update());
  handler.playbackState.listen((_) => update());
  handler.options.addListener(update);
}
