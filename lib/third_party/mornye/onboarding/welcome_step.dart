// From Mornye (lib/screens/onboarding/steps/welcome_step.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder's parent. Changed for NocTune:
// it shows NocTune's mark.

import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/material.dart';

import '../../../core/tr.dart';
import 'onboarding_motion.dart';
import 'onboarding_shapes.dart';
import 'onboarding_stage.dart';
import 'onboarding_step.dart';

/// Nine places in a square with the app's mark in the middle. Every moment
/// the next place turns into another shape; a tap sends a ripple through all.
class WelcomeStep extends OnboardingStep {
  WelcomeStep(super.host);

  static const _gap = 124.0;
  static const _centerY = 262.0;
  static const _shapes = [
    SoftShape.square,
    SoftShape.clover,
    SoftShape.circle,
    SoftShape.sun,
    SoftShape.diamond,
    SoftShape.heart,
    SoftShape.arch,
    SoftShape.flower,
  ];
  static const _coverShapes = [
    SoftShape.square,
    SoftShape.circle,
    SoftShape.clover,
    SoftShape.flower,
  ];
  static const _coreShapes = [
    SoftShape.sun,
    SoftShape.cookie12,
    SoftShape.flower,
    SoftShape.cookie9,
  ];

  /// The places clockwise from the top left, as they take their turns.
  final _cells = [
    _Cell(-1, -1, SoftShape.square, cover: 0),
    _Cell(0, -1, SoftShape.arch, color: const Color(0xFF4B39A0)),
    _Cell(1, -1, SoftShape.diamond, color: const Color(0xFF3A2A78)),
    _Cell(1, 0, SoftShape.circle, cover: 3),
    _Cell(1, 1, SoftShape.flower, color: const Color(0xFF4B39A0)),
    _Cell(0, 1, SoftShape.clover, cover: 4),
    _Cell(-1, 1, SoftShape.heart, color: const Color(0xFFC9BCFF)),
    _Cell(-1, 0, SoftShape.sun, color: const Color(0xFF3A2A78)),
  ];
  final _core = ShapeMorph(SoftShape.cookie9, stiffness: 120, damping: .55);
  final _beat = StageSpring(0, stiffness: 300, damping: .35);
  int _beats = 0;
  int _turns = 0;
  double _lastTurn = 0;
  bool _seen = false;

  /// The moon of the app's mark, in a square of 100.
  static final _moon = Path.combine(
    PathOperation.difference,
    Path()..addOval(Rect.fromCircle(center: const Offset(46, 51), radius: 36)),
    Path()..addOval(Rect.fromCircle(center: const Offset(60, 42), radius: 31)),
  );

  /// Its three bars: the place, the top and the foot of each.
  static const _bars = [
    (54.0, 36.0, 58.0),
    (65.0, 26.0, 64.0),
    (76.0, 38.0, 56.0),
  ];

  @override
  OnboardingPage get page => OnboardingPage.welcome;
  @override
  Color get background => const Color(0xFF231650);
  @override
  Color get ink => const Color(0xFFEFE9FF);
  @override
  (Color, Color) get echo => (background, background);
  @override
  String get title => tr('Welcome to NocTune');
  @override
  String get message => tr('Let’s get your music ready.');
  @override
  String get action => tr('Get Started');

  @override
  double get wordsTime => time - .5;

  @override
  void enter() {
    // A second look at the page skips most of its opening.
    if (_seen) rewind(.7);
    _seen = true;
    _lastTurn = stage.now;
  }

  @override
  void update() {
    final t = time;
    if (!stage.still && t > 2.4 && stage.now - _lastTurn > .95) {
      _lastTurn = stage.now;
      _turnCell(_cells[_turns++ % _cells.length], 1);
    }
    for (final cell in _cells) {
      if (cell.turnAt case final at? when stage.now >= at) {
        cell.turnAt = null;
        _turnCell(cell, 1.6);
      }
      cell.shape.step(stage.frame);
      cell.spin.step(stage.frame);
      cell.pulse.step(stage.frame);
    }
    final beats = (t * 1.25).floor();
    if (!stage.still && beats != _beats && t > 1.6) {
      _beats = beats;
      _beat.velocity = 1.8;
      if (beats % 4 == 0) _core.to(_coreShapes[beats ~/ 4 % 4]);
    }
    _beat.step(stage.frame);
    _core.step(stage.frame);
  }

  void _turnCell(_Cell cell, double force) {
    cell.count++;
    cell.shape.to(
      cell.cover == null
          ? _shapes[(_shapes.indexOf(cell.first) + cell.count * 3) % 8]
          : _coverShapes[(_coverShapes.indexOf(cell.first) + cell.count) % 4],
    );
    cell.spin.target += math.pi * 2;
    cell.pulse.velocity += 5 * force;
  }

  void _ripple(Offset at) {
    HapticFeedback.selectionClick();
    for (final cell in _cells) {
      final distance = (Offset(cell.x * _gap, cell.y * _gap) - at).distance;
      cell.turnAt = stage.now + distance / 520;
    }
  }

  @override
  void paintShapes(ShapeBrush brush) {
    final t = time;
    for (final (i, cell) in _cells.indexed) {
      final come = stage.rise(t, after: .3 + i * .05, stiffness: 150);
      final spread = .55 + .45 * come;
      final x = frame.x(206 + cell.x * _gap * spread);
      final y = frame.y(_centerY + cell.y * _gap * spread);
      final radius = 54 * come * (1 + cell.pulse.value * .08) * frame.scale;
      final turn = cell.spin.value + 1 - come;
      if (cell.cover case final cover?) {
        brush.cover(cover, cell.shape, x, y, radius, turn: turn, fit: 1.06);
      } else {
        brush.fill(cell.color!, cell.shape, x, y, radius, turn);
      }
    }
  }

  @override
  void paintScene(ShapeBrush brush) {
    final t = time;
    final canvas = brush.canvas;
    final size =
        60 *
        stage.rise(t, after: .1, stiffness: 190, damping: .55) *
        (1 + _beat.value * .2);
    ShapeBrush(
      canvas,
      stage,
      loose: false,
    ).fill(ink, _core, 206, _centerY, size, stage.still ? 0 : -t * .16);
    _paintMark(canvas, const Offset(206, _centerY), .98, t - .3);
  }

  /// The app's mark around [at]: the moon rises from [t] 0 on, then its bars
  /// are drawn one by one.
  void _paintMark(Canvas canvas, Offset at, double scale, double t) {
    final paint = Paint()..color = background;
    canvas
      ..save()
      ..translate(at.dx, at.dy)
      ..scale(scale);
    final moon = stage.rise(t, stiffness: 190, damping: .6);
    canvas
      ..save()
      ..rotate((1 - moon) * -1.2)
      ..scale(moon.clamp(0.0, 2.0))
      ..translate(-50, -50)
      ..drawPath(_moon, paint)
      ..restore()
      ..translate(-50, -50);
    for (final (i, (x, top, bottom)) in _bars.indexed) {
      final drawn = stage.still
          ? 1.0
          : easeOut(segment(t, .15 + i * .1, .6 + i * .1));
      if (drawn <= .01) continue;
      canvas.drawRRect(
        RRect.fromLTRBR(
          x - 3.6,
          mix(bottom, top, drawn),
          x + 3.6,
          bottom,
          const Radius.circular(3.6),
        ),
        paint,
      );
    }
    canvas.restore();
  }

  @override
  Widget build(BuildContext context) => StagePoses(
    step: this,
    sizes: const [Size(364, 364)],
    place: (put) => put(0, 206, _centerY),
    children: [
      ExcludeSemantics(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (details) =>
              _ripple(details.localPosition - const Offset(182, 182)),
        ),
      ),
    ],
  );

  @override
  Path entrance(double f) => Path()..addRect(Offset.zero & stage.size);
}

class _Cell {
  _Cell(this.x, this.y, this.first, {this.cover, this.color})
    : shape = ShapeMorph(first, stiffness: 130, damping: .62);

  final double x;
  final double y;
  final SoftShape first;
  final int? cover;
  final Color? color;
  final ShapeMorph shape;
  final spin = StageSpring(0, stiffness: 90, damping: .7);
  final pulse = StageSpring(0, stiffness: 260, damping: .4);
  int count = 0;
  double? turnAt;
}
