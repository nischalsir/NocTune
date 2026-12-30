import 'package:flutter/widgets.dart';

import '../../data/models/track.dart';
import '../../third_party/mornye/track_artwork_thumbnail.dart';
import 'artwork.dart';

/// The cover of [track]: the listener's own for it where there is one.
class SongArtwork extends StatelessWidget {
  const SongArtwork(
    this.track, {
    super.key,
    required this.size,
    this.radius = 10,
  });

  final Track track;
  final double size;
  final double radius;

  @override
  Widget build(BuildContext context) => TrackArtworkThumbnail(
    source: track.fileName,
    title: track.title,
    artist: track.artist ?? '',
    album: track.album ?? '',
    size: size,
    radius: radius,
    child: Artwork(path: track.artPath, size: size, radius: radius),
  );
}
