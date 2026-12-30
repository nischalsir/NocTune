// From Mornye (lib/theme/app_motion.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder. Changed for NocTune:
// only the glass style's springs are kept.

import 'package:flutter/animation.dart';
import 'package:flutter/physics.dart';

/// How fast the app's own motion plays. Motion that keeps time with a song
/// (lyrics, the seek bar) and a finger's own movement do not follow it.
abstract final class MotionPace {
  static double _timeScale = 1;

  /// The factor a designed duration is multiplied by: above 1 is slower.
  static double get timeScale => _timeScale;

  /// Sets the pace from a speed factor, where 2 is twice as fast.
  static set speed(double speed) => _timeScale = 1 / speed;

  static Duration duration(Duration designed) =>
      _timeScale == 1 ? designed : designed * _timeScale;

  /// [designed] with the same shape, played at the pace.
  static SpringDescription spring(SpringDescription designed) => _timeScale == 1
      ? designed
      : SpringDescription(
          mass: designed.mass,
          stiffness: designed.stiffness / (_timeScale * _timeScale),
          damping: designed.damping / _timeScale,
        );
}

/// A duration and the curve that fills it.
class MotionSpec {
  const MotionSpec(this.duration, this.curve);

  final Duration duration;
  final Curve curve;

  /// [curve] for the child a switcher takes away (`switchOutCurve`, or a
  /// `reverseCurve`). Flutter runs that curve backwards, which would hold a
  /// leaving child in place for most of a spring and drop it at the end;
  /// flipped, the child leaves the way the spec moves, fastest first.
  Curve get leaving => curve.flipped;

  MotionSpec get paced => MotionPace.timeScale == 1
      ? this
      : MotionSpec(MotionPace.duration(duration), curve);

  /// No motion at all, for reduced motion.
  static const still = MotionSpec(Duration.zero, Curves.linear);
}

/// A [Curve] that follows a spring released from rest at 0 toward 1.
///
/// [duration] is the spring's settling time, so implicit animations driven
/// by this curve end exactly when the physical motion does.
class SettlingCurve extends Curve {
  SettlingCurve.of(SpringDescription spring)
    : this._(SpringSimulation(spring, 0, 1, 0));

  SettlingCurve._(this._simulation) : duration = _settleTime(_simulation);

  final SpringSimulation _simulation;
  final Duration duration;

  static Duration _settleTime(SpringSimulation simulation) {
    const step = 1 / 1000;
    var settledSince = 0.0;
    for (var t = 0.0; t < 2; t += step) {
      final settled =
          (simulation.x(t) - 1).abs() < 0.002 && simulation.dx(t).abs() < 0.02;
      if (!settled) {
        settledSince = t + step;
      } else if (t - settledSince >= 0.05) {
        break;
      }
    }
    return Duration(microseconds: (settledSince * 1e6).round());
  }

  @override
  double transformInternal(double t) =>
      _simulation.x(t * duration.inMicroseconds / 1e6);
}

/// The springs of the glass style, named for what they move.
abstract final class MornyeMotion {
  static SpringDescription _spring(int milliseconds, [double bounce = 0]) =>
      SpringDescription.withDurationAndBounce(
        duration: Duration(milliseconds: milliseconds),
        bounce: bounce,
      );

  static MotionSpec _spec(SpringDescription spring) {
    final curve = SettlingCurve.of(spring);
    return MotionSpec(curve.duration, curve);
  }

  static final _fastSpring = _spring(250);
  static final _standardSpring = _spring(350);
  static final _slowSpring = _spring(500);
  static final _landingSpring = _spring(500, 0.22);
  static final _snappySpring = _spring(350, 0.15);
  static final _carrySpring = _spring(480, 0.15);
  static final _glassPressSpring = _spring(300, 0.25);
  static final _effectsFastSpring = _spring(150);
  static final _effectsSpring = _spring(250);
  static final _fast = _spec(_fastSpring);
  static final _standard = _spec(_standardSpring);
  static final _glassMorph = _spec(_spring(480, 0.22));
  static final _effectsFast = _spec(_effectsFastSpring);
  static final _effects = _spec(_effectsSpring);

  /// Small controls: a press, a check, a chip.
  static SpringDescription get fastSpring => MotionPace.spring(_fastSpring);

  /// Content that moves or resizes: rows, panels, a selection.
  static SpringDescription get standardSpring =>
      MotionPace.spring(_standardSpring);

  /// Full-screen surfaces.
  static SpringDescription get slowSpring => MotionPace.spring(_slowSpring);

  /// A full-screen surface dragged shut: it lands with its weight, a few
  /// points past its resting place, and returns.
  static SpringDescription get landingSpring =>
      MotionPace.spring(_landingSpring);

  /// A thumb that lands on its side with a small bounce.
  static SpringDescription get snappySpring => MotionPace.spring(_snappySpring);

  /// A selection carried to another place, slow enough to see the glass
  /// travel.
  static SpringDescription get carrySpring => MotionPace.spring(_carrySpring);

  /// Glass that swells under a finger.
  static SpringDescription get glassPressSpring =>
      MotionPace.spring(_glassPressSpring);

  /// Opacity and color of small controls.
  static SpringDescription get effectsFastSpring =>
      MotionPace.spring(_effectsFastSpring);

  /// Opacity and color of content.
  static SpringDescription get effectsSpring =>
      MotionPace.spring(_effectsSpring);

  static MotionSpec get fast => _fast.paced;
  static MotionSpec get standard => _standard.paced;

  /// Glass that changes shape: menus that pour open and settle with a
  /// subtle overshoot.
  static MotionSpec get glassMorph => _glassMorph.paced;
  static MotionSpec get effectsFast => _effectsFast.paced;
  static MotionSpec get effects => _effects.paced;
}
