// From Mornye (lib/theme/page_transitions.dart and
// lib/screens/main_shell.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder's parent. Changed for NocTune:
// the tabs in a widget of their own, over any view that shows one of them.

import 'package:flutter/material.dart';

import '../motion.dart';
import 'material_layer.dart';
import 'repainting_scale_transition.dart';

/// Changes the shown destination as Material does. Destinations have no order
/// in space, so the page shown fades out and the new one fades in where it
/// stands, instead of one sliding over the other.
class MaterialTabs extends StatefulWidget {
  const MaterialTabs({
    super.key,
    required this.index,
    required this.count,
    required this.animated,
    required this.builder,
  });

  final int index;

  /// How many destinations there are. When it changes, the indexes mean
  /// others than before, and the page shows at once.
  final int count;

  /// Off in the glass look, whose bar carries the change by itself.
  final bool animated;

  /// Builds the destinations with the given one shown.
  final Widget Function(int shown) builder;

  @override
  State<MaterialTabs> createState() => _MaterialTabsState();
}

class _MaterialTabsState extends State<MaterialTabs>
    with TickerProviderStateMixin {
  static const _exitTime = Duration(milliseconds: 90);

  late int _shown = widget.index;
  bool _leaving = false;

  // Building a destination for the first time can take several frames. Its
  // entrance is kept in step with a page pushed on the navigator.
  late final _enter = AnimationController(
    vsync: SteadyStartTicks(this, smoothGaps: true),
    duration: const Duration(milliseconds: 180),
    value: 1,
  );
  late final _exit = AnimationController(
    vsync: this,
    duration: _exitTime,
    value: 1,
  )..addListener(_onExit);
  late final _enterOpacity = CurvedAnimation(
    parent: _enter,
    curve: Easing.standardDecelerate,
  );
  late final _enterScale = CurvedAnimation(
    parent: _enter,
    curve: Easing.standardDecelerate,
  );

  /// One layer for both halves: the lower of the two.
  late final _opacity = AnimationMin<double>(_enterOpacity, _exit);
  late final _scale = Tween<double>(
    begin: MaterialTabTransition.enterScale,
    end: 1,
  ).animate(_enterScale);

  @override
  void didUpdateWidget(MaterialTabs oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.animated ||
        widget.count != oldWidget.count ||
        MediaQuery.disableAnimationsOf(context)) {
      _leaving = false;
      _shown = widget.index;
      _enter.value = 1;
      _exit.value = 1;
    } else if (widget.index != oldWidget.index) {
      _fadeThrough();
    }
  }

  @override
  void dispose() {
    _enterOpacity.dispose();
    _enterScale.dispose();
    _enter.dispose();
    _exit.dispose();
    super.dispose();
  }

  /// A change made while a page is still fading in starts from the opacity it
  /// has, and another destination during the fade out changes where it ends.
  /// Returning to the page still on screen cancels the exit in place.
  void _fadeThrough() {
    if (_leaving) {
      if (_shown != widget.index) return;
      _leaving = false;
      final restore = AppMotion.effectsFast(context);
      _exit.animateTo(1, duration: restore.duration, curve: restore.curve);
      // The outgoing page might itself have been partway through arriving.
      if (!_enter.isCompleted) _enter.forward();
      return;
    }
    final opacity = _opacity.value;
    _enter.stop();
    if (opacity <= .01) {
      _show();
      return;
    }
    _leaving = true;
    _exit
      ..value = opacity
      ..animateTo(
        0,
        duration: MotionPace.duration(_exitTime) * opacity,
        curve: Easing.standardAccelerate,
      );
  }

  void _onExit() {
    // The last tick can round to transparent a frame before the end. The
    // page changes on that tick, so a blank one is never painted.
    if (_leaving && _exit.value < 0.5 / 255) setState(_show);
  }

  /// Shows the wanted page and fades it in: its opacity on the effects
  /// spring, and a scale up from 92 percent on the standard spatial spring,
  /// whose overshoot stays far below a pixel. The fade starts a frame along,
  /// so the frame of the change already shows the new page.
  void _show() {
    _leaving = false;
    _shown = widget.index;
    final opacity = AppMotion.effects(context);
    // Frames stop with the fade on a phone that does not also zoom.
    final scale = MaterialMotionScope.allows(context, MaterialMotionTier.mid)
        ? MotionSpec(
            SpringCurve.standardDefault.duration,
            SpringCurve.standardDefault,
          ).paced
        : opacity;
    final total = opacity.duration > scale.duration
        ? opacity.duration
        : scale.duration;
    final micros = total.inMicroseconds;
    _enterOpacity.curve = Interval(
      0,
      opacity.duration.inMicroseconds / micros,
      curve: opacity.curve,
    );
    _enterScale.curve = Interval(
      0,
      scale.duration.inMicroseconds / micros,
      curve: scale.curve,
    );
    final along = SteadyStartTicks.frameFor(context).inMicroseconds / micros;
    _enter
      ..duration = total
      ..forward(from: along.clamp(0.0, 1.0));
    _exit.value = 1;
  }

  @override
  Widget build(BuildContext context) => MaterialTabTransition(
    opacity: _opacity,
    scale: _scale,
    child: widget.builder(_shown),
  );
}

/// The two halves of a Material tab switch share the shell's flat background.
/// Fading that color over the live page gives the same mix as fading the page
/// over the color, without blending a second full-size layer.
class MaterialTabTransition extends StatelessWidget {
  const MaterialTabTransition({
    super.key,
    required this.opacity,
    required this.scale,
    required this.child,
  });

  final Animation<double> opacity;
  final Animation<double> scale;
  final Widget child;

  /// Where an arriving destination's [scale] starts.
  static const double enterScale = 0.92;

  /// How far an arriving page's edges travel in all at most: a large
  /// phone's, so a wide pane grows by as many dp, not by its width.
  static const double _enterReach = 36;

  // Keep the zero-alpha paint and semantics cut-off of FadeTransition.
  static final _visible = CurveTween(curve: const Threshold(0.5 / 255));

  @override
  Widget build(BuildContext context) {
    final background = Theme.of(context).scaffoldBackgroundColor;
    final zoom = MaterialMotionScope.of(context)
        .atLeast(MaterialMotionTier.mid);
    final veiled = background.a == 1;
    // On a small motion budget, scaled live content is drawn directly.
    final direct =
        veiled && MaterialMotionScope.of(context) == MaterialMotionTier.low;
    return FadeTransition(
      opacity: veiled ? opacity.drive(_visible) : opacity,
      child: CustomPaint(
        foregroundPainter: veiled ? _TabFadePainter(opacity, background) : null,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final travel = constraints.maxWidth * (1 - enterScale);
            // The same way in, over at most [_enterReach].
            final reach = travel.isFinite && travel > _enterReach
                ? _enterReach / travel
                : 1.0;
            return RepaintingScaleTransition(
              scale: !zoom
                  ? kAlwaysCompleteAnimation
                  : reach == 1
                  ? scale
                  : scale.drive(Tween<double>(begin: 1 - reach, end: 1)),
              filterQuality: direct ? null : FilterQuality.low,
              child: child,
            );
          },
        ),
      ),
    );
  }
}

class _TabFadePainter extends CustomPainter {
  _TabFadePainter(this.opacity, this.color) : super(repaint: opacity);

  final Animation<double> opacity;
  final Color color;
  final _paint = Paint();

  @override
  void paint(Canvas canvas, Size size) {
    final alpha = 1 - opacity.value;
    if (alpha <= 0) return;
    canvas.drawRect(
      Offset.zero & size,
      _paint..color = color.withValues(alpha: alpha),
    );
  }

  @override
  bool shouldRepaint(_TabFadePainter old) =>
      old.opacity != opacity || old.color != color;
}
