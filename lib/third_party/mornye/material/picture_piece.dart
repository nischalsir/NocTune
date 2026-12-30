// From Mornye (lib/screens/settings/places/pictures/picture_piece.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder's parent. Changed for NocTune:
// its own names and imports.

import 'dart:math' as math;

import '../onboarding/onboarding_motion.dart';

const double fullTurn = math.pi * 2;

double clamped(double x, [double low = 0, double high = 1]) =>
    math.min(high, math.max(low, x));

/// A button that takes a round bite out of a cover's bottom right corner.
typedef CoverBite = ({double x, double y, double radius});

/// Something that comes, goes and moves to a new place, such as a tag.
class PicturePiece {
  /// With [there] it has been there all along and does not come in.
  PicturePiece(double x, double y, {bool there = false})
    : shown = StageSpring(there ? 1 : 0, stiffness: 200, damping: .7),
      x = StageSpring(x, stiffness: 190),
      y = StageSpring(y, stiffness: 190);

  final StageSpring shown;
  final StageSpring x;
  final StageSpring y;
}
