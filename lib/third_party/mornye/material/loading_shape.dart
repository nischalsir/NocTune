// From Mornye (lib/widgets/app_loading_indicator.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder's parent. Changed for NocTune: the
// morphing shape is drawn here, with the soft shapes the first run has.

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../onboarding/onboarding_shapes.dart';

/// Material 3 Expressive's loading indicator: one soft shape that turns
/// into the next.
class AppLoadingIndicator extends StatefulWidget {
  const AppLoadingIndicator({
    super.key,
    this.size = 32,
    this.color,
    this.semanticLabel,
    this.strokeWidth = 3,
  });

  final double size;
  final Color? color;
  final String? semanticLabel;

  /// Kept for ported callers; the shape sizes from [size].
  final double strokeWidth;

  @override
  State<AppLoadingIndicator> createState() => _AppLoadingIndicatorState();
}

class _AppLoadingIndicatorState extends State<AppLoadingIndicator>
    with SingleTickerProviderStateMixin {
  static const _shapes = [
    SoftShape.burst,
    SoftShape.cookie9,
    SoftShape.pentagon,
    SoftShape.pill,
    SoftShape.sun,
    SoftShape.cookie4,
    SoftShape.circle,
  ];

  /// How long each shape stands, and a whole turn takes.
  static const _hold = .65;
  static const _round = 4.666;

  final _morph = ShapeMorph(_shapes.first, stiffness: 200, damping: .6);
  final _time = ValueNotifier(0.0);
  late final Ticker _ticker = createTicker(_tick);
  double _last = 0;

  void _tick(Duration elapsed) {
    final now = elapsed.inMicroseconds / 1e6;
    _morph
      ..to(_shapes[now ~/ _hold % _shapes.length])
      ..step((now - _last).clamp(0, .05));
    _last = now;
    _time.value = now;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still = MediaQuery.disableAnimationsOf(context);
    if (still && _ticker.isActive) _ticker.stop();
    if (!still && !_ticker.isActive) {
      _last = 0;
      _ticker.start();
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _time.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: widget.semanticLabel,
    child: RepaintBoundary(
      child: CustomPaint(
        size: Size.square(widget.size),
        painter: _ShapePainter(
          morph: _morph,
          time: _time,
          color: widget.color ?? Theme.of(context).colorScheme.primary,
        ),
      ),
    ),
  );
}

class _ShapePainter extends CustomPainter {
  _ShapePainter({required this.morph, required this.time, required this.color})
    : super(repaint: time);

  final ShapeMorph morph;
  final ValueNotifier<double> time;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final now = time.value;
    final shape = now ~/ _AppLoadingIndicatorState._hold;
    final into = (now / _AppLoadingIndicatorState._hold - shape).clamp(0.0, 1.0);
    // A quarter turn with each shape, on top of the steady one.
    final angle =
        now / _AppLoadingIndicatorState._round * math.pi * 2 +
        (shape + Curves.easeOutCubic.transform(into)) * math.pi / 2;
    canvas.drawPath(
      placePath(
        morph.path,
        size.width / 2,
        size.height / 2,
        // The shape is 38 of the indicator's 48.
        size.shortestSide / 2 * 38 / 48,
        angle,
      ),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_ShapePainter oldDelegate) => color != oldDelegate.color;
}
