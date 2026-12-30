// From Mornye (lib/widgets/mornye_album_pick.dart and
// lib/widgets/mornye_cover_effect.dart), https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder. Changed for NocTune: covers come
// from its artwork files, and the soft copy is drawn and measured in one step.

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

import 'material/look_icon.dart';
import 'mornye_mix_banner.dart';
import 'opening/opening_places.dart';

/// A Top Pick that is an album: the cover fills the top of the card, turns
/// soft toward its lower edge and goes on under the caption as one long blur
/// of itself.
///
/// The soft part is drawn once into a small image, so no filter runs on the
/// frames after that. The caption stays white: the blur is darkened only as
/// far as a light cover needs.
class MornyeAlbumPick extends StatefulWidget {
  const MornyeAlbumPick({
    super.key,
    required this.artPath,
    required this.title,
    required this.eyebrow,
    required this.subtitle,
    required this.width,
  });

  /// The album's cover file; null shows the card without one.
  final String? artPath;
  final String title;
  final String eyebrow;
  final String subtitle;
  final double width;

  /// Where down the cover its soft copy starts to show, as a share of the
  /// cover's height. It hides the cover's last row.
  static const softStart = 0.8;

  /// The least the caption's end is darkened, so the labels have an edge on
  /// any cover.
  static const leastDim = 0.18;

  /// The lightest the caption's background may be under white labels.
  static const _targetLuminance = 0.2;

  /// How dark the caption's end of a soft image of raw RGBA [pixels] must be
  /// for white labels: none over a dark cover, more the lighter it is.
  @visibleForTesting
  static double captionDim(
    ByteData pixels, {
    required int width,
    required int height,
  }) {
    // The caption sits on the lower half; the upper is still the cover.
    var sum = 0.0;
    var count = 0;
    for (var y = height ~/ 2; y < height; y += 2) {
      for (var x = 0; x < width; x += 2) {
        final index = (y * width + x) * 4;
        sum += Color.fromARGB(
          255,
          pixels.getUint8(index),
          pixels.getUint8(index + 1),
          pixels.getUint8(index + 2),
        ).computeLuminance();
        count++;
      }
    }
    if (count == 0) return leastDim;
    final luminance = sum / count;
    if (luminance <= _targetLuminance) return leastDim;
    // Black at an opacity scales the encoded values: about a power of 2.2.
    final needed =
        1 - math.pow(_targetLuminance / luminance, 1 / 2.2).toDouble();
    return math.max(leastDim, needed);
  }

  @override
  State<MornyeAlbumPick> createState() => _MornyeAlbumPickState();
}

class _MornyeAlbumPickState extends State<MornyeAlbumPick> {
  /// What a card without a cover, or still waiting for it, is filled with.
  static const _bare = Color(0xff2c2c2e);

  ImageStream? _stream;
  late final _listener = ImageStreamListener(_draw, onError: (_, _) {});

  /// What the cover was asked for as, so it is asked for again only when
  /// that changes.
  (String?, double, double)? _asked;

  /// The cover, its soft copy and how dark that copy's end is, together:
  /// nothing under the caption changes after the cover is there.
  ({ui.Image art, ui.Image soft, double dim})? _drawn;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolve();
  }

  @override
  void didUpdateWidget(MornyeAlbumPick oldWidget) {
    super.didUpdateWidget(oldWidget);
    _resolve();
  }

  void _resolve() {
    final path = widget.artPath;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final asked = (path, widget.width, dpr);
    if (_asked == asked) return;
    if (_asked?.$1 != path) _show(null);
    _asked = asked;
    _stream?.removeListener(_listener);
    _stream = null;
    if (path == null || path.isEmpty) return;
    final ImageProvider file = path.startsWith('http')
        ? NetworkImage(path)
        : FileImage(File(path));
    _stream = ResizeImage(
      file,
      width: (widget.width * dpr).round(),
    ).resolve(createLocalImageConfiguration(context))..addListener(_listener);
  }

  void _show(({ui.Image art, ui.Image soft, double dim})? drawn) {
    final old = _drawn;
    _drawn = drawn;
    old?.art.dispose();
    old?.soft.dispose();
  }

  Future<void> _draw(ImageInfo info, bool _) async {
    final asked = _asked!;
    final (_, width, dpr) = asked;
    final art = info.image.clone();
    info.dispose();
    final soft = await _render(art, width: width, scale: dpr / 4);
    final pixels = await soft.toByteData();
    if (!mounted || _asked != asked) {
      art.dispose();
      soft.dispose();
      return;
    }
    final dim = pixels == null
        ? 0.5
        : MornyeAlbumPick.captionDim(
            pixels,
            width: soft.width,
            height: soft.height,
          );
    setState(() => _show((art: art, soft: soft, dim: dim)));
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    _show(null);
    super.dispose();
  }

  /// Draws the soft copy of [art] for a card of the given [width], down to
  /// the card's end, at a quarter of the physical resolution: nothing in it
  /// is finer than the blur.
  static Future<ui.Image> _render(
    ui.Image art, {
    required double width,
    required double scale,
  }) async {
    final softTop = width * MornyeAlbumPick.softStart;
    final height = width / MornyeMixBanner.aspectRatio;
    final pixelWidth = math.max(1, (width * scale).ceil());
    final pixelHeight = math.max(1, ((height - softTop) * scale).ceil());
    final bounds = Rect.fromLTWH(
      0,
      0,
      pixelWidth.toDouble(),
      pixelHeight.toDouble(),
    );
    // The cover laid out as the sharp one, which starts above this image.
    final cover = Rect.fromLTWH(
      0,
      -softTop * scale,
      pixelWidth.toDouble(),
      width * scale,
    );
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    void paintCover() => paintImage(
      canvas: canvas,
      rect: cover,
      image: art,
      fit: BoxFit.cover,
      filterQuality: FilterQuality.low,
    );
    // Blur the cover and its reflection together, then mask the result so
    // the sharp cover above it still shows through the start of the fade.
    canvas
      ..saveLayer(bounds, Paint())
      ..clipRect(bounds)
      ..saveLayer(
        bounds,
        Paint()
          // Longer down than across: the cover's last rows run on as streaks.
          ..imageFilter = ui.ImageFilter.blur(
            sigmaX: width * 0.06 * scale,
            sigmaY: width * 0.11 * scale,
            tileMode: TileMode.clamp,
          ),
      )
      ..clipRect(bounds);
    paintCover();
    canvas
      ..save()
      ..translate(0, 2 * cover.bottom)
      ..scale(1, -1);
    paintCover();
    canvas
      ..restore()
      ..restore()
      ..drawRect(
        bounds,
        Paint()
          ..blendMode = BlendMode.dstIn
          // Comes in over the sharp cover and is whole from its edge on.
          ..shader = ui.Gradient.linear(
            Offset.zero,
            Offset(0, cover.bottom),
            const [Color(0x00000000), Color(0xff000000)],
          ),
      )
      ..restore();
    final picture = recorder.endRecording();
    try {
      return await picture.toImage(pixelWidth, pixelHeight);
    } finally {
      picture.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final width = widget.width;
    final height = width / MornyeMixBanner.aspectRatio;
    final softTop = width * MornyeAlbumPick.softStart;
    final drawn = _drawn;
    final textTheme = Theme.of(context).textTheme;
    // One small size for all three lines.
    const captionSize = 13.0;
    return RepaintBoundary(
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.2,
        child: SizedBox(
          width: width,
          height: height,
          child: Stack(
            children: [
              const Positioned.fill(child: ColoredBox(color: _bare)),
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                height: width,
                child: Center(
                  child: LookIcon(
                    CupertinoIcons.square_stack,
                    size: width * 0.24,
                    color: Colors.white.withValues(alpha: 0.28),
                  ),
                ),
              ),
              Positioned.fill(
                child: AnimatedOpacity(
                  opacity: drawn == null ? 0 : 1,
                  duration:
                      OpeningCard.awaited ||
                          MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 200),
                  curve: Curves.easeOut,
                  child: drawn == null
                      ? null
                      : Stack(
                          children: [
                            Positioned(
                              left: 0,
                              right: 0,
                              top: 0,
                              height: width,
                              child: RawImage(
                                image: drawn.art,
                                fit: BoxFit.cover,
                                filterQuality: FilterQuality.low,
                              ),
                            ),
                            Positioned(
                              left: 0,
                              right: 0,
                              top: softTop,
                              bottom: 0,
                              child: DecoratedBox(
                                position: DecorationPosition.foreground,
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    // Whole from the cover's edge, where
                                    // the caption starts.
                                    stops: [
                                      0,
                                      (width - softTop) / (height - softTop),
                                    ],
                                    colors: [
                                      Colors.black.withValues(alpha: 0),
                                      Colors.black.withValues(alpha: drawn.dim),
                                    ],
                                  ),
                                ),
                                child: RawImage(
                                  image: drawn.soft,
                                  fit: BoxFit.fill,
                                  filterQuality: FilterQuality.low,
                                ),
                              ),
                            ),
                          ],
                        ),
                ),
              ),
              PositionedDirectional(
                start: 16,
                end: 16,
                bottom: 16,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      widget.eyebrow,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.bodySmall?.copyWith(
                        color: Colors.white.withValues(alpha: 0.82),
                        fontSize: captionSize,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    Text(
                      widget.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.bodyMedium?.copyWith(
                        color: Colors.white,
                        fontSize: captionSize,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (widget.subtitle.isNotEmpty)
                      Text(
                        widget.subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.bodyMedium?.copyWith(
                          color: Colors.white.withValues(alpha: 0.9),
                          fontSize: captionSize,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
