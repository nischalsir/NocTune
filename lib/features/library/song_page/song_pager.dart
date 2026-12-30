// From Mornye (lib/widgets/song_details/song_pager.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune:
// its own names and imports.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import '../../../third_party/mornye/material/material_layer.dart';

/// Carries a song's cover aside, with the neighbours' covers next to it, and
/// lets the page turn to one of them.
class SongPull {
  SongPull({required TickerProvider vsync, required this.turn})
    : _offset = AnimationController.unbounded(vsync: vsync, value: 0),
      _words = AnimationController(vsync: vsync);

  /// The space between two covers.
  static const gap = 12.0;
  static final _settle = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 230,
    ratio: 0.82,
  );
  static const _farthest = 0.24;
  static const _fling = 520.0;
  static const _wordsBack = Duration(milliseconds: 220);

  /// Shows the song [step] places away, or returns false where none is.
  final bool Function(int step, {required bool ask}) turn;

  final AnimationController _offset;

  /// How far the words still are from their place, from 1 to 0. They ease
  /// back from where the hand left them, [_left].
  final AnimationController _words;
  double _left = 0;
  final ValueNotifier<bool> held = ValueNotifier(false);
  double _carried = 0;
  double _passed = 0;
  bool _far = false;

  /// The width of the cover, set by the page's header.
  double side = 360;

  /// How far aside the cover is, in pixels.
  Animation<double> get offset => _offset;

  /// How far a wheel under the covers has rolled, in radians.
  double get roll => (_passed - _offset.value) / 58;

  /// How far aside the cover's words follow it, in pixels of the cover.
  double get words => held.value
      ? _offset.value
      : _left * Curves.easeInCubic.transform(_words.value);

  /// How much the words fade on the way, from 0 to 1.
  double get away => math.min(1, words.abs() / math.max(1, side) * 1.5);

  void start(DragStartDetails details) {
    _offset.stop();
    _carried = _offset.value;
    _far = false;
    held.value = true;
  }

  void update(DragUpdateDetails details) {
    _carried += details.delta.dx;
    final blocked = !turn(_carried < 0 ? 1 : -1, ask: true);
    _offset.value = blocked ? _carried * 0.25 : _carried;
    final far = _offset.value.abs() > side * _farthest;
    if (far == _far) return;
    _far = far;
    if (far) unawaited(HapticFeedback.selectionClick());
  }

  void end(DragEndDetails details, {required bool still}) {
    final velocity = details.velocity.pixelsPerSecond.dx;
    final x = _offset.value;
    _letGo(still: still);
    final flung = velocity.abs() > _fling && velocity.sign == x.sign;
    if (x != 0 && (x.abs() > side * _farthest || flung)) {
      go(x < 0 ? 1 : -1, velocity: velocity, still: still);
      return;
    }
    _release(velocity, still: still);
  }

  void cancel({required bool still}) {
    if (!held.value) return;
    _letGo(still: still);
    _release(0, still: still);
  }

  void _letGo({required bool still}) {
    _left = _offset.value;
    _words.value = still ? 0 : 1;
    held.value = false;
    if (!still) {
      unawaited(_words.animateTo(0, duration: MotionPace.duration(_wordsBack)));
    }
  }

  /// Turns the page by [step]. At the last song the cover only leans.
  void go(int step, {double? velocity, required bool still}) {
    if (!turn(step, ask: false)) {
      _release((velocity ?? 0) - step * 900, still: still);
      return;
    }
    final width = side + gap;
    _passed += step * width;
    final speed = velocity ?? _offset.velocity;
    _offset.value += step * width;
    _release(speed.clamp(-2600.0, 2600.0), still: still);
  }

  void _release(double velocity, {required bool still}) {
    if (still) {
      _offset.value = 0;
      return;
    }
    _offset.animateWith(
      SpringSimulation(
        MotionPace.spring(_settle),
        _offset.value,
        0,
        velocity,
        snapToEnd: true,
      ),
    );
  }

  void dispose() {
    _offset.dispose();
    _words.dispose();
    held.dispose();
  }
}

/// Lets a sideways drag anywhere on [child] carry the cover. A computer's
/// mouse selects and clicks instead; touch, a pen and a trackpad still drag.
class SongPullArea extends StatelessWidget {
  const SongPullArea({super.key, required this.pull, required this.child});

  final SongPull pull;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      supportedDevices: isDesktopPlatform
          ? const {
              PointerDeviceKind.touch,
              PointerDeviceKind.stylus,
              PointerDeviceKind.trackpad,
            }
          : null,
      onHorizontalDragStart: pull.start,
      onHorizontalDragUpdate: pull.update,
      onHorizontalDragEnd: (details) => pull.end(details, still: still),
      onHorizontalDragCancel: () => pull.cancel(still: still),
      child: child,
    );
  }
}

/// The cover of the song at [index] with those beside it, moved by [pull].
class SongCovers extends StatelessWidget {
  const SongCovers({
    super.key,
    required this.pull,
    required this.index,
    required this.length,
    required this.side,
    required this.coverAt,
    required this.beside,
  });

  final SongPull pull;
  final int index;
  final int length;
  final double side;

  /// Builds the cover of a song by its place in the row.
  final Widget Function(BuildContext context, int index) coverAt;

  /// Whether the neighbours are there yet.
  final bool beside;

  @override
  Widget build(BuildContext context) {
    pull.side = side;
    return ClipRect(
      child: Stack(
        fit: StackFit.expand,
        children: [
          for (final place in [
            if (beside && index > 0) index - 1,
            index,
            if (beside && index + 1 < length) index + 1,
          ])
            AnimatedBuilder(
              key: ValueKey(place),
              animation: pull.offset,
              builder: (context, child) => Transform.translate(
                offset: Offset(
                  (place - index) * (side + SongPull.gap) + pull.offset.value,
                  0,
                ),
                child: child,
              ),
              child: RepaintBoundary(child: coverAt(context, place)),
            ),
        ],
      ),
    );
  }
}

/// Moves and fades a header's words while its cover is dragged aside.
class PulledWords extends StatelessWidget {
  const PulledWords({super.key, required this.pull, required this.child});

  final SongPull pull;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: Listenable.merge([pull.offset, pull._words, pull.held]),
    builder: (context, child) {
      final away = pull.away;
      return Transform.translate(
        offset: Offset(pull.words * 0.22, 0),
        child: Opacity(opacity: 1 - away * 0.75, child: child),
      );
    },
    child: child,
  );
}
