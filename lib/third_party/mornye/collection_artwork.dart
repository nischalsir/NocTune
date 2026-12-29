// From Mornye (lib/widgets/album_detail_header.dart and
// lib/widgets/library_mix_cover.dart), https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder. Changed for NocTune: covers come
// from its artwork files, and only the phone's glass look.

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../core/widgets/artwork.dart';

/// How tall artwork that fills the top of a page is: as wide as a phone, and
/// less where that would push the title off a short screen.
double fullArtworkSize(BuildContext context) {
  final screen = MediaQuery.sizeOf(context);
  return math.min(
    screen.shortestSide >= 600 ? screen.width.clamp(0.0, 440.0) : screen.width,
    math.max(240.0, screen.height * 0.55),
  );
}

/// How far down a page with such artwork its title starts.
double fullArtworkTitleTop(BuildContext context) =>
    fullArtworkSize(context) - 20;

/// The covers a mix shows: four of its [albums], or the first alone while it
/// has fewer. Each is an album's name with its cover.
List<String?> mixCovers(Iterable<(String, String?)> albums) {
  final covers = <String, String?>{};
  for (final (album, cover) in albums) {
    if (cover != null) covers.putIfAbsent(album, () => cover);
    if (covers.length == 4) break;
  }
  return covers.length < 4
      ? covers.values.take(1).toList()
      : covers.values.toList();
}

/// Artwork from edge to edge at the top of a page, under the status bar,
/// that dissolves into the page's colour. Pulling the page down stretches it.
class FullArtwork extends StatelessWidget {
  const FullArtwork({super.key, required this.covers});

  /// One cover, or four in a grid.
  final List<String?> covers;

  @override
  Widget build(BuildContext context) {
    final size = fullArtworkSize(context);
    final surface = Theme.of(context).colorScheme.surface;
    Widget tile(String? cover, double size) =>
        Artwork(path: cover, size: size, radius: 0);
    final half = size / 2;
    return SizedBox.square(
      dimension: size,
      child: _StretchArtwork(
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (covers.length < 4)
              tile(covers.firstOrNull, size)
            else
              Column(
                children: [
                  for (var row = 0; row < 2; row++)
                    Row(
                      children: [
                        for (var column = 0; column < 2; column++)
                          tile(covers[row * 2 + column], half),
                      ],
                    ),
                ],
              ),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: const [0, 0.48, 1],
                  colors: [
                    Colors.black.withValues(alpha: 0.12),
                    surface.withValues(alpha: 0),
                    surface,
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StretchArtwork extends SingleChildRenderObjectWidget {
  _StretchArtwork({required Widget child})
    : super(child: RepaintBoundary(child: child));

  ScrollPosition? _positionOf(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context)
      ? null
      : Scrollable.maybeOf(context)?.position;

  @override
  _RenderStretchArtwork createRenderObject(BuildContext context) =>
      _RenderStretchArtwork(_positionOf(context));

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderStretchArtwork renderObject,
  ) => renderObject.position = _positionOf(context);
}

class _RenderStretchArtwork extends RenderTransform {
  _RenderStretchArtwork(this._position)
    : super(transform: Matrix4.identity(), alignment: Alignment.topCenter);

  ScrollPosition? _position;
  double _height = 0;
  double _overscroll = 0;
  double _scale = 1;

  set position(ScrollPosition? value) {
    if (identical(value, _position)) return;
    if (attached) _position?.removeListener(_updateStretch);
    _position = value;
    if (attached) _position?.addListener(_updateStretch);
    _updateStretch();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _position?.addListener(_updateStretch);
    _updateStretch();
  }

  @override
  void detach() {
    _position?.removeListener(_updateStretch);
    super.detach();
  }

  @override
  void performLayout() {
    super.performLayout();
    _height = size.height;
    _updateStretch();
  }

  void _updateStretch() {
    final position = _position;
    final pull = position != null && position.hasContentDimensions
        ? math.max(0.0, position.minScrollExtent - position.pixels)
        : 0.0;
    final scale = _height > 0 ? 1 + pull / _height : 1.0;
    if (pull == _overscroll && scale == _scale) return;
    _overscroll = pull;
    _scale = scale;
    // The viewport moves the details down during a pull. Anchor the painted
    // image to its top edge without rebuilding or laying out the cover.
    transform = Matrix4.diagonal3Values(scale, scale, 1)
      ..setTranslationRaw(0, -pull, 0);
    filterQuality = pull > 0 ? FilterQuality.low : null;
  }
}

/// Builds what comes after a page's songs once the page is scrolled near it,
/// so nothing is looked up for a page that is only glanced at.
class CollectionEndSliver extends StatefulWidget {
  const CollectionEndSliver({super.key, required this.builder});

  final List<Widget> Function(BuildContext context) builder;

  @override
  State<CollectionEndSliver> createState() => _CollectionEndSliverState();
}

class _CollectionEndSliverState extends State<CollectionEndSliver> {
  bool _reached = false;

  @override
  Widget build(BuildContext context) => SliverLayoutBuilder(
    builder: (context, constraints) {
      // A restored scroll position can start inside the section.
      _reached =
          _reached ||
          constraints.remainingCacheExtent > 0 ||
          constraints.scrollOffset > 0;
      return _reached
          ? SliverMainAxisGroup(slivers: widget.builder(context))
          : const SliverToBoxAdapter();
    },
  );
}
