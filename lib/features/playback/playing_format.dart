import 'package:audio_service/audio_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/audio_format.dart';
import '../../data/models/track.dart';
import 'playing_track_menu.dart';

/// What the player read from the audio at [uri] itself.
typedef PlayingFormat = ({
  String uri,
  String? codec,
  int? sampleRate,
  int? bitDepth,
  int? bitrate,
});

/// The player's own description of a format, in NocTune's codec names.
PlayingFormat? playingFormatFrom(Map<String, Object?>? format) {
  final uri = format?['uri'] as String?;
  if (format == null || uri == null) return null;
  return (
    uri: uri,
    codec: switch (format['mimeType']) {
      'audio/flac' => 'flac',
      'audio/alac' => 'alac',
      'audio/raw' => 'pcm',
      'audio/mp4a-latm' => 'aac',
      'audio/mpeg' => 'mp3',
      'audio/opus' => 'opus',
      'audio/vorbis' => 'ogg',
      'audio/ac3' => 'ac3',
      'audio/eac3' => 'eac3',
      'audio/eac3-joc' => 'eac3-joc',
      'audio/ac4' => 'ac4',
      _ => null,
    },
    sampleRate: format['sampleRate'] as int?,
    bitDepth: format['bitDepth'] as int?,
    bitrate: format['bitrate'] as int?,
  );
}

/// Asked again for each track, and once it has been opened.
final _playingFormatProvider = FutureProvider.autoDispose<PlayingFormat?>((
  ref,
) async {
  ref.watch(currentMediaItemProvider.select((item) => item.value?.id));
  final ready = ref.watch(
    playbackStateProvider.select(
      (state) => state.value?.processingState == AudioProcessingState.ready,
    ),
  );
  return ready ? ref.watch(audioHandlerProvider).playingFormat : null;
});

/// The playing track with the format its audio really has, for what the
/// player says about its quality.
///
/// The library's own tracks were checked when they were scanned. For one
/// from the internet the source only claims a format, so the player's reading
/// of the stream replaces it; until there is one, a claim of lossless audio
/// isn't repeated.
///
/// Not a provider: tracks count as equal whatever their format, so nobody
/// would be told of a change.
Track? watchPlayingQuality(WidgetRef ref) {
  final track = ref.watch(playingTrackProvider);
  if (track == null || track.id != 0) return track;
  final playing = ref.watch(currentMediaItemProvider).value?.id;
  final format = ref.watch(_playingFormatProvider).value;
  if (format?.codec case final codec? when format!.uri == playing) {
    return track.withFormat(
      codec: codec,
      sampleRate: format.sampleRate,
      bitDepth: format.bitDepth,
      bitrate: format.bitrate ?? (codec == track.codec ? track.bitrate : null),
    );
  }
  return isLossless(track.codec) ? track.withFormat() : track;
}
