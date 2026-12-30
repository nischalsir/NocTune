// From Mornye (lib/widgets/genre_card.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder's parent. Changed for NocTune:
// its own names and imports.

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:material_color_utilities/hct/hct.dart';

import 'cover_palette.dart';
import 'expressive_pressable.dart';
import 'material_layer.dart';
import 'shelf_tile_ink.dart';

/// Eases from the colours of a card whose cover is not read yet to its own.
class _CardColors extends Tween<(Color, Color, Color)> {
  _CardColors({super.end});

  @override
  (Color, Color, Color) lerp(double t) => (
    Color.lerp(begin!.$1, end!.$1, t)!,
    Color.lerp(begin!.$2, end!.$2, t)!,
    Color.lerp(begin!.$3, end!.$3, t)!,
  );
}

/// A genre in the colour of its first cover, with a few of its covers laid
/// over each other at the foot.
class GenreCard extends StatelessWidget {
  const GenreCard({
    super.key,
    required this.name,
    required this.songs,
    required this.colorSource,
    required this.covers,
    required this.onTap,
  });

  final String name;
  final String songs;

  /// The cover the card takes its colour from.
  final String? colorSource;

  /// Square, [coverSize] wide and already cut to [coverRadius].
  final List<Widget> covers;
  final VoidCallback onTap;

  static const radius = 26.0;
  static const coverSize = 58.0;
  static const coverRadius = 16.0;
  static const _coverStep = 40.0;
  static const _inset = 18.0;

  /// The card's height with its two lines at the reader's text size.
  static double heightOf(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scaler = MediaQuery.textScalerOf(context);
    double line(TextStyle? style) =>
        scaler.scale(style?.fontSize ?? 14) * (style?.height ?? 1.4);
    return 14 + line(text.titleMedium) + line(text.bodySmall) + 8 + 72;
  }

  @override
  Widget build(BuildContext context) {
    final fade = AppMotion.effects(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    return CoverSourceColorBuilder(
      imageSource: colorSource,
      // A colour already known is there at once; one read later fades in.
      builder: (context, source) => TweenAnimationBuilder(
        tween: _CardColors(end: _colors(Theme.of(context).colorScheme, source)),
        duration: fade.duration,
        curve: fade.curve,
        builder: (context, colors, _) => _card(context, colors),
      ),
    );
  }

  Widget _card(BuildContext context, (Color, Color, Color) colors) {
    final theme = Theme.of(context);
    final (box, words, quiet) = colors;
    return ExpressivePressable.builder(
      builder: (context, pressed) => Material(
        color: box,
        borderRadius: BorderRadius.circular(radius),
        clipBehavior: Clip.antiAlias,
        child: ShelfTileInk(
          onTap: onTap,
          onHighlightChanged: pressed,
          borderRadius: BorderRadius.circular(radius),
          child: Stack(
            children: [
              PositionedDirectional(
                start: _inset,
                end: _inset,
                top: 14,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: words,
                      ),
                    ),
                    Text(
                      songs,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w500,
                        color: quiet,
                      ),
                    ),
                  ],
                ),
              ),
              for (final (index, cover) in covers.indexed)
                PositionedDirectional(
                  end: 14 + (covers.length - 1 - index) * _coverStep,
                  bottom: 14,
                  width: coverSize,
                  height: coverSize,
                  child: cover,
                ),
            ],
          ),
        ),
      ),
    );
  }

  // HCT searches for each of the three tones. Keep the recent results while
  // scrolling through the shelf, keyed only by what determines those tones.
  static final _tones = <(int, Brightness), (Color, Color, Color)>{};

  static (Color, Color, Color) _colors(ColorScheme scheme, Color? source) {
    if (source == null) {
      return (
        scheme.surfaceContainerHigh,
        scheme.onSurface,
        scheme.onSurfaceVariant,
      );
    }
    final key = (source.toARGB32(), scheme.brightness);
    if (_tones[key] case final known?) return known;
    if (_tones.length >= 128) _tones.remove(_tones.keys.first);
    final hct = Hct.fromInt(key.$1);
    final dark = scheme.brightness == Brightness.dark;
    Color tone(double tone, double chroma) =>
        Color(Hct.from(hct.hue, math.min(hct.chroma, chroma), tone).toInt());
    return _tones[key] = dark
        ? (tone(28, 40), tone(92, 20), tone(80, 24))
        : (tone(88, 36), tone(14, 30), tone(34, 32));
  }
}
