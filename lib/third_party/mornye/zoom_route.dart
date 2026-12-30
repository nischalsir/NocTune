// From Mornye (lib/routes/card_page_route.dart and
// lib/routes/mornye_zoom_route.dart), https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder. Changed for NocTune:
// the glass route in one file, given its card by the caller; the desktop
// layout and its system back swipe are left out.

import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/cupertino.dart'
    show CupertinoPageTransition, CupertinoRouteTransitionMixin;
import 'package:flutter/gestures.dart' show HorizontalDragGestureRecognizer;
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import '../../core/theme/app_look.dart';
import 'material/card_page_route.dart';
import 'material/material_layer.dart'
    show MaterialMotionScope, MaterialMotionTier;
import 'material/steady_page_route.dart';
import 'motion.dart';

/// Opens a page out of the card whose [context] this is. In the Material look
/// it grows out of the card's outline, or slides in where that is too much.
Future<T?> pushFromCard<T>(
  BuildContext context, {
  required double cardRadius,
  required WidgetBuilder builder,
}) {
  Rect? bounds() {
    if (!context.mounted) return null;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    return MatrixUtils.transformRect(
      box.getTransformTo(null),
      Offset.zero & box.size,
    );
  }

  final navigator = Navigator.of(context);
  return navigator.push(
    !context.isMaterialLook
        ? MornyeZoomPageRoute<T>(
            builder: builder,
            cardRadius: cardRadius,
            cardBounds: bounds,
          )
        : _growsFrom(context, navigator, bounds())
        ? MaterialCardPageRoute<T>(
            builder: builder,
            cardRadius: cardRadius,
            cardBounds: bounds,
          )
        : SteadyPageRoute<T>(builder: builder),
  );
}

/// Whether a Material page grows out of [card]: only from one on screen. On a
/// low budget it slides in at its full size. Reduced motion keeps the card
/// route's immediate open and close.
bool _growsFrom(BuildContext context, NavigatorState navigator, Rect? card) {
  if (card == null ||
      (MaterialMotionScope.of(context) == MaterialMotionTier.low &&
          !MediaQuery.disableAnimationsOf(context))) {
    return false;
  }
  final space = navigator.overlay?.context.findRenderObject();
  if (space is! RenderBox || !space.hasSize) return false;
  final shown = MatrixUtils.transformRect(
    space.getTransformTo(null),
    Offset.zero & space.size,
  );
  // Most of it in sight: a card mostly scrolled away opens the usual way.
  final seen = card.intersect(shown);
  return !seen.isEmpty && seen.height >= card.height / 2;
}

/// A page that zooms out of the card it was opened from, as the platform's
/// music app opens an album: the whole page, scaled to the card's width with
/// its top on the card's, grows to fill the screen on a spring while the page
/// below dims. Closing shrinks it back onto the card, and a back swipe
/// shrinks it under the finger.
class MornyeZoomPageRoute<T> extends PageRoute<T> {
  MornyeZoomPageRoute({
    required this.builder,
    required this.cardBounds,
    this.cardRadius = 0,
    super.settings,
  });

  final WidgetBuilder builder;

  /// The card's corner radius, which the opening page starts from.
  final double cardRadius;

  /// The card's bounds on screen, or null once it is gone.
  final ValueGetter<Rect?> cardBounds;
  Rect? _lastCard;

  bool _dragging = false;
  double? _releasedAt;
  double? _poppedAt;
  double _releaseVelocity = 0;

  /// How dark the page below gets.
  static const double _scrim = 0.2;

  /// How far along the opening page is solid, about 70 ms into the spring.
  static const double _solidAt = 0.35;

  /// How close to the card a closing page is gone, so its slow last stretch
  /// does not linger as a ghost over the cards below.
  static const double _goneAt = 0.1;

  /// The corner radius of a page on its way, at its roundest.
  static const double _roundest = 32;

  /// How much a full back swipe shrinks the page.
  static const double _swipeShrink = 0.4;

  static const _settled = Tolerance(distance: 0.002, velocity: 0.02);
  static final _spring = SpringDescription.withDurationAndBounce(
    duration: const Duration(milliseconds: 350),
  );

  @override
  Color? get barrierColor => null;

  @override
  String? get barrierLabel => null;

  @override
  bool get maintainState => true;

  @override
  Duration get transitionDuration =>
      MotionPace.duration(const Duration(milliseconds: 500));

  @override
  void install() {
    super.install();
    controller!.addStatusListener((status) {
      if (status.isAnimating || _dragging) return;
      _releasedAt = null;
      _poppedAt = null;
    });
  }

  @override
  Simulation? createSimulation({required bool forward}) {
    final velocity = _releaseVelocity;
    _releaseVelocity = 0;
    final end = forward ? 1.0 : 0.0;
    final context = navigator?.context;
    if (context != null &&
        (MediaQuery.maybeDisableAnimationsOf(context) ?? false)) {
      return _Settled(end);
    }
    return SpringSimulation(
      MotionPace.spring(_spring),
      controller!.value,
      end,
      velocity,
      snapToEnd: true,
      tolerance: _settled,
    );
  }

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => Semantics(
    scopesRoute: true,
    explicitChildNodes: true,
    child: builder(context),
  );

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => _ZoomTransition(
    route: this,
    // A page pushed over this one moves it aside as it would any other.
    child: CupertinoPageTransition(
      primaryRouteAnimation: kAlwaysCompleteAnimation,
      secondaryRouteAnimation: secondaryAnimation,
      linearTransition: navigator?.userGestureInProgress ?? false,
      child: child,
    ),
  );

  // Only a page sliding in moves this one; a card zooming over it or the
  // player growing over it leaves it where it is.
  @override
  bool canTransitionTo(TransitionRoute<dynamic> nextRoute) =>
      nextRoute is PageRoute &&
      !nextRoute.fullscreenDialog &&
      (nextRoute is MaterialRouteTransitionMixin ||
          nextRoute is CupertinoRouteTransitionMixin);

  @override
  bool didPop(T? result) {
    if (_dragging) {
      // Closed some other way mid-swipe: it leaves from where the finger was.
      _dragging = false;
      _releasedAt = controller!.value;
      navigator?.didStopUserGesture();
    }
    final popped = super.didPop(result);
    if (popped) _poppedAt = controller!.value;
    return popped;
  }

  void _startDrag() {
    if (_dragging) return;
    _dragging = true;
    _releasedAt = null;
    navigator!.didStartUserGesture();
  }

  void _dragBy(double delta) {
    if (_dragging && isCurrent) controller!.value -= delta;
  }

  /// Ends an edge swipe let go at [velocity] screen widths a second toward
  /// closing, deciding as the system's page swipe does.
  void _release(double velocity) {
    if (!_dragging) return;
    _dragging = false;
    final navigator = this.navigator!;
    _releasedAt = controller!.value;
    final pop = velocity.abs() >= 1 ? velocity > 0 : controller!.value < 0.5;
    if (pop && isCurrent) {
      _releaseVelocity = math.min(-velocity, 0);
      navigator.pop();
    } else if (isActive) {
      _releaseVelocity = math.max(-velocity, 0);
      controller!.animateWith(createSimulation(forward: true)!);
    }
    navigator.didStopUserGesture();
  }

  /// A swipe whose detector went away mid-drag gives its gesture back.
  void _abandonDrag() {
    if (!_dragging) return;
    _dragging = false;
    final navigator = this.navigator;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (navigator?.mounted ?? false) navigator!.didStopUserGesture();
    });
  }

  /// The whole page at the card's width, its top on the card's.
  Rect _cardIn(Size size) {
    final card = _visibleCard(size);
    // A card off the screen: the page shrinks toward the middle instead.
    if (card == null) {
      return Rect.fromCenter(
        center: size.center(Offset.zero),
        width: size.width / 2,
        height: size.height / 2,
      );
    }
    return Rect.fromLTWH(
      card.left,
      card.top,
      card.width,
      size.height * card.width / size.width,
    );
  }

  /// The card in the overlay's coordinates, kept from when it was last seen.
  Rect? _visibleCard(Size size) {
    final space = navigator?.overlay?.context.findRenderObject() as RenderBox?;
    final card = cardBounds() ?? _lastCard;
    _lastCard = card;
    if (card == null || space == null || !space.attached) return null;
    final rect = MatrixUtils.inverseTransformRect(
      space.getTransformTo(null),
      card,
    );
    return rect.overlaps(Offset.zero & size) ? rect : null;
  }

  double _opacity(double t, {bool closing = false}) {
    // A partially open page leaves from the opacity it reached. Keep the
    // exit slope and shorten just the invisible tail of an early close.
    final from = closing
        ? _goneAt * ((_poppedAt ?? 1) / _solidAt).clamp(0.0, 1.0)
        : 0.0;
    return ((t - from) / (closing ? _solidAt - _goneAt : _solidAt)).clamp(
      0.0,
      1.0,
    );
  }

  /// The page under a back swipe: smaller as the finger goes, its trailing
  /// edge on the screen's.
  _Pose _swipePose(double t, Size size, TextDirection direction) {
    final pulled = (1 - t).clamp(0.0, 1.0);
    final scale = 1 - _swipeShrink * pulled;
    final width = size.width * scale;
    final height = size.height * scale;
    return _Pose(
      Rect.fromLTWH(
        direction == TextDirection.ltr ? size.width - width : 0,
        (size.height - height) / 2,
        width,
        height,
      ),
      _roundest * (pulled * 10).clamp(0.0, 1.0),
      1,
    );
  }

  _Pose _pose(Size size, TextDirection direction) {
    final controller = this.controller!;
    final full = _Pose(Offset.zero & size, 0, 1);
    if (!_dragging && controller.isCompleted) return full;
    final t = controller.value.clamp(0.0, 1.0);
    if (_dragging) return _swipePose(t, size, direction);
    final released = _releasedAt;
    final popped = _poppedAt;
    _Pose? swiped;
    if (released != null) {
      swiped = _swipePose(released, size, direction);
      // A cancelled swipe returns towards the full page until Back takes over.
      final at = popped ?? t;
      if (at > released) {
        swiped = _Pose.lerp(swiped, full, (at - released) / (1 - released));
      }
      if (popped == null) return swiped;
    }
    final card = _cardIn(size);
    if (swiped != null && popped != null) {
      final way = popped <= 0 ? 0.0 : (t / popped).clamp(0.0, 1.0);
      return _Pose(
        Rect.lerp(card, swiped.rect, way)!,
        lerpDouble(cardRadius, swiped.radius, way)!,
        _opacity(way),
      );
    }
    final rect = Rect.lerp(card, full.rect, t)!;
    // Rounder as it grows, and square where it meets the screen's edges.
    var inset = math.min(
      math.min(rect.left, rect.top),
      size.width - rect.right,
    );
    final below = size.height - rect.bottom;
    if (below >= 0) inset = math.min(inset, below);
    final radius = math.min(
      lerpDouble(cardRadius, _roundest, t)!,
      math.max(inset, cardRadius * (1 - t)),
    );
    return _Pose(
      rect,
      math.max(radius, 0),
      _opacity(t, closing: controller.status == AnimationStatus.reverse),
    );
  }

  /// The whole page scaled as a picture, including the text.
  Widget _buildZoom(TextDirection direction, Widget child) => LayoutBuilder(
    builder: (context, constraints) {
      final size = constraints.biggest;
      final pose = _pose(size, direction);
      final scale = size.width > 0 ? pose.rect.width / size.width : 1.0;
      final at = animation!.value.clamp(0.0, 1.0);
      return Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(color: Colors.black.withValues(alpha: _scrim * at)),
          Transform(
            transform: Matrix4.diagonal3Values(scale, scale, 1)
              ..setTranslationRaw(pose.rect.left, pose.rect.top, 0),
            filterQuality: scale == 1 ? null : FilterQuality.low,
            child: ClipRRect(
              clipBehavior: pose.radius > 0 ? Clip.antiAlias : Clip.none,
              borderRadius: BorderRadius.circular(
                scale > 0 ? pose.radius / scale : 0,
              ),
              child: Opacity(
                opacity: pose.opacity,
                child: RepaintBoundary(child: child),
              ),
            ),
          ),
        ],
      );
    },
  );
}

@immutable
class _Pose {
  const _Pose(this.rect, this.radius, this.opacity);

  final Rect rect;
  final double radius;
  final double opacity;

  static _Pose lerp(_Pose a, _Pose b, double t) => _Pose(
    Rect.lerp(a.rect, b.rect, t)!,
    lerpDouble(a.radius, b.radius, t)!,
    lerpDouble(a.opacity, b.opacity, t)!,
  );
}

/// A simulation already at its [end], for reduced motion.
class _Settled extends Simulation {
  _Settled(this.end);

  final double end;

  @override
  double x(double time) => end;

  @override
  double dx(double time) => 0;

  @override
  bool isDone(double time) => true;
}

/// The zooming page over a scrim, with the back swipe's edge above it.
class _ZoomTransition extends StatefulWidget {
  const _ZoomTransition({required this.route, required this.child});

  final MornyeZoomPageRoute<dynamic> route;
  final Widget child;

  @override
  State<_ZoomTransition> createState() => _ZoomTransitionState();
}

class _ZoomTransitionState extends State<_ZoomTransition> {
  /// The edge a back swipe starts from, at least this wide.
  static const double _edge = 20;

  late final HorizontalDragGestureRecognizer _recognizer =
      HorizontalDragGestureRecognizer(debugOwner: this)
        ..onStart = ((_) => widget.route._startDrag())
        ..onUpdate = ((details) => widget.route._dragBy(
          _logical(details.primaryDelta! / context.size!.width),
        ))
        ..onEnd = ((details) => widget.route._release(
          _logical(details.velocity.pixelsPerSecond.dx / context.size!.width),
        ))
        ..onCancel = (() => widget.route._release(0));

  @override
  void dispose() {
    _recognizer.dispose();
    widget.route._abandonDrag();
    super.dispose();
  }

  double _logical(double value) =>
      Directionality.of(context) == TextDirection.rtl ? -value : value;

  void _handlePointerDown(PointerDownEvent event) {
    if (widget.route.popGestureEnabled) _recognizer.addPointer(event);
  }

  @override
  Widget build(BuildContext context) {
    final direction = Directionality.of(context);
    final padding = MediaQuery.paddingOf(context);
    final edge = direction == TextDirection.rtl ? padding.right : padding.left;
    return Stack(
      fit: StackFit.expand,
      children: [
        AnimatedBuilder(
          animation: widget.route.animation!,
          child: widget.child,
          builder: (_, child) => widget.route._buildZoom(direction, child!),
        ),
        PositionedDirectional(
          start: 0,
          width: math.max(edge, _edge),
          top: 0,
          bottom: 0,
          child: Listener(
            onPointerDown: _handlePointerDown,
            behavior: HitTestBehavior.translucent,
          ),
        ),
      ],
    );
  }
}
