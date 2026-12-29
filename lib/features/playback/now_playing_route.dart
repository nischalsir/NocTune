import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import '../../third_party/mornye/drag_region.dart';
import '../../third_party/mornye/growing_player.dart';
import '../../third_party/mornye/motion.dart';
import '../../third_party/mornye/player_background.dart';

/// Marks the mini-player's surface, which the full player grows out of, and
/// its cover, which rises to become the player's.
final miniPlayerSurfaceKey = GlobalKey();
final miniPlayerCoverKey = GlobalKey();

/// Marks the cover on the player's page, where the rising one lands.
final playerCoverKey = GlobalKey();

/// Marks the player's background, which draws a full screen cover.
final playerBackgroundKey = GlobalKey();

/// How much a full screen cover shows on the page. A closing player hands it
/// over to the copy that lands on the mini-player.
final playerFullCoverOpacity = ValueNotifier<double>(1);

/// How far the growing player has pushed the navigation bar down, in logical
/// pixels. The bar moves its tabs by this much, which keeps them just under
/// the player's lower edge until they are off the screen.
final playerBarPush = ValueNotifier<double>(0);

/// How far a player dragged shut has carried the mini-player past its place.
final miniPlayerDip = ValueNotifier<double>(0);

/// True while a cover is on its way between the mini-player and the player.
/// Both hide their own meanwhile.
final playerCoverFlying = ValueNotifier<bool>(false);

typedef _MiniPlayer = ({Rect surface, Rect cover});

_MiniPlayer? _miniPlayerNow() {
  Rect? boundsOf(GlobalKey key) {
    final box = key.currentContext?.findRenderObject();
    return box is RenderBox && box.hasSize
        ? box.localToGlobal(Offset.zero) & box.size
        : null;
  }

  final surface = boundsOf(miniPlayerSurfaceKey);
  final cover = boundsOf(miniPlayerCoverKey);
  return surface == null || cover == null
      ? null
      : (surface: surface, cover: cover);
}

// Close enough to the end to stop: well under a pixel, and all but still.
const _atRest = Tolerance(distance: 0.0005, velocity: 0.005);

/// Opens the full player out of the mini-player: its surface grows from
/// where the mini-player is until it fills the screen, with the cover rising
/// ahead of it and the navigation bar pushed down below it, and shrinks back
/// into the mini-player on the way out. With no mini-player on screen the
/// page slides up over the app instead.
///
/// Dragging down anywhere that isn't a control slides the page down with the
/// finger; letting go closes it or settles it back, depending on how far and
/// how fast it was moving, and carries on at the speed it had. A drag up on
/// the mini-player opens it the same way: see [startDragUp].
class NowPlayingRoute extends PageRoute<void> {
  NowPlayingRoute({required this.child, required this.cover})
    : super(fullscreenDialog: true);

  final Widget child;

  /// The cover as it flies.
  final Widget cover;

  /// The page keeps its state when it moves from a drag up into the route.
  final _pageKey = GlobalKey();

  /// Where the mini-player is; null slides the page up instead.
  _MiniPlayer? _mini;
  Size _screen = Size.zero;

  /// The size of the screen [_mini] was measured on.
  Size _miniScreen = Size.zero;

  /// What the page looked like when it began to close.
  ({
    Rect surface,
    Rect? cover,
    bool fullCover,
    double radius,
    double opacity,
    double value,
  })?
  _closing;

  /// The page is being slid down whole, rather than shrunk.
  bool _sliding = false;
  bool _draggedShut = false;

  /// Where a drag up on the mini-player let go.
  double _startAt = 0;

  /// The speed the finger let go at, in parts of the way a second.
  double _velocity = 0;
  LandingSimulation? _landing;

  /// The furthest a drag up opens the player before it is let go.
  static const maxDragUp = 0.95;

  /// The surface is solid once a fifth of the way open.
  static const _solidBy = 0.2;

  /// Closing, the page stays whole for the first third of the way.
  static const _pageFade = Interval(0.3, 1);

  /// Where a full screen cover gives way to the copy that lands: as the page
  /// starts to fade, and quickly, so the two are not read as two covers.
  static const _coverSwap = Interval(0.3, 0.5);

  /// Let go at rest with less than this much of the way left, it closes.
  static const _closeBelow = 0.7;

  @override
  bool get opaque => true;

  @override
  Color? get barrierColor => null;

  @override
  String? get barrierLabel => null;

  @override
  bool get maintainState => true;

  @override
  Duration get transitionDuration => MornyeMotion.standard.duration;

  @override
  Duration get reverseTransitionDuration =>
      MotionPace.duration(const Duration(milliseconds: 500));

  double get _value => controller?.value ?? 0;

  // ---- Where everything is at [value] of the way open ----

  double _closed(double value) => (1 - value / _closing!.value).clamp(0.0, 1.0);

  Rect _surfaceAt(double value) {
    final screen = Offset.zero & _screen;
    if (_closing case final from?) {
      return Rect.lerp(from.surface, _mini!.surface, _closed(value))!;
    }
    if (_mini == null || _sliding) {
      return screen.translate(0, screen.height * (1 - value));
    }
    return Rect.lerp(_mini!.surface, screen, value)!;
  }

  double _radiusAt(double value) {
    if (_closing case final from?) {
      final to = kPlayerSurfaceRadius;
      return from.radius + (to - from.radius) * _closed(value);
    }
    return _mini == null || _sliding
        ? _surfaceAt(value).top.clamp(0.0, kPlayerSurfaceRadius)
        : kPlayerSurfaceRadius * (1 - value);
  }

  double _opacityAt(double value) {
    if (_closing case final from?) {
      return from.opacity * (1 - _pageFade.transform(_closed(value)));
    }
    return _mini == null || _sliding || _startAt > 0
        ? 1
        : (value / _solidBy).clamp(0.0, 1.0);
  }

  /// Where the page's own cover rests, on the page.
  Rect? _restingCover() {
    final page = _pageKey.currentContext?.findRenderObject();
    final cover = playerCoverKey.currentContext?.findRenderObject();
    if (page is! RenderBox || cover is! RenderBox || !cover.hasSize) {
      return null;
    }
    return MatrixUtils.transformRect(
      cover.getTransformTo(page),
      Offset.zero & cover.size,
    );
  }

  /// Where a full screen cover is on the page, or null when it shows none.
  Rect? _fullCover() {
    final background = playerBackgroundKey.currentWidget;
    return background is MornyePlayerBackground && background.artwork != null
        ? Offset.zero & Size.square(_screen.width)
        : null;
  }

  /// Where the flying cover is, or null when none flies.
  Rect? _coverAt(double value) {
    if (_closing case final from?) {
      final cover = from.cover;
      return cover == null
          ? null
          : Rect.lerp(
              cover,
              // The mini-player gives under a player that lands on it.
              _mini!.cover.translate(0, math.min(miniPlayerDip.value, 12)),
              _closed(value),
            );
    }
    if (_mini == null || _sliding || value >= 1) return null;
    final resting = _restingCover();
    return resting == null ? null : Rect.lerp(_mini!.cover, resting, value);
  }

  // ---- A drag up on the mini-player ----

  /// Prepares the page for a drag up on the mini-player, before the route is
  /// pushed. False when there is nothing to grow out of.
  bool startDragUp(Size screen) {
    _screen = screen;
    _mini = _miniPlayerNow();
    _miniScreen = screen;
    return _mini != null;
  }

  /// How far a finger moves to open the player all the way.
  double get dragUpRange => math.max(1, _mini!.surface.top);

  /// The player as a drag up has it, [open] of the way.
  Widget dragUpPreview(double open) => IgnorePointer(
    child: GrowingPlayer(
      surface: _surfaceAt(open),
      radius: _radiusAt(open),
      opacity: (open / _solidBy).clamp(0.0, 1.0),
      cover: cover,
      coverBounds: _coverAt(open),
      open: open,
      child: KeyedSubtree(key: _pageKey, child: child),
    ),
  );

  /// Tells the bar and the covers where a drag up has the player.
  void followDragUp(double open) => _publish(open);

  /// Carries on from where a drag up let go. Called before the push.
  void continueFrom(double open, double velocity) {
    _startAt = open;
    _velocity = velocity;
  }

  void _publish(double value) {
    final mini = _mini;
    if (mini == null) return;
    // Under a page that slides down whole the bar is already in place: it
    // is what the page uncovers.
    final below = _sliding
        ? 0.0
        : _surfaceAt(value).bottom - mini.surface.bottom;
    playerBarPush.value = below.clamp(
      0.0,
      math.max(0, _screen.height - mini.surface.bottom),
    );
    playerCoverFlying.value = _coverAt(value) != null;
    playerFullCoverOpacity.value = _closing?.fullCover ?? false
        ? 1 - _coverSwap.transform(_closed(value))
        : 1;
  }

  /// Everything outside the player back at rest. Not while the tree is being
  /// taken down, when nothing may be rebuilt.
  static void _reset() {
    playerBarPush.value = 0;
    miniPlayerDip.value = 0;
    playerCoverFlying.value = false;
    playerFullCoverOpacity.value = 1;
  }

  /// Puts the bar and the covers back after a drag up that opened nothing.
  void cancelDragUp() => _reset();

  // ---- The route ----

  bool get _reduceMotion => WidgetsBinding
      .instance
      .platformDispatcher
      .accessibilityFeatures
      .disableAnimations;

  @override
  void install() {
    super.install();
    // With reduced motion the page cross-fades in place and nothing moves.
    if (_reduceMotion) return;
    final overlay = navigator?.overlay?.context.findRenderObject();
    if (overlay is RenderBox && overlay.hasSize) _screen = overlay.size;
    _mini ??= _miniPlayerNow();
    _miniScreen = _screen;
    // The controller, not [animation]: for the page's first frame, kept
    // offstage to measure it, [animation] reads as already complete.
    controller!
      ..addListener(_follow)
      ..addStatusListener(_statusChanged);
  }

  @override
  TickerFuture didPush() {
    if (_startAt > 0) controller!.value = _startAt;
    return super.didPush();
  }

  void _follow() {
    _publish(_value);
    if (_landing case final landing?) {
      final closing = _closing!;
      final travel = _mini!.surface.top - closing.surface.top;
      miniPlayerDip.value = math.max(
        0,
        -landing.position / closing.value * travel,
      );
    }
  }

  void _statusChanged(AnimationStatus status) {
    if (status.isCompleted) {
      _sliding = false;
      _startAt = 0;
      _publish(1);
    } else if (status.isDismissed) {
      _reset();
    }
  }

  @override
  void dispose() {
    // A route removed without its animation, such as by popping to the first
    // page, leaves the bar pushed away.
    if (_mini != null) Future.microtask(_reset);
    super.dispose();
  }

  SpringSimulation _spring(SpringDescription spring, double to) {
    final velocity = _velocity;
    _velocity = 0;
    return SpringSimulation(
      spring,
      _value,
      to,
      velocity,
      tolerance: _atRest,
      snapToEnd: true,
    );
  }

  @override
  Simulation createSimulation({required bool forward}) {
    if (forward) return _spring(MornyeMotion.standardSpring, 1);
    // A player dragged shut lands on the mini-player with its weight.
    return _draggedShut && _closing != null
        ? _landing = LandingSimulation(_spring(MornyeMotion.landingSpring, 0))
        : _spring(MornyeMotion.slowSpring, 0);
  }

  @override
  bool didPop(void result) {
    _beginClosing();
    return super.didPop(result);
  }

  void _beginClosing() {
    if (_mini == null || _value <= 0) return;
    // On a screen turned since, the mini-player is no longer where it was:
    // the page slides away instead.
    final mini = _miniScreen == _screen ? _miniPlayerNow() : null;
    if (mini == null) {
      _mini = null;
      _reset();
      return;
    }
    final surface = _surfaceAt(_value);
    final scale = surface.width / _screen.width;
    final full = _fullCover();
    final resting = full ?? _restingCover();
    _closing = (
      surface: surface,
      cover:
          _coverAt(_value) ??
          (resting == null
              ? null
              : surface.topLeft + resting.topLeft * scale &
                    resting.size * scale),
      fullCover: full != null,
      radius: _radiusAt(_value),
      opacity: _opacityAt(_value),
      value: _value,
    );
    _mini = mini;
    _publish(_value);
  }

  // ---- A drag down on the page ----

  double get _dragRange =>
      _sliding || _mini == null ? _screen.height : dragUpRange;

  void _startDrag() {
    if (!isActive || !isCurrent) return;
    controller?.stop();
    // Caught while it still grows, it goes back the way it came.
    if (_value >= 1) _sliding = true;
  }

  void _updateDrag(DragUpdateDetails details) {
    if (!isActive || !isCurrent) return;
    controller?.value -= (details.primaryDelta ?? 0) / _dragRange;
  }

  void _endDrag([DragEndDetails? details]) {
    if (!isActive || !isCurrent) return;
    final range = _dragRange;
    // Positive when moving down.
    final velocity = (details?.primaryVelocity ?? 0) / range;
    _velocity = -velocity;
    // A downward flick closes it, and so does letting go well down the page
    // while not moving back up.
    if (velocity > _screen.height / range ||
        (velocity >= 0 && _value < _closeBelow)) {
      _draggedShut = true;
      navigator?.pop();
    } else {
      controller?.animateWith(_spring(MornyeMotion.standardSpring, 1));
    }
  }

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    _screen = MediaQuery.sizeOf(context);
    // Sliders, buttons and scrolling lists inside the page win their own
    // gestures; this only receives drags on the open areas and the cover.
    return PlayerDragRegion(
      axis: Axis.vertical,
      onStart: (_) => _startDrag(),
      onUpdate: _updateDrag,
      onEnd: _endDrag,
      onCancel: _endDrag,
      child: KeyedSubtree(key: _pageKey, child: child),
    );
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    // Reduced motion: a cross-fade in place of a moving page.
    if (MediaQuery.disableAnimationsOf(context)) {
      return FadeTransition(opacity: animation, child: child);
    }
    final size = MediaQuery.sizeOf(context);
    return AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (context, page) {
        final value = _value;
        final resting = _closing == null && value >= 1;
        return GrowingPlayer(
          surface: resting ? Offset.zero & size : _surfaceAt(value),
          radius: resting ? 0 : _radiusAt(value),
          opacity: resting ? 1 : _opacityAt(value),
          cover: cover,
          coverBounds: resting ? null : _coverAt(value),
          open: _closing == null ? value : 1 - _closed(value),
          fullCoverShown: _closing?.fullCover ?? false
              ? _coverSwap.transform(_closed(value))
              : null,
          child: page!,
        );
      },
    );
  }
}
