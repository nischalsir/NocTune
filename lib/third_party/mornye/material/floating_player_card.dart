// From Mornye (lib/widgets/mini_player.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder's parent. Changed for NocTune: how
// the phone's card comes, goes and shows the song's place; the card is
// NocTune's own.

import 'dart:ui' show SemanticsRole;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../motion.dart' show MotionPace;
import 'material_layer.dart';
import 'place_glide.dart';

/// The floating card as it comes and goes: the chrome opens room for it
/// as it rises from behind the bar's edge, and closes it as it sinks back, on the player's grow and shrink springs.
class FloatingPresence extends StatefulWidget {
  const FloatingPresence({
    super.key,
    required this.shown,
    required this.arriving,
    required this.onGone,
    required this.child,
  });

  /// False while the card leaves.
  final bool shown;

  /// Whether the card is first built on its way in.
  final bool arriving;

  /// Called once a leaving card is out of sight.
  final VoidCallback onGone;

  final Widget child;

  @override
  State<FloatingPresence> createState() => _FloatingPresenceState();
}

class _FloatingPresenceState extends State<FloatingPresence>
    with SingleTickerProviderStateMixin {
  /// The share of its room in which the card fades: it is solid once it
  /// has risen this far, and fades over the last of it as it sinks.
  static const _fadeBy = 0.3;

  /// How much of the card's room, the card and the gap under it, is open.
  /// The card rides the room's top.
  late final _room = AnimationController(vsync: this, value: 1);
  bool _started = false;

  /// Critically damped at the fast spatial stiffness, about 330 ms, so it
  /// never passes its end.
  static final _shrink = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: Springs.expressiveFastSpatial.stiffness,
    ratio: 1,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) {
      if (_room.isAnimating && MaterialMotionScope.reduced(context)) _move();
      return;
    }
    _started = true;
    if (widget.arriving) {
      _room.value = 0;
      _move();
    }
  }

  @override
  void didUpdateWidget(FloatingPresence oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.shown != oldWidget.shown) _move();
  }

  @override
  void dispose() {
    _room.dispose();
    super.dispose();
  }

  /// Opens as the player grows, shuts as it shrinks, from where it stands
  /// and at its speed when it turns back.
  void _move() {
    final shown = widget.shown;
    if (MaterialMotionScope.reduced(context)) {
      _room.value = shown ? 1 : 0;
      if (!shown) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && !widget.shown) widget.onGone();
        });
      }
      return;
    }
    final spring = SpringSimulation(
      shown
          ? MotionPace.spring(Springs.expressiveDefaultSpatial)
          : MotionPace.spring(_shrink),
      _room.value,
      shown ? 1 : 0,
      _room.velocity,
      // Done as the player's surface is: within a fraction of a pixel.
      tolerance: const Tolerance(distance: 0.002, velocity: 0.02),
      snapToEnd: true,
    );
    _room.animateWith(spring).then((_) {
      if (mounted && !widget.shown) widget.onGone();
    });
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _room,
    child: IgnorePointer(
      ignoring: !widget.shown,
      child: ExcludeSemantics(excluding: !widget.shown, child: widget.child),
    ),
    builder: (context, child) {
      final room = _room.value.clamp(0.0, 1.0);
      return ClipRect(
        clipBehavior: room < 1 ? Clip.hardEdge : Clip.none,
        child: Align(
          alignment: Alignment.topCenter,
          heightFactor: room,
          child: Opacity(
            opacity: (room / _fadeBy).clamp(0.0, 1.0),
            child: child,
          ),
        ),
      );
    },
  );
}

/// The floating card's 2 dp progress line along its bottom edge, filling
/// left to right in right-to-left layouts too.
class FloatingProgress extends ConsumerStatefulWidget {
  const FloatingProgress({
    super.key,
    required this.media,
    required this.duration,
  });

  final String media;
  final Duration duration;

  @override
  ConsumerState<FloatingProgress> createState() => _FloatingProgressState();
}

class _FloatingProgressState extends ConsumerState<FloatingProgress>
    with SingleTickerProviderStateMixin {
  final _fill = ValueNotifier(0.0);
  final _percent = ValueNotifier(0);
  late final PlaceGlide _place;

  @override
  void initState() {
    super.initState();
    _place = PlaceGlide(this)..addListener(_fillToPlace);
  }

  void _fillToPlace() => _fill.value = _place.value;

  void _show(Duration position) {
    _place.follow(
      context,
      media: widget.media,
      position: position,
      duration: widget.duration,
    );
    _fillToPlace();
    final length = widget.duration.inMilliseconds;
    _percent.value = length > 0
        ? (position.inMilliseconds / length * 100).round().clamp(0, 100)
        : 0;
  }

  @override
  void dispose() {
    _place.dispose();
    _fill.dispose();
    _percent.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    _show(ref.read(playbackPositionProvider));
    if (TickerMode.valuesOf(context).enabled &&
        widget.duration > Duration.zero) {
      ref.listen(playbackPositionProvider, (_, next) => _show(next));
    }
    // Report whole percentages to accessibility. Between them the fill
    // advances by paint alone, without laying out the card or its line.
    return ValueListenableBuilder(
      valueListenable: _percent,
      builder: (context, percent, child) => Semantics(
        role: SemanticsRole.progressBar,
        minValue: '0',
        maxValue: '100',
        value: '$percent%',
        child: child,
      ),
      child: RepaintBoundary(
        child: SizedBox(
          key: const ValueKey('mini-player-progress-line'),
          height: 2,
          child: ColoredBox(
            color: scheme.onSurface.withValues(alpha: 0.08),
            child: CustomPaint(painter: _ProgressFill(_fill, scheme.primary)),
          ),
        ),
      ),
    );
  }
}

class _ProgressFill extends CustomPainter {
  _ProgressFill(this.fill, Color color)
    : _paint = Paint()..color = color,
      super(repaint: fill);

  final ValueNotifier<double> fill;
  final Paint _paint;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Rect.fromLTWH(0, 0, size.width * fill.value, size.height),
      _paint,
    );
  }

  @override
  bool shouldRepaint(_ProgressFill oldDelegate) =>
      oldDelegate.fill != fill || oldDelegate._paint.color != _paint.color;
}
