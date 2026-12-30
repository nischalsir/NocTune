// From Mornye (lib/routes/card_page_route.dart and
// lib/routes/material_card_route.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder's parent. Changed for NocTune:
// both in one file, for the Material look only.

import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import '../motion.dart';
import 'material_layer.dart';
import 'phone_page_transition.dart';

/// A Material phone page that grows out of the card it was opened from.
///
/// Its outline goes from the card's to the screen's on the slow spatial
/// spring, and the page, drawn at the outline's width with its top on the
/// outline's, fades in over the card within the first third of the way.
/// Back shrinks it onto the card, which shows through again in the last
/// stretch. A back swipe draws it in under the finger as any Material page,
/// and a card that is gone sends it off as the usual card.
class MaterialCardPageRoute<T> extends CardPageRoute<T> {
  MaterialCardPageRoute({
    required super.builder,
    required super.cardBounds,
    super.cardRadius,
    super.settings,
  });

  // Only the spring uses this clock. Swipes still set the position directly.
  @override
  bool get smoothFrameGaps => true;

  /// How dark the page below gets, as under a pushed Material page.
  static const double _scrim = 0.32;

  /// The same fade in either direction so an interrupted opening continues
  /// at the opacity already on screen.
  static const double _solidAt = 0.3;

  @override
  double pageOpacity(double t, {bool closing = false}) =>
      (t / _solidAt).clamp(0.0, 1.0);

  /// The outline's corners at their roundest, the leaving card's radius.
  static const double _roundest = 28;

  /// The leaving card's scale, and how far it draws in at most on a wide
  /// screen, as [MaterialPhonePageTransitionsBuilder]'s.
  static const double _cardScale = 0.88;
  static const double _cardInset = 32;

  // End the pop as the page's alpha rounds to zero. Waiting for the spring's
  // velocity to settle would leave an invisible scrim intercepting taps.
  @override
  Tolerance get closingTolerance => const Tolerance(
    distance: _solidAt * 0.5 / 255,
    velocity: double.infinity,
  );

  @override
  SpringDescription get spring =>
      MotionPace.spring(Springs.standardSlowSpatial);

  @override
  Duration get transitionDuration =>
      MotionPace.duration(const Duration(milliseconds: 500));

  @override
  void handleStartBackGesture({double progress = 0}) {
    dragging = true;
    releasedAt = null;
    super.handleStartBackGesture(progress: progress);
  }

  @override
  void handleCommitBackGesture() {
    _release();
    super.handleCommitBackGesture();
  }

  @override
  void handleCancelBackGesture() {
    _release();
    // Another Back may already have popped the page during the gesture.
    if (isActive) controller!.animateWith(createSimulation(forward: true)!);
    navigator?.didStopUserGesture();
  }

  void _release() {
    if (!dragging) return;
    dragging = false;
    releasedAt = controller!.value;
  }

  @override
  bool didPop(T? result) {
    _release();
    if (releasedAt != null) poppedAt = controller!.value;
    return super.didPop(result);
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => buildCardTransition(
    direction: Directionality.of(context),
    roundest: _roundest,
    scrim: _scrim,
    // A page pushed over this one moves it aside as it would any other.
    child: const MaterialPhonePageTransitionsBuilder().buildTransitions(
      this,
      context,
      kAlwaysCompleteAnimation,
      secondaryAnimation,
      child,
    ),
  );

  // Only a page sliding in moves this one; a card growing over it leaves it
  // where it is.
  @override
  bool canTransitionTo(TransitionRoute<dynamic> nextRoute) =>
      nextRoute is PageRoute &&
      !nextRoute.fullscreenDialog &&
      nextRoute is MaterialRouteTransitionMixin;

  /// The usual Material leaving card at [t]: drawn in and rounded first,
  /// then off to the trailing side.
  @override
  CardPose swipePose(double t, Size size, TextDirection direction) {
    final time = (1 - t).clamp(0.0, 1.0);
    final drawnIn = Easing.standard.transform(time);
    var shrink = 1 - _cardScale;
    if (size.width > 0) {
      shrink = math.min(shrink, _cardInset * 2 / size.width);
    }
    final scale = 1 - shrink * drawnIn;
    final away = Curves.easeInCubic.transform(time) * size.width;
    final center = size.center(Offset.zero);
    return CardPose(
      Rect.fromCenter(
        center: center.translate(
          direction == TextDirection.rtl ? -away : away,
          0,
        ),
        width: size.width * scale,
        height: size.height * scale,
      ),
      _roundest * drawnIn,
      1,
    );
  }
}

/// A page opening from a card. It follows the card as it scrolls and can
/// return to it even if Back interrupts a cancelled swipe.
abstract class CardPageRoute<T> extends PageRoute<T> with SteadyStartRoute<T> {
  CardPageRoute({
    required this.builder,
    required ValueGetter<Rect?> cardBounds,
    this.cardRadius = 0,
    super.settings,
  }) : _cardBounds = cardBounds;

  final WidgetBuilder builder;
  final double cardRadius;
  final ValueGetter<Rect?> _cardBounds;
  Rect? _lastCard;

  @protected
  bool dragging = false;
  @protected
  double? releasedAt;
  @protected
  double? poppedAt;
  @protected
  double releaseVelocity = 0;

  static const _settled = Tolerance(distance: 0.002, velocity: 0.02);
  @protected
  Tolerance get closingTolerance => _settled;
  @protected
  SpringDescription get spring;

  @override
  Color? get barrierColor => null;

  @override
  String? get barrierLabel => null;

  @override
  bool get maintainState => true;

  @override
  void install() {
    super.install();
    controller!.addStatusListener((status) {
      if (status.isAnimating || dragging) return;
      releasedAt = null;
      poppedAt = null;
    });
  }

  @override
  Simulation? createSimulation({required bool forward}) {
    final velocity = releaseVelocity;
    releaseVelocity = 0;
    final end = forward ? 1.0 : 0.0;
    final context = navigator?.context;
    if (context != null &&
        (MediaQuery.maybeDisableAnimationsOf(context) ?? false)) {
      return _Settled(end);
    }
    return SpringSimulation(
      spring,
      controller!.value,
      end,
      velocity,
      snapToEnd: true,
      tolerance: forward ? _settled : closingTolerance,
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

  /// The card in the overlay's coordinates, kept from when it was last seen.
  @protected
  Rect? cardIn(Size size) {
    final space = navigator?.overlay?.context.findRenderObject() as RenderBox?;
    final card = _cardBounds() ?? _lastCard;
    _lastCard = card;
    if (card == null || space == null || !space.attached) return null;
    final rect = MatrixUtils.inverseTransformRect(
      space.getTransformTo(null),
      card,
    );
    return rect.overlaps(Offset.zero & size) ? rect : null;
  }

  @protected
  CardPose swipePose(double t, Size size, TextDirection direction);
  @protected
  double pageOpacity(double t, {bool closing = false});

  CardPose _pose(Size size, TextDirection direction, double roundest) {
    final controller = this.controller!;
    final full = CardPose(Offset.zero & size, 0, 1);
    if (!dragging && controller.isCompleted) return full;
    final t = controller.value.clamp(0.0, 1.0);
    if (dragging) return swipePose(t, size, direction);
    final released = releasedAt;
    final popped = poppedAt;
    CardPose? swiped;
    if (released != null) {
      swiped = swipePose(released, size, direction);
      // A cancelled swipe returns towards the full page until Back takes over.
      final at = popped ?? t;
      if (at > released) {
        swiped = CardPose.lerp(swiped, full, (at - released) / (1 - released));
      }
      if (popped == null) return swiped;
    }
    final card = cardIn(size);
    if (card == null) return swipePose(t, size, direction);
    if (swiped != null && popped != null) {
      final way = popped <= 0 ? 0.0 : (t / popped).clamp(0.0, 1.0);
      return CardPose(
        Rect.lerp(card, swiped.rect, way)!,
        lerpDouble(cardRadius, swiped.radius, way)!,
        pageOpacity(way),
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
      lerpDouble(cardRadius, roundest, t)!,
      math.max(inset, cardRadius * (1 - t)),
    );
    return CardPose(
      rect,
      math.max(radius, 0),
      pageOpacity(t, closing: controller.status == AnimationStatus.reverse),
    );
  }

  /// Reveals the live page inside the card's outline.
  Widget buildCardTransition({
    required TextDirection direction,
    required double roundest,
    required double scrim,
    required Widget child,
  }) => LayoutBuilder(
    builder: (context, constraints) {
      final size = constraints.biggest;
      final pose = _pose(size, direction, roundest);
      final scale = size.width > 0 ? pose.rect.width / size.width : 1.0;
      final at = animation!.value.clamp(0.0, 1.0);
      final radius = pose.radius / scale;
      return Stack(
        fit: StackFit.expand,
        children: [
          if (at < 1)
            ColoredBox(color: Colors.black.withValues(alpha: scrim * at)),
          Transform(
            transform: Matrix4.diagonal3Values(scale, scale, 1)
              ..setTranslationRaw(pose.rect.left, pose.rect.top, 0),
            child: ClipRRect(
              clipBehavior: pose.radius > 0 || scale != 1
                  ? Clip.antiAlias
                  : Clip.none,
              clipper: _OutlineClip(pose.rect.height / scale, radius),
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
class CardPose {
  const CardPose(this.rect, this.radius, this.opacity);

  final Rect rect;
  final double radius;
  final double opacity;

  static CardPose lerp(CardPose a, CardPose b, double t) => CardPose(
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

/// The page's top [height] with [radius] corners, in the page's coordinates.
class _OutlineClip extends CustomClipper<RRect> {
  const _OutlineClip(this.height, this.radius);

  final double height;
  final double radius;

  @override
  RRect getClip(Size size) => RRect.fromRectAndRadius(
    Rect.fromLTWH(0, 0, size.width, math.min(height, size.height)),
    Radius.circular(radius),
  );

  @override
  bool shouldReclip(_OutlineClip oldClipper) =>
      oldClipper.height != height || oldClipper.radius != radius;
}
