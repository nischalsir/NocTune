import '../../core/audio_format.dart';
import '../../core/format.dart';
import '../../core/kept_options.dart';
import '../../core/tr.dart';
import '../../data/models/track.dart';

/// What the listener chose about how the library looks and what its rows do.
abstract final class LibraryOptions {
  /// The section the Library opens on, by its name; empty for the list of
  /// them all, [lastUsed] for the one opened last.
  static const startSection = KeptOption('library_start_section', '');
  static const lastUsed = 'last';
  static const lastSection = KeptOption('library_last_section', '');
  static const quality = KeptOption('library_quality_label', 'bitDepth');
  static const albumFormat = KeptOption('library_album_format', false);
  static const albumTime = KeptOption('library_album_time', 'compact');
  static const artistGrouping = KeptOption('library_artist_grouping', 'track');
  static const artistPictures = KeptOption('library_artist_pictures', false);
  static const swipeToQueue = KeptOption('library_swipe_to_queue', true);
  static const tapOpensDetails = KeptOption('library_tap_details', false);
  static const showDuplicates = KeptOption('library_show_duplicates', true);

  /// How the Material look shows the songs, and how many covers it sets side
  /// by side.
  static const songsAsCovers = KeptOption('library_songs_as_covers', true);
  static const songColumns = KeptOption('library_covers_songs', 3);
  static const albumColumns = KeptOption('library_covers_albums', 2);
  static const artistColumns = KeptOption('library_covers_artists', 3);

  static const all = <KeptOption>[
    startSection,
    quality,
    albumFormat,
    albumTime,
    artistGrouping,
    artistPictures,
    swipeToQueue,
    tapOpensDetails,
    showDuplicates,
    songsAsCovers,
    songColumns,
    albumColumns,
    artistColumns,
  ];
}

/// How a song's quality is worded in the library.
enum QualityLabel {
  bitDepth,
  bitrate,
  bitDepthRate,
  bitDepthBitrate,
  format,
  simple;

  String get label => switch (this) {
    bitrate => tr('Bitrate'),
    bitDepth => tr('Bit Depth'),
    bitDepthRate => '${tr('Bit Depth')} & ${tr('Sample Rate')}',
    bitDepthBitrate => '${tr('Bit Depth')} & ${tr('Bitrate')}',
    format => tr('File format'),
    simple => tr('Simple'),
  };

  /// [track]'s quality, or null where its file doesn't say. A lossy song has
  /// no bit depth worth the name, so there its bitrate stands in.
  String? of(Track track) {
    final rate = track.bitrate;
    final bitrate = rate == null || rate <= 0 ? null : bitrateLabel(rate);
    final depth = track.bitDepth;
    final bits = depth == null ? null : '$depth-bit';
    final format = track.codec == null ? null : codecLabel(track.codec);
    if (this == QualityLabel.format) return format;
    if (this == simple) {
      if (!isLossless(track.codec)) return format;
      return (depth ?? 0) >= 24 ? tr('Hi-Res') : tr('Lossless');
    }
    if (!isLossless(track.codec)) return bitrate ?? format;
    final sampleRate = track.sampleRate;
    return switch (this) {
          bitDepth => bits,
          bitDepthRate when bits != null && sampleRate != null =>
            '$bits/${sampleRateLabel(sampleRate)}',
          bitDepthBitrate when bits != null && bitrate != null =>
            '$bits/$bitrate',
          _ => null,
        } ??
        bitrate;
  }
}

/// How an album's rows write the length of a song.
enum AlbumTrackTime {
  compact,
  padded,
  hidden;

  /// Null for no length at all.
  String? of(Duration length) {
    if (this == hidden || length <= Duration.zero) return null;
    final text = formatDuration(length);
    return this == padded && text.length < 5 ? '0$text' : text;
  }
}
