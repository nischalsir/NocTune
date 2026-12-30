import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart';

import '../../core/theme/app_look.dart';
import '../../third_party/mornye/drag_region.dart';
import '../../third_party/mornye/growing_player.dart';
import '../../third_party/mornye/material/growing_parts.dart';
import '../../third_party/mornye/material/material_layer.dart' show Springs;
import '../../third_party/mornye/material/page_recede.dart';
import '../../third_party/mornye/material/player_morph.dart';
import '../../third_party/mornye/motion.dart';
import '../../third_party/mornye/player_background.dart';

/// Marks the mini-player's surface, which the full player grows out of, and
/// its cover, which rises to become the player's.
final miniPlayerSurfaceKey = GlobalKey();
final miniPlayerCoverKey = GlobalKey();

/// Marks the mini-player's titles, which a Material player's grow out of.
final miniPlayerTitleKey = GlobalKey();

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

typedef _MiniPlayer = ({
  Rect surface,
  Rect cover,
  double radius,
  double coverRadius,
});

/// Where the box marked by [key] is when the app under the player is at its
/// full size, however far it has receded.
Rect? _boundsOf(GlobalKey key) {
  final box = key.currentContext?.findRenderObject();
  if (box is! RenderBox || !box.hasSize) return null;
  RenderObject? within;
  RenderObject child = box;
  for (RenderObject? above = box.parent; above != null; above = above.parent) {
    if (above is RenderPageRecede) within = child;
    child = above;
  }
  return within == null
      ? box.localToGlobal(Offset.zero) & box.size
      : MatrixUtils.transformRect(
          box.getTransformTo(within),
          Offset.zero & box.size,
        );
}

/// The mini-player's title: where it is, and its first line of text.
MiniPlayerTitle? _miniTitleNow() {
  final bounds = _boundsOf(miniPlayerTitleKey);
  if (bounds == null) return null;
  final context = miniPlayerTitleKey.currentContext!;
  RenderParagraph? line;
  void find(RenderObject object) {
    if (line != null) return;
    if (object is RenderParagraph) {
      line = object;
    } else {
      object.visitChildren(find);
    }
  }

  find(context.findRenderObject()!);
  final size = MediaQuery.textScalerOf(context)
      .scale(Theme.of(context).textTheme.bodyLarge?.fontSize ?? 16);
  return (
    bounds: bounds,
    fontSize: size,
    baseline:
        line?.getDryBaseline(line!.constraints, TextBaseline.alphabetic) ??
        size,
  );
}

_MiniPlayer? _miniPlayerNow() {
  final surface = _boundsOf(miniPlayerSurfaceKey);
  final cover = _boundsOf(miniPlayerCoverKey);
  if (surface == null || cover == null) return null;
  final material = miniPlayerSurfaceKey.currentContext!.isMaterialLook;
  return (
    surface: surface,
    cover: cover,
    radius: material ? 20 : kPlayerSurfaceRadius,
    coverRadius: material ? 10 : 6,
  );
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
///
/// On a phone in the Material look the player grows part by part instead:
/// see [morphsParts].
class NowPlayingRoute extends PageRoute<void> {
  NowPlayingRoute({
    required this.child,
    required this.cover,
    this.miniPlayer = const SizedBox.shrink(),
  }) : super(fullscreenDialog: true);

  final Widget child;

  /// The cover as it flies.
  final Widget cover;

  /// What the Material mini-player's card shows, for a player that grows out
  /// of it part by part.
  final Widget miniPlayer;

  /// The player [context] is in.
  static NowPlayingRoute? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_NowPlayingScope>()?.route;

  /// The same, for a gesture that must not rebuild with it.
  static NowPlayingRoute? routeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_NowPlayingScope>()?.route;

  // ---- A Material phone's player, which grows part by part ----

  /// How far a player growing part by part is open; 0 while it rests either
  /// way. The app under it recedes by this much.
  static final growth = ValueNotifier<double>(0);

  bool _parts = false;

  /// The mini-player's title, for [_parts].
  MiniPlayerTitle? _miniTitle;

  /// The frame the parts of the page are drawn in; null at rest.
  PlayerMorphFrame? get morphFrame => _frame;
  PlayerMorphFrame? _frame;

  /// Whether the page's own cover and title show, rather than the copy's.
  bool _handedOver = false;

  /// A downward drag and the spring back from it fade the controls alike.
  bool _shrinking = false;

  /// The opening spring, which carries the surface past the edges.
  LandingSimulation? _growing;

  /// The controls of the page and the page itself can both be dragged down.
  final verticalDrags = PlayerDragGroup();

  /// Whether this player grows out of the mini-player part by part.
  bool morphsParts(BuildContext context) => _parts && _mini != null;

  /// A flick down this fast closes it, in pixels a second.
  static const _flick = 300.0;

  static final _shrinkSpring = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 800,
  );

  /// How far the surface is on its way: past 1 as the opening spring lands.
  double _geometry(double value) =>
      value >= 1 && (_growing?.position ?? 0) > 1 ? _growing!.position : value;

  Rect _windowAt(double value) =>
      Rect.lerp(_mini!.surface, Offset.zero & _screen, _geometry(value))!;

  void _showParts(double value, {required bool resting}) {
    if (resting) {
      _frame = null;
      _handedOver = true;
      growth.value = 0;
    } else {
      // Not back and forth around the place it hands over at.
      _handedOver = value >= playerMorphHandOver - (_handedOver ? 0.01 : 0);
      final mini = _mini!;
      _frame = PlayerMorphFrame(
        open: value,
        window: _windowAt(value),
        from: (
          card: mini.surface,
          cover: mini.cover,
          coverRadius: mini.coverRadius,
          title: _miniTitle,
        ),
        parts: playerMorphParts(this),
        handedOver: _handedOver,
        closing: _shrinking,
      );
      growth.value = value;
    }
    for (final part in playerMorphParts(this)) {
      part.markNeedsPaint();
    }
  }

  Widget _partsAt(double value, Widget page) {
    final resting = _frame == null && value >= 1;
    return GrowingParts(
      route: this,
      open: value,
      window: resting ? Offset.zero & _screen : _windowAt(value),
      radius: resting ? 0 : _mini!.radius * (1 - value),
      card: _mini!.surface.size,
      held: !_handedOver,
      copy: miniPlayer,
      child: page,
    );
  }

  Widget get _page => KeyedSubtree(
    key: _pageKey,
    child: _NowPlayingScope(route: this, child: child),
  );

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
      final to = _mini!.radius;
      return from.radius + (to - from.radius) * _closed(value);
    }
    return _mini == null || _sliding
        ? _surfaceAt(value).top.clamp(0.0, kPlayerSurfaceRadius)
        : _mini!.radius * (1 - value);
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
        ? Offset.zero &
              Size(_screen.width, background.artworkHeight ?? _screen.width)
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
  bool startDragUp(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    _screen = screen;
    _mini = _miniPlayerNow();
    _parts = _mini != null && playerMorphsParts(context);
    if (_parts) _miniTitle = _miniTitleNow();
    _miniScreen = screen;
    return _mini != null;
  }

  /// How far a finger moves to open the player all the way.
  double get dragUpRange => math.max(1, _mini!.surface.top);

  /// The player as a drag up has it, [open] of the way.
  Widget dragUpPreview(double open) => IgnorePointer(
    child: _parts
        ? _partsAt(open, _page)
        : GrowingPlayer(
            surface: _surfaceAt(open),
            radius: _radiusAt(open),
            opacity: (open / _solidBy).clamp(0.0, 1.0),
            cover: cover,
            coverBounds: _coverAt(open),
            open: open,
            miniCoverRadius: _mini?.coverRadius ?? 6,
            child: _page,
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
    if (_parts) return _showParts(value, resting: false);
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
    growth.value = 0;
  }

  /// Puts the bar and the covers back after a drag up that opened nothing.
  void cancelDragUp() {
    _frame = null;
    _reset();
  }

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
    if (_mini == null) {
      _mini = _miniPlayerNow();
      _parts = _mini != null && playerMorphsParts(navigator!.context);
      if (_parts) _miniTitle = _miniTitleNow();
    }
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
    if (_parts) _publish(_startAt);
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
      if (_parts) {
        _growing = null;
        _shrinking = false;
        _showParts(1, resting: true);
      } else {
        _publish(1);
      }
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
    if (_parts) {
      return forward
          ? _growing = LandingSimulation(
              _spring(MotionPace.spring(Springs.expressiveDefaultSpatial), 1),
            )
          : _spring(MotionPace.spring(_shrinkSpring), 0);
    }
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
      _frame = null;
      _reset();
      return;
    }
    if (_parts) {
      _mini = mini;
      _miniTitle = _miniTitleNow();
      _growing = null;
      _shrinking = true;
      _publish(_value);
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

  void startDrag() {
    if (!isActive || !isCurrent) return;
    controller?.stop();
    if (_parts) {
      _growing = null;
      _shrinking = true;
      return;
    }
    // Caught while it still grows, it goes back the way it came.
    if (_value >= 1) _sliding = true;
  }

  void updateDrag(DragUpdateDetails details) {
    if (!isActive || !isCurrent) return;
    controller?.value -= (details.primaryDelta ?? 0) / _dragRange;
  }

  void cancelDrag() => endDrag();

  void endDrag([DragEndDetails? details]) {
    if (!isActive || !isCurrent) return;
    final range = _dragRange;
    // Positive when moving down.
    final velocity = (details?.primaryVelocity ?? 0) / range;
    _velocity = -velocity;
    // A downward flick closes it, and so does letting go well down the page
    // while not moving back up.
    if (velocity > (_parts ? _flick : _screen.height) / range ||
        (velocity >= 0 && _value < _closeBelow)) {
      _draggedShut = true;
      navigator?.pop();
    } else {
      controller?.animateWith(
        _spring(
          _parts
              ? MotionPace.spring(Springs.standardDefaultSpatial)
              : MornyeMotion.standardSpring,
          1,
        ),
      );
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
      group: verticalDrags,
      onStart: (_) => startDrag(),
      onUpdate: updateDrag,
      onEnd: endDrag,
      onCancel: cancelDrag,
      child: _page,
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
        if (_parts && _mini != null) return _partsAt(value, page!);
        final resting = _closing == null && value >= 1;
        return GrowingPlayer(
          surface: resting ? Offset.zero & size : _surfaceAt(value),
          radius: resting ? 0 : _radiusAt(value),
          opacity: resting ? 1 : _opacityAt(value),
          cover: cover,
          coverBounds: resting ? null : _coverAt(value),
          open: _closing == null ? value : 1 - _closed(value),
          miniCoverRadius: _mini?.coverRadius ?? 6,
          fullCoverShown: _closing?.fullCover ?? false
              ? _coverSwap.transform(_closed(value))
              : null,
          child: page!,
        );
      },
    );
  }
}

/// Tells the page which player it is in.
class _NowPlayingScope extends InheritedWidget {
  const _NowPlayingScope({required this.route, required super.child});

  final NowPlayingRoute route;

  @override
  bool updateShouldNotify(_NowPlayingScope old) => route != old.route;
}
