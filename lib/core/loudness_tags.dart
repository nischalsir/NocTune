import 'dart:math' as math;
import 'dart:typed_data';

import 'tags/tag_editor.dart';

/// The loudness ReplayGain 2.0 tags bring songs to, in LUFS.
const _reference = -18.0;

/// How loud songs are together: the power of all their 400 ms [blocks],
/// leaving out silence and what is far below the rest (ITU-R BS.1770). Null
/// where there is only silence.
double? togetherLufs(Iterable<Float64List> blocks) {
  double mean(double gate) {
    var sum = 0.0;
    var count = 0;
    for (final song in blocks) {
      for (final power in song) {
        if (power < gate) continue;
        sum += power;
        count++;
      }
    }
    return count == 0 ? 0 : sum / count;
  }

  final silence = math.pow(10, (-70 + 0.691) / 10).toDouble();
  final loud = mean(silence);
  if (loud <= 0) return null;
  final power = mean(math.max(silence, loud / 10));
  return -0.691 + 10 * math.log(power) / math.ln10;
}

Map<TagField, String> trackGainTags(double lufs, double peak) => {
  TagField.trackGain: _gain(lufs),
  TagField.trackPeak: peak.toStringAsFixed(6),
};

Map<TagField, String> albumGainTags(double lufs, double peak) => {
  TagField.albumGain: _gain(lufs),
  TagField.albumPeak: peak.toStringAsFixed(6),
};

/// What takes the loudness tags out of a song.
const noGainTags = {
  TagField.trackGain: '',
  TagField.trackPeak: '',
  TagField.albumGain: '',
  TagField.albumPeak: '',
};

String _gain(double lufs) => '${(_reference - lufs).toStringAsFixed(2)} dB';
