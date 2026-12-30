// From Mornye (lib/theme/page_transitions.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder's parent. Changed for NocTune:
// the phone's page change and back swipe only.

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'material_layer.dart';
import 'repainting_slide_transition.dart';

/// The Material phone push. The page it covers moves aside and fades to the
/// page colour within the first sixth of the push; the new page comes from a
/// third of the width away and fades in just behind it, so no two pages are
/// read through each other and its last few dp uncover only the page colour.
///
/// Going back, the page leaves as a card: it draws in, rounds its corners and
/// takes an outline first, then slides off over the page below, which is
/// already back in place and clears from the page colour as it is uncovered.
class MaterialPhonePageTransitionsBuilder extends PageTransitionsBuilder {
  const MaterialPhonePageTransitionsBuilder();

  static const Duration _duration = Duration(milliseconds: 350);

  /// Where the arriving page starts and how far the covered page moves, as
  /// fractions of the width, no further than on a large phone.
  static const double _enterShift = 1 / 3;
  static const double _coveredShift = 0.25;
  static const double _enterReach = 160;
  static const double _coveredReach = 120;

  /// The leaving card at the moment it slides away.
  static const double _cardScale = 0.88;
  static const double _cardInset = 32;
  static const double _cardRadius = 28;

  static final Animatable<double> _move = CurveTween(curve: Easing.standard);

  /// Where in a push the covered page has faded to the page colour, and
  /// where the arriving page starts and ends fading in.
  static const double _hiddenAt = 0.16;
  static const double _arriveFrom = 0.08;
  static const double _arrivedAt = 0.34;

  static final Animatable<double> _hide = CurveTween(
    curve: const Interval(0, _hiddenAt),
  );

  static final Animatable<double> _arrive = CurveTween(
    curve: const Interval(_arriveFrom, _arrivedAt),
  );

  /// Going back, the page below starts this far faded to the page colour,
  /// enough to stay apart from the card above, and clears as the card
  /// slides off it.
  static const double _revealVeil = 0.6;

  static final Animatable<double> _reveal = Tween<double>(
    begin: _revealVeil,
    end: 0,
  ).chain(CurveTween(curve: Curves.easeInCubic));

  static final Animatable<double> _uncover = Tween<double>(
    begin: 1,
    end: 0,
  ).chain(_move);

  /// How far a full back swipe draws the page in as a card.
  static const double _backPreview = 0.8;

  static final Expando<bool> _pages = Expando<bool>();

  /// Whether [route] moves by this builder, so a back swipe can seek its pop.
  static bool moves(Route<dynamic> route) => _pages[route] ?? false;

  /// The value of a page's animation for a back swipe at [progress]: the
  /// card draws in evenly under the finger.
  static double backSwipeValue(double progress) =>
      1 - curveTimeFor(Easing.standard, _backPreview * progress.clamp(0, 1));

  @override
  Duration get transitionDuration => _duration;

  @override
  Duration get reverseTransitionDuration => _duration;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    _pages[route] = true;
    return _PhonePageTransition(
      animation: animation,
      secondaryAnimation: secondaryAnimation,
      child: child,
    );
  }
}

/// A phone page between the page it covers and the page that covers it.
///
/// Which way each animation plays is read from the end it left and held
/// until it rests: a back swipe seeks the pop while the animation still
/// reports forward, and a cancelled one returns the way it came.
class _PhonePageTransition extends StatefulWidget {
  const _PhonePageTransition({
    required this.animation,
    required this.secondaryAnimation,
    required this.child,
  });

  final Animation<double> animation;
  final Animation<double> secondaryAnimation;
  final Widget child;

  @override
  State<_PhonePageTransition> createState() => _PhonePageTransitionState();
}

// Navigator supplies a fresh focus and pointer wrapper on every tick.
// Deliver it to the leaf without rebuilding the transitions around it.
class _RouteContent extends InheritedWidget {
  const _RouteContent({required this.page, required super.child});

  final Widget page;

  static Widget read(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_RouteContent>()!.page;

  @override
  bool updateShouldNotify(_RouteContent oldWidget) =>
      !identical(page, oldWidget.page);
}

class _PhonePageTransitionState extends State<_PhonePageTransition> {
  final ProxyAnimation _enter = ProxyAnimation();
  final ProxyAnimation _leave = ProxyAnimation();
  final ProxyAnimation _covered = ProxyAnimation();
  final _shade = ValueNotifier<double>(0);
  final ProxyAnimation _landing = ProxyAnimation();
  late final Listenable _cardTicks = Listenable.merge([_leave, _landing]);
  late final Animation<double> _opacity = MaterialPhonePageTransitionsBuilder
      ._arrive
      .animate(_enter);
  late final Widget _surface = Builder(builder: _buildSurface);

  late AnimationStatus _pageStatus = widget.animation.status;
  late AnimationStatus _coverStatus = widget.secondaryAnimation.status;
  late bool _leaving = _pageStatus == AnimationStatus.reverse;
  late bool _uncovering = _coverStatus == AnimationStatus.reverse;

  @override
  void initState() {
    super.initState();
    widget.animation.addStatusListener(_pageChanged);
    widget.secondaryAnimation.addStatusListener(_coverChanged);
    _covered.addListener(_updateShade);
    _connect();
  }

  @override
  void didUpdateWidget(_PhonePageTransition oldWidget) {
    super.didUpdateWidget(oldWidget);
    final page = !identical(oldWidget.animation, widget.animation);
    final cover = !identical(
      oldWidget.secondaryAnimation,
      widget.secondaryAnimation,
    );
    if (!page && !cover) return;
    // Reduced motion swaps a resting animation for the live one when a
    // back swipe starts: the swap is where the live one left rest.
    if (page) {
      oldWidget.animation.removeStatusListener(_pageChanged);
      widget.animation.addStatusListener(_pageChanged);
      _leaving = _fromTop(widget.animation, _pageStatus, _leaving);
      _pageStatus = widget.animation.status;
    }
    if (cover) {
      oldWidget.secondaryAnimation.removeStatusListener(_coverChanged);
      widget.secondaryAnimation.addStatusListener(_coverChanged);
      _uncovering = _fromTop(
        widget.secondaryAnimation,
        _coverStatus,
        _uncovering,
      );
      _coverStatus = widget.secondaryAnimation.status;
    }
    _connect();
  }

  @override
  void dispose() {
    widget.animation.removeStatusListener(_pageChanged);
    widget.secondaryAnimation.removeStatusListener(_coverChanged);
    _covered.removeListener(_updateShade);
    _shade.dispose();
    super.dispose();
  }

  /// Whether [animation], [held] so far, plays from its completed end. Read
  /// where it leaves rest, from the end it is nearer: a route laid out
  /// offstage for its first frame reports completed before it has moved.
  static bool _fromTop(
    Animation<double> animation,
    AnimationStatus last,
    bool held,
  ) => animation.status.isAnimating && !last.isAnimating
      ? animation.value > 0.5
      : held;

  void _pageChanged(AnimationStatus status) {
    final leaving = _fromTop(widget.animation, _pageStatus, _leaving);
    _pageStatus = status;
    if (leaving == _leaving) return;
    _leaving = leaving;
    _connect();
  }

  void _coverChanged(AnimationStatus status) {
    final uncovering = _fromTop(
      widget.secondaryAnimation,
      _coverStatus,
      _uncovering,
    );
    _coverStatus = status;
    if (uncovering == _uncovering) return;
    _uncovering = uncovering;
    _connect();
  }

  // Parents are swapped under widgets that stay, so the page keeps its state.
  void _connect() {
    final page = widget.animation;
    _enter.parent = _leaving ? kAlwaysCompleteAnimation : page;
    _leave.parent = _leaving
        ? ReverseAnimation(page)
        : kAlwaysDismissedAnimation;
    // A pushed page lands as the card a popped page leaves as, so the two
    // read as one movement both ways.
    _landing.parent = _leaving
        ? kAlwaysDismissedAnimation
        : ReverseAnimation(
            MaterialPhonePageTransitionsBuilder._move.animate(page),
          );
    // Each direction starts fast: the covered page is back in place while
    // the card above it is still leaving.
    final cover = widget.secondaryAnimation;
    _covered.parent = _uncovering
        ? MaterialPhonePageTransitionsBuilder._uncover.animate(
            ReverseAnimation(cover),
          )
        : MaterialPhonePageTransitionsBuilder._move.animate(cover);
    _updateShade();
  }

  // The veil stops changing early in a push. Keep moving the page for
  // Hero coordinates without updating visibility or tickers again.
  void _updateShade() {
    final progress = widget.secondaryAnimation.value;
    _shade.value = _uncovering
        ? MaterialPhonePageTransitionsBuilder._reveal.transform(1 - progress)
        : MaterialPhonePageTransitionsBuilder._hide.transform(progress);
  }

  @override
  Widget build(BuildContext context) =>
      _RouteContent(page: widget.child, child: _surface);

  Widget _buildSurface(BuildContext context) {
    // On a small motion budget, keep the page full size. Scaling live text
    // can rasterize every glyph at a different size on each frame.
    final slideOnly =
        MaterialMotionScope.of(context) == MaterialMotionTier.low;
    final width = MediaQuery.sizeOf(context).width;
    final direction = Directionality.of(context) == TextDirection.rtl ? -1 : 1;
    double shift(double fraction, double limit) =>
        direction *
        (width > 0
            ? math.min(fraction, limit / width)
            : fraction);
    final enter = shift(
      MaterialPhonePageTransitionsBuilder._enterShift,
      MaterialPhonePageTransitionsBuilder._enterReach,
    );
    final covered = shift(
      MaterialPhonePageTransitionsBuilder._coveredShift,
      MaterialPhonePageTransitionsBuilder._coveredReach,
    );
    return FadeTransition(
      opacity: _opacity,
      child: RepaintingSlideTransition(
        position: Tween<Offset>(
          begin: Offset(enter, 0),
          end: Offset.zero,
        ).chain(MaterialPhonePageTransitionsBuilder._move).animate(_enter),
        child: _LeavingCard(
          ticks: slideOnly ? _leave : _cardTicks,
          progress: _leave,
          landing: _landing,
          slideOnly: slideOnly,
          child: _CoveredPage(
            shade: _shade,
            child: RepaintingSlideTransition(
              position: Tween<Offset>(
                begin: Offset.zero,
                end: Offset(-covered, 0),
              ).animate(_covered),
              child: const Builder(builder: _RouteContent.read),
            ),
          ),
        ),
      ),
    );
  }
}

/// A page with a transition of its own that the system back swipe can seek.
abstract interface class SwipedBackRoute {
  /// The value of the page's animation for a back swipe at [progress].
  double backSwipeValue(double progress);
}

/// An editor or local history entry can appear after the preview starts.
/// Checking popGestureEnabled again would reject every partial animation.
bool canFinishBackSwipe(PageRoute<dynamic> page) =>
    page.isCurrent &&
    !page.willHandlePopInternally &&
    page.popDisposition == RoutePopDisposition.pop;

/// Lets a Material phone page, or one that grows out of a tile, follow the
/// system back swipe: the swipe seeks the page's own pop, and letting go
/// finishes it or puts the page back.
///
/// One observer for the app, given the navigators a back press pops from in
/// order, so the swipe reaches the route a press would (flutter#152323).
class PageBackSwipe with WidgetsBindingObserver {
  PageBackSwipe(this._navigators);

  final Iterable<NavigatorState?> Function() _navigators;
  PageRoute<dynamic>? _page;
  final _watched = Expando<bool>();

  PageRoute<dynamic>? _target() {
    for (final navigator in _navigators()) {
      if (navigator == null) continue;
      Route<dynamic>? top;
      navigator.popUntil((route) {
        top = route;
        return true;
      });
      final route = top;
      // A first route with no objection passes the press on, as maybePop
      // does; any other answer ends the search at this navigator.
      if (route == null || route.popDisposition == RoutePopDisposition.bubble) {
        continue;
      }
      return route is PageRoute &&
              (MaterialPhonePageTransitionsBuilder.moves(route) ||
                  route is SwipedBackRoute) &&
              route.popGestureEnabled
          ? route
          : null;
    }
    return null;
  }

  double _value(PageRoute<dynamic> page, double progress) => switch (page) {
    final SwipedBackRoute own => own.backSwipeValue(progress),
    _ => MaterialPhonePageTransitionsBuilder.backSwipeValue(progress),
  };

  @override
  bool handleStartBackGesture(PredictiveBackEvent backEvent) {
    final page = _page = backEvent.isButtonEvent ? null : _target();
    if (page == null) return false;
    page.handleStartBackGesture(progress: _value(page, backEvent.progress));
    // Removing the route can detach it from the navigator before Android
    // sends cancel or commit. Watch once per route, even after many swipes.
    if (_watched[page] != true) {
      _watched[page] = true;
      final owner = page.navigator!;
      page.completed.then((_) {
        if (_page != page) return;
        _page = null;
        if (owner.mounted && owner.userGestureInProgress) {
          owner.didStopUserGesture();
        }
      });
    }
    return true;
  }

  @override
  void handleUpdateBackGestureProgress(PredictiveBackEvent backEvent) {
    final page = _page;
    page?.handleUpdateBackGestureProgress(
      progress: _value(page, backEvent.progress),
    );
  }

  @override
  void handleCommitBackGesture() {
    final page = _page;
    _page = null;
    if (page == null) return;
    if (!canFinishBackSwipe(page)) {
      page.handleCancelBackGesture();
      return;
    }
    // Popped inside the gesture, the page leaves from where the finger
    // left it; the framework's own commit starts over from the full page.
    final navigator = page.navigator;
    navigator?.pop();
    navigator?.didStopUserGesture();
  }

  @override
  void handleCancelBackGesture() {
    _page?.handleCancelBackGesture();
    _page = null;
  }
}

/// A page on its way out: smaller and rounder on the standard curve, and
/// off to the trailing side on a cubic one, which barely moves at first. A
/// page on its way in has the same card shape for the travel [landing] has
/// left, and fills the screen as it comes to rest.
class _LeavingCard extends AnimatedWidget {
  const _LeavingCard({
    required Listenable ticks,
    required this.progress,
    required this.landing,
    required this.slideOnly,
    required this.child,
  }) : super(listenable: ticks);

  final Animation<double> progress;
  final Animation<double> landing;
  final bool slideOnly;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final time = progress.value;
    final back = time > 0 ? Easing.standard.transform(time) : 0.0;
    final drawnIn = slideOnly
        ? 0.0
        : time > 0
        ? back
        : landing.value;
    final direction = Directionality.of(context) == TextDirection.rtl ? -1 : 1;
    // A wide card draws in by no more than a large phone's does.
    final width = MediaQuery.sizeOf(context).width;
    var shrink = 1 - MaterialPhonePageTransitionsBuilder._cardScale;
    if (width > 0) {
      shrink = math.min(
        shrink,
        MaterialPhonePageTransitionsBuilder._cardInset * 2 / width,
      );
    }
    final radius = BorderRadius.circular(
      MaterialPhonePageTransitionsBuilder._cardRadius * drawnIn,
    );
    // Outlined as it draws in, so it stays apart from the page below even
    // where both are the same black.
    final outline = Theme.of(context).colorScheme.outlineVariant;
    // The back swipe already maps the finger through the inverse of
    // Easing.standard. Use that curve for a direct, size-preserving slide.
    final distance = slideOnly ? back : Curves.easeInCubic.transform(time);
    return FractionalTranslation(
      translation: Offset(distance * direction, 0),
      child: Transform.scale(
        scale: 1 - shrink * drawnIn,
        filterQuality: drawnIn > 0 ? FilterQuality.medium : null,
        // Always in the tree, so the page keeps its state when it leaves.
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: drawnIn > 0
              ? BoxDecoration(
                  borderRadius: radius,
                  border: Border.all(
                    color: outline.withValues(alpha: outline.a * drawnIn),
                  ),
                )
              : const BoxDecoration(),
          child: ClipRRect(
            clipBehavior: drawnIn > 0 ? Clip.antiAlias : Clip.none,
            borderRadius: radius,
            child: child,
          ),
        ),
      ),
    );
  }
}

/// The moving page fades to the app surface.
class _CoveredPage extends AnimatedWidget {
  const _CoveredPage({required this.shade, required this.child})
    : super(listenable: shade);

  final ValueNotifier<double> shade;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final amount = shade.value;
    final page = Theme.of(context).scaffoldBackgroundColor;
    final tint = page.withValues(alpha: page.a * amount);
    final visible = tint.a < 1;
    return DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(color: tint),
      // The veil can be solid long before Navigator mutes the route.
      // Skip its paint and tickers together, keeping layout and Hero positions.
      child: Visibility.maintain(
        visible: visible,
        child: ColoredBox(
          color: amount > 0 ? page : Colors.transparent,
          child: TickerMode(enabled: visible, child: child),
        ),
      ),
    );
  }
}
