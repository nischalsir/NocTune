// From Mornye (lib/widgets/mornye_player_background.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder. Changed for NocTune:
// the cover's colour is passed in, and moving covers are left out.

import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'motion.dart';

/// The player's background for a cover whose average is [sourceColor]: the
/// same two muted tones on every page, so the controls keep their surface
/// when lyrics or the queue open. With [fullBleed] they run straight down,
/// behind the artwork and the controls; otherwise across the page.
LinearGradient mornyePlayerGradient(
  Color? sourceColor, {
  required bool fullBleed,
}) {
  final dominant = HSLColor.fromColor(sourceColor ?? const Color(0xff808080));
  // Bright and mid covers keep their tones. Darker ones go darker with the
  // cover, so a black cover ends near black rather than on a gray surface.
  final depth = ui.lerpDouble(
    0.1,
    1,
    (dominant.lightness / 0.35).clamp(0.0, 1.0),
  )!;
  final muted = dominant.withSaturation(dominant.saturation.clamp(0.0, 0.34));
  return LinearGradient(
    // Straight down under the artwork, whose fade into it is then a single
    // vertical overlay (see [_ArtworkFade]).
    begin: fullBleed ? Alignment.topCenter : Alignment.topLeft,
    end: fullBleed ? Alignment.bottomCenter : Alignment.bottomRight,
    colors: [
      muted.withLightness((0.28 + dominant.lightness * 0.24) * depth).toColor(),
      muted.withLightness((0.14 + dominant.lightness * 0.20) * depth).toColor(),
    ],
  );
}

/// The pace of the player's fades: level where it starts and where it ends.
/// A plain gradient turns a corner at both, which shows as the edge of a band.
double mornyeEase(double t) {
  final x = t.clamp(0.0, 1.0);
  return x * x * (3 - 2 * x);
}

/// From [from] to [to] down the box, between [start] and [end] of its height,
/// at the pace of [mornyeEase].
LinearGradient mornyeEasedGradient(
  Color from,
  Color to, {
  double start = 0,
  double end = 1,
}) {
  const steps = 12;
  return LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    stops: [
      for (var i = 0; i <= steps; i++) ui.lerpDouble(start, end, i / steps)!,
    ],
    colors: [
      for (var i = 0; i <= steps; i++)
        Color.lerp(from, to, mornyeEase(i / steps))!,
    ],
  );
}

/// Opaque cover-derived surface: the cover itself across the top of the
/// player page when [artwork] is given, and a muted two-tone gradient
/// everywhere else.
class MornyePlayerBackground extends StatelessWidget {
  const MornyePlayerBackground({
    super.key,
    required this.sourceColor,
    this.artwork,
    this.artworkHeight,
    this.fadeStart = defaultFadeStart,
    this.backdrop,
  });

  /// The cover's average colour; null for a missing or unreadable cover,
  /// which gets neutral gray.
  final Color? sourceColor;

  /// A cover drawn over the full width of the screen's top.
  final Widget? artwork;

  /// How far down [artwork] reaches; as far as it is wide when null.
  final double? artworkHeight;

  /// Fraction of the artwork's height that stays sharp before fading out.
  final double fadeStart;

  static const defaultFadeStart = 0.72;

  /// Drawn over the gradient and under the artwork.
  final Widget? backdrop;

  @override
  Widget build(BuildContext context) {
    final motion = mornyePlayerPanelMotion(context);
    final background = mornyePlayerGradient(
      sourceColor,
      fullBleed: artwork != null,
    );
    final artworkHeight =
        this.artworkHeight ?? MediaQuery.sizeOf(context).width;
    return TweenAnimationBuilder<LinearGradient>(
      tween: _GradientTween(end: background),
      duration: motion.duration,
      curve: motion.curve,
      builder: (context, gradient, artworkLayer) => DecoratedBox(
        decoration: BoxDecoration(gradient: gradient),
        child: Stack(
          fit: StackFit.expand,
          children: [
            ?backdrop,
            artworkLayer!,
            // An outgoing cover fades out while the gradient leaves the
            // full-bleed layout.
            if (artwork != null || gradient.begin != background.begin)
              CustomPaint(
                painter: _ArtworkFade(
                  gradient,
                  artworkHeight * fadeStart,
                  artworkHeight,
                ),
              ),
          ],
        ),
      ),
      child: Positioned(
        left: 0,
        right: 0,
        top: 0,
        height: artworkHeight,
        child: AnimatedSwitcher(
          duration: motion.duration,
          switchInCurve: motion.curve,
          switchOutCurve: motion.leaving,
          layoutBuilder: (current, previous) =>
              Stack(fit: StackFit.expand, children: [...previous, ?current]),
          child: artwork,
        ),
      ),
    );
  }
}

/// The player's change between the full cover and a panel (lyrics or
/// the queue), and between two covers: the cover, the gradient, the shade
/// and the moving artwork's glow all change together, as content, on the
/// standard spring without bounce. Reduced motion changes them at once.
MotionSpec mornyePlayerPanelMotion(BuildContext context) =>
    MediaQuery.disableAnimationsOf(context)
    ? MotionSpec.still
    : MornyeMotion.standard;

class _GradientTween extends Tween<LinearGradient> {
  _GradientTween({super.end});

  @override
  LinearGradient lerp(double t) => LinearGradient.lerp(begin, end, t)!;
}

/// Fades the artwork into [background] by painting the background over it
/// with the inverse of the fade as alpha. This composites the same pixels as
/// masking the artwork, without an offscreen pass on every raster frame.
class _ArtworkFade extends CustomPainter {
  const _ArtworkFade(this.background, this.top, this.bottom);

  final LinearGradient background;
  final double top;
  final double bottom;

  @override
  void paint(Canvas canvas, Size size) {
    if (bottom <= top) return;
    final rect = Rect.fromLTRB(0, top, size.width, bottom);
    final paint = Paint()..isAntiAlias = false;
    if (background.begin == Alignment.topCenter &&
        background.end == Alignment.bottomCenter) {
      // Stops along the ease, and where the colour changes slope.
      final stops = {
        ...mornyeEasedGradient(Colors.transparent, Colors.white).stops!,
        for (final stop in background.stops ?? const <double>[])
          if (stop * size.height > top && stop * size.height < bottom)
            (stop * size.height - top) / (bottom - top),
      }.toList()..sort();
      canvas.drawRect(
        rect,
        paint
          ..shader = ui.Gradient.linear(rect.topCenter, rect.bottomCenter, [
            for (final stop in stops)
              _backgroundAt((top + stop * (bottom - top)) / size.height)
                  .withValues(alpha: mornyeEase(stop)),
          ], stops),
      );
      return;
    }
    // The page transition tilts the gradient, so no single vertical overlay
    // matches it; mask a copy of the background for those frames instead.
    canvas.saveLayer(rect, Paint());
    canvas.drawRect(
      rect,
      paint..shader = background.createShader(Offset.zero & size),
    );
    canvas.drawRect(
      rect,
      paint
        ..blendMode = BlendMode.dstIn
        ..shader = mornyeEasedGradient(
          Colors.white.withValues(alpha: 0),
          Colors.white,
        ).createShader(rect),
    );
    canvas.restore();
  }

  Color _backgroundAt(double t) {
    final colors = background.colors;
    final stops =
        background.stops ??
        [for (var i = 0; i < colors.length; i++) i / (colors.length - 1)];
    var index = 1;
    while (index < stops.length - 1 && t > stops[index]) {
      index++;
    }
    final span = stops[index] - stops[index - 1];
    return Color.lerp(
      colors[index - 1],
      colors[index],
      span <= 0 ? 1 : ((t - stops[index - 1]) / span).clamp(0.0, 1.0),
    )!;
  }

  @override
  bool? hitTest(Offset position) => false;

  @override
  bool shouldRepaint(_ArtworkFade oldDelegate) =>
      background != oldDelegate.background ||
      top != oldDelegate.top ||
      bottom != oldDelegate.bottom;
}
