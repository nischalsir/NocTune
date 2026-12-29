// From Mornye (lib/widgets/mornye_glass_press.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder. Changed for NocTune:
// the mouse hover and the disabled state are left out.

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

/// The liquid response of a glass control: it swells under the pointer, leans
/// towards a drag, carries a soft light at the pointer and springs back with a
/// small wobble.
///
/// Everything here is paint: the control's layout and hit target never move,
/// and [Listener] stays out of the gesture arena, so a cancelled press behaves
/// exactly as it does without this widget. No ticker runs at rest.
class MornyeGlassPress extends StatefulWidget {
  const MornyeGlassPress({
    super.key,
    required this.radius,
    required this.child,
  });

  /// Corner radius of the glass, which bounds the light.
  final double radius;
  final Widget child;

  @override
  State<MornyeGlassPress> createState() => _MornyeGlassPressState();
}

class _MornyeGlassPressState extends State<MornyeGlassPress>
    with SingleTickerProviderStateMixin {
  late final AnimationController _press = AnimationController.unbounded(
    vsync: this,
  );
  final _drag = ValueNotifier<Offset>(Offset.zero);
  late final Listenable _motion = Listenable.merge([_press, _drag]);

  /// The pointer in local coordinates, kept after release so the light fades
  /// where it was.
  Offset? _pointer;
  Offset _origin = Offset.zero;
  Size _size = Size.zero;
  int? _activePointer;

  static final _spring = SpringDescription.withDurationAndBounce(
    duration: const Duration(milliseconds: 300),
    bounce: 0.25,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_press.isAnimating && MediaQuery.disableAnimationsOf(context)) {
      _settle();
    }
  }

  @override
  void dispose() {
    _press.dispose();
    _drag.dispose();
    super.dispose();
  }

  void _measure() {
    final box = context.findRenderObject();
    if (box is RenderBox && box.hasSize) _size = box.size;
  }

  void _settle() {
    final target = _activePointer != null ? 1.0 : 0.0;
    if (MediaQuery.disableAnimationsOf(context)) {
      _press.value = target;
      return;
    }
    _press.animateWith(
      SpringSimulation(
        _spring,
        _press.value,
        target,
        _press.velocity,
        // A 5 pt swell has only 0.02 pt left at this distance.
        tolerance: const Tolerance(distance: 0.004, velocity: 0.1),
        snapToEnd: true,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final radius = widget.radius;
    return Listener(
      onPointerDown: (event) {
        if (_activePointer != null) return;
        _measure();
        _activePointer = event.pointer;
        _origin = event.localPosition;
        _pointer = event.localPosition;
        _drag.value = Offset.zero;
        _settle();
      },
      onPointerMove: (event) {
        if (event.pointer != _activePointer) return;
        _pointer = event.localPosition;
        _drag.value = event.localPosition - _origin;
      },
      onPointerUp: (event) {
        if (event.pointer != _activePointer) return;
        _activePointer = null;
        _settle();
      },
      onPointerCancel: (event) {
        if (event.pointer != _activePointer) return;
        _activePointer = null;
        _settle();
      },
      child: AnimatedBuilder(
        animation: _motion,
        child: CustomPaint(
          foregroundPainter: _GlassLightPainter(
            repaint: _motion,
            readCenter: () => _pointer,
            readStrength: () => _press.value.clamp(0.0, 1.0),
            radius: radius,
          ),
          child: RepaintBoundary(child: widget.child),
        ),
        builder: (context, child) {
          final press = _press.value;
          // These stay in the tree at rest: inserting one mid-press would
          // remount the control and lose its gesture.
          return Transform(
            alignment: Alignment.center,
            transform: still || _size.isEmpty || press == 0
                ? Matrix4.identity()
                : _deformation(press),
            // The control answers at its resting bounds.
            transformHitTests: false,
            child: child,
          );
        },
      ),
    );
  }

  /// A fixed swell in points, so a wide bar moves no more than a small button,
  /// with the shape stretching along a drag and thinning across it.
  Matrix4 _deformation(double press) {
    final swell = (_size.shortestSide * 0.10).clamp(2.0, 5.0) * press;
    var scaleX = 1 + swell / _size.width;
    var scaleY = 1 + swell / _size.height;
    final lean = Offset(
      (_drag.value.dx / 40).clamp(-1.0, 1.0),
      (_drag.value.dy / 40).clamp(-1.0, 1.0),
    );
    final bias = math.max(press, 0.0);
    scaleX += (lean.dx.abs() * 0.05 - lean.dy.abs() * 0.025) * bias;
    scaleY += (lean.dy.abs() * 0.05 - lean.dx.abs() * 0.025) * bias;
    return Matrix4.identity()
      ..translateByDouble(lean.dx * 3 * bias, lean.dy * 3 * bias, 0, 1)
      ..scaleByDouble(scaleX, scaleY, 1, 1);
  }
}

/// A soft light at the pointer, inside the control's shape. It adds no
/// backdrop read, so it costs the same over any page.
class _GlassLightPainter extends CustomPainter {
  const _GlassLightPainter({
    required Listenable repaint,
    required this.readCenter,
    required this.readStrength,
    required this.radius,
  }) : super(repaint: repaint);

  final Offset? Function() readCenter;
  final double Function() readStrength;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final strength = readStrength();
    if (strength <= 0) return;
    final bounds = Offset.zero & size;
    final focus = readCenter() ?? bounds.center;
    final reach = size.longestSide.clamp(40.0, 180.0);
    canvas.drawRRect(
      RRect.fromRectAndRadius(bounds, Radius.circular(radius)),
      Paint()
        ..shader = RadialGradient(
          colors: [
            Colors.white.withValues(alpha: 0.20 * strength),
            Colors.white.withValues(alpha: 0),
          ],
        ).createShader(Rect.fromCircle(center: focus, radius: reach)),
    );
  }

  @override
  bool shouldRepaint(covariant _GlassLightPainter oldDelegate) =>
      radius != oldDelegate.radius;
}
