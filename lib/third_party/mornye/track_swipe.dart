// From Mornye (lib/widgets/player_track_swipe.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder. Changed for NocTune:
// the Material style's held titles are left out.

import 'dart:async';
import 'dart:math' as math;

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import 'drag_region.dart';
import 'motion.dart';

/// Gives one haptic tick each time a swipe crosses the point where letting
/// go would commit, and none while it stays on either side.
class SwipeCommitHaptic {
  bool _armed = false;

  /// Reports whether releasing now would commit the swipe.
  void update(bool armed) {
    if (armed && !_armed) HapticFeedback.mediumImpact();
    _armed = armed;
  }
}

/// Shares one horizontal gesture between artwork and metadata. Only the
/// titles translate; artwork, menus and the rest of the player stay anchored.
class PlayerTrackSwipe extends StatefulWidget {
  const PlayerTrackSwipe({
    super.key,
    required this.queue,
    required this.currentIndex,
    required Future<void> Function(MediaItem) this.onSelected,
    required this.child,
  }) : onRelease = null,
       trackId = null;

  /// The titles follow the finger without showing a neighbor and return
  /// to rest on release; [onRelease] decides what the swipe does, from the
  /// drag's travel and its end details. Reduced motion keeps the titles
  /// still.
  const PlayerTrackSwipe.follow({
    super.key,
    this.trackId,
    required void Function(DragEndDetails details, double travel)
    this.onRelease,
    required this.child,
  }) : queue = const [],
       currentIndex = -1,
       onSelected = null;

  /// Travel that commits a [PlayerTrackSwipe.follow] swipe. The titles
  /// follow one to one up to here and with resistance beyond.
  static const followCommitDistance = 48.0;

  final List<MediaItem> queue;
  final int currentIndex;
  final String? trackId;
  String? get _currentId =>
      currentIndex < 0 ? trackId : queue.elementAtOrNull(currentIndex)?.id;
  final Future<void> Function(MediaItem)? onSelected;
  final void Function(DragEndDetails details, double travel)? onRelease;
  final Widget child;

  @override
  State<PlayerTrackSwipe> createState() => _PlayerTrackSwipeState();
}

class _PlayerTrackSwipeState extends State<PlayerTrackSwipe>
    with SingleTickerProviderStateMixin {
  static const _titleGap = 32.0;

  late final _offset = AnimationController.unbounded(vsync: this);
  double _width = 240;
  double get _pageExtent => _width + _titleGap;
  double _drag = 0;
  bool _settling = false;
  int _generation = 0;
  Object? _dragOwner;
  Object _trackTarget = Object();

  MediaItem? _neighbor(double direction) {
    if (widget.currentIndex < 0) return null;
    final at = widget.currentIndex + (direction < 0 ? 1 : -1);
    return at >= 0 && at < widget.queue.length ? widget.queue[at] : null;
  }

  @override
  void didUpdateWidget(PlayerTrackSwipe oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A replacement item cannot inherit a gesture. After release the old
    // title can still finish handing off to the new one.
    final moved = oldWidget.currentIndex != widget.currentIndex;
    final changed = moved || oldWidget._currentId != widget._currentId;
    if (changed) _trackTarget = Object();
    if (_dragOwner != null && changed) {
      _dragOwner = null;
      _travel = 0;
      _haptic.update(false);
      _reset();
    } else if (moved || !listEquals(oldWidget.queue, widget.queue)) {
      _reset();
    }
  }

  void _reset() {
    _generation++;
    _settling = false;
    _drag = 0;
    _offset.value = 0;
  }

  bool get _follows => widget.onRelease != null;
  double _travel = 0;

  /// Settled within half a pixel.
  static const _tolerance = Tolerance(distance: 0.5, velocity: 10);

  /// Moves the titles to [target] on the standard spring, starting from the
  /// [velocity] they had when the finger let go, in pixels a second. Reduced
  /// motion puts them there at once.
  TickerFuture _settle(double target, double velocity) {
    if (MediaQuery.disableAnimationsOf(context)) {
      _offset.value = target;
      return TickerFuture.complete();
    }
    final spring = MornyeMotion.standardSpring;
    final offset = _offset.value;
    var start = velocity;
    if (target == 0 && offset != 0 && velocity.sign != offset.sign) {
      // A flick back toward rest is capped where the spring would carry
      // the titles past it.
      final limit = math.sqrt(spring.stiffness / spring.mass) * offset.abs();
      start = velocity.clamp(-limit, limit);
    }
    return _offset.animateWith(
      SpringSimulation(
        spring,
        offset,
        target,
        start,
        tolerance: _tolerance,
        snapToEnd: true,
      ),
    );
  }

  double _followOffset(double drag) {
    if (MediaQuery.disableAnimationsOf(context)) return 0;
    const linear = PlayerTrackSwipe.followCommitDistance;
    final distance = drag.abs();
    final offset = distance <= linear
        ? distance
        : linear + (distance - linear) * 0.35;
    return drag.sign * offset.clamp(0.0, _width);
  }

  /// How fast the titles move for a finger moving at [velocity] at the
  /// current drag: one to one, slower where the drag meets resistance, and
  /// not at all against a stop.
  double _titleVelocity(double velocity) {
    if (velocity == 0 || MediaQuery.disableAnimationsOf(context)) return 0;
    final distance = _drag.abs();
    if (_follows) {
      const linear = PlayerTrackSwipe.followCommitDistance;
      if (distance <= linear) return velocity;
      return linear + (distance - linear) * 0.35 < _width ? velocity * 0.35 : 0;
    }
    if (_neighbor(_drag) != null) {
      return distance < _pageExtent ? velocity : 0;
    }
    final stretch = 1 + distance / _width;
    return velocity * 0.18 / (stretch * stretch);
  }

  void _start(Object owner) {
    // Cover and title are separate hit regions that share one offset.
    if (_settling || _dragOwner != null) return;
    _dragOwner = owner;
    if (_follows) {
      // A new swipe takes over a title that is still returning to rest.
      _travel = 0;
    }
    // A swipe that commits runs to its end; one returning to rest is taken
    // over where it is.
    _generation++;
    _offset.stop();
    _drag = _dragFor(_offset.value);
  }

  /// The drag that puts the titles at [offset], so a swipe that takes them
  /// over mid-flight starts where they are drawn.
  double _dragFor(double offset) {
    final distance = offset.abs();
    if (_follows) {
      const linear = PlayerTrackSwipe.followCommitDistance;
      if (distance <= linear) return offset;
      return offset.sign * (linear + (distance - linear) / 0.35);
    }
    if (_neighbor(offset) != null) return offset;
    // The inverse of the resistance in [_update].
    final room = 0.18 - distance / _width;
    return room > 0 ? offset / room : offset;
  }

  void _update(Object owner, DragUpdateDetails details) {
    if (!identical(_dragOwner, owner)) return;
    final delta = details.primaryDelta ?? 0;
    _drag += delta;
    if (_follows) {
      _travel += delta;
      _offset.value = _followOffset(_drag);
    } else {
      _offset.value = _neighbor(_drag) == null
          ? _drag * 0.18 / (1 + _drag.abs() / _width)
          : _drag.clamp(-_pageExtent, _pageExtent);
    }
    _updateHaptic();
  }

  Future<void> _finishFollow(DragEndDetails? details) async {
    final travel = _travel;
    _travel = 0;
    if (details != null) widget.onRelease!(details, travel);
    if (!mounted) return;
    final velocity = _titleVelocity(details?.primaryVelocity ?? 0);
    final generation = ++_generation;
    try {
      await _settle(0, velocity).orCancel;
    } on TickerCanceled {
      // A new swipe took the titles over.
    } finally {
      if (mounted && generation == _generation) _reset();
    }
  }

  Future<void> _finish(Object owner, [DragEndDetails? details]) async {
    if (!mounted || !identical(_dragOwner, owner)) return;
    _dragOwner = null;
    _haptic.update(false);
    if (_follows) return _finishFollow(details);
    if (_settling) return;
    final offset = _offset.value;
    final velocity = details?.primaryVelocity ?? 0;
    final target = _neighbor(offset);
    final commit =
        details != null &&
        target != null &&
        (offset.abs() > _width * 0.25 ||
            (velocity.abs() > 550 && velocity.sign == offset.sign));
    final generation = ++_generation;
    _settling = commit;
    try {
      await _settle(
        commit ? _pageExtent * offset.sign : 0,
        _titleVelocity(velocity),
      ).orCancel;
      if (!mounted || generation != _generation) return;
      if (commit) await widget.onSelected!(target);
    } on TickerCanceled {
      // A new song/queue or closing the player supersedes this gesture.
    } finally {
      if (mounted && generation == _generation) _reset();
    }
  }

  @override
  void dispose() {
    _generation++;
    _offset.dispose();
    super.dispose();
  }

  final _haptic = SwipeCommitHaptic();

  // Ticks each time the titles cross the distance where letting go skips.
  // A follow swipe has no neighbour; its commit point is the travel.
  void _updateHaptic() => _haptic.update(
    _follows
        ? _travel.abs() >= PlayerTrackSwipe.followCommitDistance
        : !_settling &&
              _neighbor(_offset.value) != null &&
              _offset.value.abs() > _width * 0.25,
  );

  @override
  Widget build(BuildContext context) =>
      _SwipeScope(state: this, child: widget.child);
}

class _SwipeScope extends InheritedWidget {
  const _SwipeScope({
    required this.state,
    this.region = false,
    required super.child,
  });

  final _PlayerTrackSwipeState state;
  final bool region;

  @override
  bool updateShouldNotify(_SwipeScope oldWidget) =>
      state != oldWidget.state || region != oldWidget.region;
}

/// Multiple hit regions can drive the same titles without moving their child.
class PlayerTrackSwipeRegion extends StatelessWidget {
  const PlayerTrackSwipeRegion({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<_SwipeScope>();
    // The mini player already covers its titles. Competing recognizers here
    // can cancel a swipe that is still running on the very same titles.
    if (scope == null || scope.region) return child;
    final state = scope.state;
    return PlayerDragRegion(
      axis: Axis.horizontal,
      target: () => state._trackTarget,
      behavior: HitTestBehavior.translucent,
      onStart: (_) => state._start(context),
      onUpdate: (details) => state._update(context, details),
      onEnd: (details) => state._finish(context, details),
      onCancel: () => state._finish(context),
      child: _SwipeScope(state: state, region: true, child: child),
    );
  }
}

class PlayerTrackSwipeTitles extends StatelessWidget {
  const PlayerTrackSwipeTitles({
    super.key,
    required this.current,
    required this.builder,
  });

  final MediaItem current;
  final Widget Function(MediaItem item) builder;

  @override
  Widget build(BuildContext context) {
    final state = context
        .dependOnInheritedWidgetOfExactType<_SwipeScope>()
        ?.state;
    if (state == null) return builder(current);
    // Folding the navigation bar changes the available width on each frame.
    // The title and artist marquees already handle viewport changes in layout.
    final title = ClipRect(child: builder(current));
    return PlayerTrackSwipeRegion(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          state._width = width > 0 ? width : 1;
          MediaItem? cachedNeighbor;
          double? cachedDirection;
          Widget? neighborTitle;
          return ClipRect(
            child: AnimatedBuilder(
              animation: state._offset,
              child: title,
              builder: (context, child) {
                final offset = state._offset.value;
                final next = state._neighbor(offset);
                if (offset != 0 && next != null) {
                  if (!identical(next, cachedNeighbor) ||
                      offset.sign != cachedDirection) {
                    cachedNeighbor = next;
                    cachedDirection = offset.sign;
                    neighborTitle = builder(next);
                  }
                }
                return Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Transform.translate(
                      offset: Offset(offset, 0),
                      child: child,
                    ),
                    if (offset != 0 && next != null)
                      Positioned(
                        left: offset - state._pageExtent * offset.sign,
                        top: 0,
                        width: width,
                        child: ExcludeSemantics(
                          child: IgnorePointer(
                            child: ClipRect(child: neighborTitle),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          );
        },
      ),
    );
  }
}
