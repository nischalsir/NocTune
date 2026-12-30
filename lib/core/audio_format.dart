import '../data/models/track.dart';
import 'tr.dart';

/// Display name for a stored codec id.
String codecLabel(String? codec) => switch (codec) {
  null => tr('Unknown format'),
  'flac' => tr('FLAC'),
  'alac' => tr('Apple Lossless'),
  'pcm' => tr('WAV'),
  'wav' => tr('WAV'),
  'aac' => tr('AAC'),
  'm4a' || 'mp4' => tr('MPEG-4 audio'),
  'mp3' => tr('MP3'),
  'opus' => tr('Opus'),
  'ogg' => tr('Ogg Vorbis'),
  'eac3-joc' => tr('Dolby Atmos'),
  'eac3' => tr('Dolby Digital Plus'),
  'ac3' => tr('Dolby Digital'),
  'ac4' => tr('Dolby AC-4'),
  _ => codec.toUpperCase(),
};

/// Whether the codec is one that stores audio without loss. The scanner only
/// records these ids after checking the file's contents: `flac` from the
/// stream marker, `alac` from inside the MP4 container, `pcm` from the
/// WAV header. A bare `wav` or `m4a` is unverified and is not lossless.
bool isLossless(String? codec) =>
    codec == 'flac' || codec == 'alac' || codec == 'pcm';

/// Whether the track is Dolby Atmos content: Dolby Digital Plus carrying the
/// Atmos (JOC) extension, as flagged inside the file.
bool isAtmosContent(String? codec) => codec == 'eac3-joc';

/// The format badges to show for the current track.
///
/// LOSSLESS depends only on the file. Dolby Atmos needs both Atmos content
/// and [deviceDecodesAtmos], the device reporting a decoder for that exact
/// format; without one the player falls back to plain surround or fails, so
/// the badge would be a claim nobody can back up.
({bool lossless, bool atmos}) formatBadges(
  String? codec, {
  required bool deviceDecodesAtmos,
}) => (
  lossless: isLossless(codec),
  atmos: isAtmosContent(codec) && deviceDecodesAtmos,
);

/// Lossless audio above CD resolution.
bool isHiRes(Track track) =>
    isLossless(track.codec) &&
    ((track.bitDepth ?? 0) > 16 || (track.sampleRate ?? 0) > 48000);

/// One-line description of a track's audio, e.g.
/// `FLAC · 24-bit / 96 kHz · 2,890 kbps`. Describes the file, not what the
/// device's output is able to reproduce.
String qualityLabel(Track track) {
  final rate = track.sampleRate;
  final depth = track.bitDepth;
  final bitrate = track.bitrate;
  final resolution = [
    if (depth != null) '$depth-bit',
    if (rate != null) sampleRateLabel(rate),
  ].join(' / ');
  return [
    codecLabel(track.codec),
    if (resolution.isNotEmpty) resolution,
    if (bitrate != null) bitrateLabel(bitrate),
  ].join(' · ');
}

/// A short description of a track's audio for the player's quality plate:
/// `Lossless`, `Hi-Res Lossless`, `AAC 256 kbps`, or `Dolby Atmos` when
/// [atmos] is true. Null when the format isn't known, for no plate at all.
///
/// [atmos] must come from [formatBadges], so an Atmos recording on a device
/// that can't decode it is described by its codec instead.
String? qualityBadgeLabel(Track track, {required bool atmos}) {
  if (atmos) return tr('Dolby Atmos');
  final codec = track.codec;
  if (codec == null) return null;
  if (isLossless(codec))
    return isHiRes(track) ? tr('Hi-Res Lossless') : tr('Lossless');
  final name = switch (codec) {
    'eac3-joc' || 'eac3' => tr('Dolby Digital+'),
    _ => codecLabel(codec),
  };
  final bitrate = track.bitrate;
  return bitrate == null ? name : '$name ${bitrateLabel(bitrate)}';
}

/// `96 kHz` for 96000.
String sampleRateLabel(int hertz) => '${_trimZeros(hertz / 1000)} kHz';

/// `2,890 kbps` for 2890000.
String bitrateLabel(int bitsPerSecond) =>
    '${_thousands((bitsPerSecond / 1000).round())} kbps';

String _trimZeros(double value) =>
    value == value.roundToDouble() ? '${value.round()}' : '$value';

String _thousands(int value) => '$value'.replaceAllMapped(
  RegExp(r'(\d)(?=(\d{3})+$)'),
  (match) => '${match[1]},',
);
