// From Mornye (lib/theme/app_motion.dart), https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder. Changed for NocTune: only the
// Material springs its parts use, with Material's own values written out.

import 'package:flutter/widgets.dart';

import '../motion.dart';

/// The springs of Material 3 Expressive.
abstract final class MaterialMotion {
  static MotionSpec _spec(double stiffness, double ratio) {
    final curve = SettlingCurve.of(
      SpringDescription.withDampingRatio(
        mass: 1,
        stiffness: stiffness,
        ratio: ratio,
      ),
    );
    return MotionSpec(curve.duration, curve);
  }

  static final _spatial = _spec(380, .8);
  static final _spatialFast = _spec(800, .6);
  static final _spatialSlow = _spec(200, .8);
  static final _surface = _spec(700, .9);
  static final _effects = _spec(1600, 1);

  static MotionSpec _of(BuildContext context, MotionSpec spec) =>
      MediaQuery.disableAnimationsOf(context) ? MotionSpec.still : spec.paced;

  /// Content that moves: list items, panels.
  static MotionSpec spatial(BuildContext context) => _of(context, _spatial);

  /// Small parts: chips, checks, buttons.
  static MotionSpec spatialFast(BuildContext context) =>
      _of(context, _spatialFast);

  /// What settles slowly once it is let go.
  static MotionSpec spatialSlow(BuildContext context) =>
      _of(context, _spatialSlow);

  /// A move that must stop at its end.
  static MotionSpec surface(BuildContext context) => _of(context, _surface);

  /// Opacity and colour.
  static MotionSpec effects(BuildContext context) => _of(context, _effects);
}
