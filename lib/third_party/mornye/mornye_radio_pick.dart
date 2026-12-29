// From Mornye (lib/widgets/mornye_radio_pick.dart and
// lib/widgets/library_radio_art.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder. Changed for NocTune:
// NocTune's tracks and covers, and the app's name in place of Mornye's logo.

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../core/widgets/artwork.dart';
import '../../data/models/track.dart';
import 'autoplay_rank.dart' show normalizeLookupText;
import 'mornye_mix_banner.dart';

/// A Top Pick that is a radio station: its artists' circles on the mix
/// banner's color field, the station's name and "Radio Station" in the
/// caption, and the app's name in the top trailing corner.
class MornyeRadioPick extends StatelessWidget {
  const MornyeRadioPick({
    super.key,
    required this.seed,
    required this.title,
    required this.subtitle,
    required this.artists,
    required this.items,
    required this.width,
    this.drift,
  });

  /// Picks the field's palette, as [MornyeMixBanner.seed] does.
  final int seed;
  final String title;
  final String subtitle;

  /// The station's own artist first, then the similar ones.
  final List<String> artists;
  final List<Track> items;
  final double width;

  /// The phase the field flows through; without one it is still.
  final ValueListenable<double>? drift;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final ring = mornyeBannerFieldColor(seed);
    return RepaintBoundary(
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.2,
        child: SizedBox(
          width: width,
          height: width / MornyeMixBanner.aspectRatio,
          child: Stack(
            children: [
              Positioned.fill(
                child: MornyeBannerField(seed: seed, drift: drift),
              ),
              Positioned.fill(
                child: Column(
                  children: [
                    // The circles take the square above the caption, or
                    // less when large text leaves less.
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, constraints) => Center(
                          child: _RadioCircles(
                            artists: artists,
                            items: items,
                            size: math.min(
                              constraints.maxWidth,
                              constraints.maxHeight,
                            ),
                            ring: ring,
                          ),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsetsDirectional.fromSTEB(
                        16,
                        4,
                        16,
                        16,
                      ),
                      child: SizedBox(
                        width: double.infinity,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: textTheme.bodyMedium?.copyWith(
                                color: Colors.white,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: textTheme.bodySmall?.copyWith(
                                color: Colors.white.withValues(alpha: 0.82),
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              PositionedDirectional(
                top: 16,
                end: 16,
                child: BannerWordmark(width: width * 0.3),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Where each circle of a station sits on its square: the center's share
/// of the width and height, and the diameter's share of the width.
const _radioCircles = [
  (0.395, 0.35, 0.58),
  (0.745, 0.58, 0.3),
  (0.485, 0.77, 0.3),
];

/// A station's first three artists as circles on a square of [size]: its
/// own artist large at the upper start, two similar artists smaller toward
/// the lower end. Each is ringed in the field's color so they stand apart.
class _RadioCircles extends StatelessWidget {
  const _RadioCircles({
    required this.artists,
    required this.items,
    required this.size,
    required this.ring,
  });

  final List<String> artists;

  /// The station's songs, whose covers stand for their artists.
  final List<Track> items;
  final double size;

  final Color ring;

  /// A song of [artist], else one of the station's.
  Track? _songOf(String artist, int index) {
    final key = normalizeLookupText(artist);
    for (final item in items) {
      if (normalizeLookupText(item.artist) == key) return item;
    }
    return items.isEmpty ? null : items[index % items.length];
  }

  @override
  Widget build(BuildContext context) {
    final ringWidth = (size * 0.012).clamp(1.5, 4.0);
    return SizedBox.square(
      dimension: size,
      child: Stack(
        children: [
          for (final (index, artist) in artists.take(3).indexed)
            if (_radioCircles[index] case (final x, final y, final share))
              PositionedDirectional(
                start: size * (x - share / 2),
                top: size * (y - share / 2),
                child: _ArtistCircle(
                  artist: artist,
                  song: _songOf(artist, index),
                  diameter: size * share,
                  ring: ring,
                  ringWidth: ringWidth,
                ),
              ),
        ],
      ),
    );
  }
}

/// One artist: the cover of a song of theirs.
class _ArtistCircle extends StatelessWidget {
  const _ArtistCircle({
    required this.artist,
    required this.song,
    required this.diameter,
    required this.ring,
    required this.ringWidth,
  });

  final String artist;
  final Track? song;
  final double diameter;
  final Color ring;
  final double ringWidth;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: ValueKey('radio-artist-$artist'),
      width: diameter,
      height: diameter,
      padding: EdgeInsets.all(ringWidth),
      decoration: BoxDecoration(color: ring, shape: BoxShape.circle),
      child: ClipOval(
        child: Artwork(
          path: song?.artPath,
          size: diameter - 2 * ringWidth,
          radius: 0,
        ),
      ),
    );
  }
}
