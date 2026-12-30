// From Mornye (lib/widgets/expressive_navigation_bar.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder's parent. Changed for NocTune: the
// fade alone, behind its own bar.

import 'package:flutter/material.dart';

import 'floating_navigation_bar.dart';
import 'page_ground.dart';

/// The phone's bottom chrome: the shapes in [child] float over the page,
/// which fades into its colour under them so they stay legible. The faded
/// page between the shapes takes no taps.
class FloatingChrome extends StatelessWidget {
  const FloatingChrome({super.key, required this.blur, required this.child});

  /// Whether the shapes frost the page behind them.
  final bool blur;
  final Widget child;

  /// The gap under the lowest shape, above the system gesture area.
  static const double bottomMargin = 8;

  /// The gap between two shapes, and above the first one.
  static const double gap = 8;

  @override
  Widget build(BuildContext context) => MetaData(
    behavior: HitTestBehavior.opaque,
    child: PageGroundBuilder(
      surface: Theme.of(context).colorScheme.surface,
      builder: (context, ground, child) => CustomPaint(
        painter: _ChromeScrimPainter(
          color: ground,
          // Solid from the top shape's middle down, so no page shows
          // between the shapes.
          fadeHeight: gap + FloatingNavigationBar.height / 2,
          // Frosted shapes need the page behind them, so it only dims
          // there and turns solid under the last shape.
          solidTail: blur
              ? MediaQuery.paddingOf(context).bottom + bottomMargin
              : null,
        ),
        child: child,
      ),
      child: child,
    ),
  );
}

/// Fades the page into [color] over the top [fadeHeight] of the chrome,
/// solid from there through the gesture area. With a [solidTail] the page
/// only dims down to that last stretch, which alone turns solid.
class _ChromeScrimPainter extends CustomPainter {
  const _ChromeScrimPainter({
    required this.color,
    required this.fadeHeight,
    this.solidTail,
  });

  final Color color;
  final double fadeHeight;
  final double? solidTail;

  static const _stops = [0.0, 0.25, 0.5, 0.75, 1.0];

  /// How far the page has dimmed where the frosted shapes end.
  static const _frostedDim = 0.5;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final height = size.height;
    final rect = Offset.zero & size;
    if (solidTail case final tail?) {
      final foot = (1 - tail / height).clamp(0.0, 1.0);
      final paint = Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            color.withValues(alpha: 0),
            color.withValues(alpha: color.a * _frostedDim),
            color,
          ],
          stops: [0, foot, 1],
        ).createShader(rect);
      canvas.drawRect(rect, paint);
      return;
    }
    final fraction = (fadeHeight / height).clamp(0.0, 1.0);
    final paint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          for (final stop in _stops)
            color.withValues(alpha: color.a * Curves.easeInOut.transform(stop)),
          color,
        ],
        stops: [for (final stop in _stops) stop * fraction, 1],
      ).createShader(rect);
    canvas.drawRect(rect, paint);
  }

  @override
  bool shouldRepaint(_ChromeScrimPainter oldDelegate) =>
      color != oldDelegate.color ||
      fadeHeight != oldDelegate.fadeHeight ||
      solidTail != oldDelegate.solidTail;
}
