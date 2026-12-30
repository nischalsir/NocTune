// From Mornye (lib/theme/page_transitions.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder's parent. Changed for NocTune:
// its own look and pace; the shell steps back as a whole.

import 'package:flutter/material.dart';

import '../../../core/theme/app_look.dart';
import '../motion.dart';
import 'material_layer.dart';

/// The material route the app pushes its pages on: its transition waits out
/// the page's slow first frames instead of leaping in.
class SteadyPageRoute<T> extends MaterialPageRoute<T> with SteadyStartRoute<T> {
  SteadyPageRoute({
    required super.builder,
    super.settings,
    super.requestFocus,
    super.fullscreenDialog,
  });

  @override
  bool get smoothFrameGaps => navigator!.context.isMaterialLook;

  // Heroes follow the route's actual clock even when the page builder
  // shows the final frame. Read the preference again for an ordinary pop.
  bool get _instant {
    final owner = navigator;
    return owner != null &&
        owner.mounted &&
        !owner.userGestureInProgress &&
        MaterialMotionScope.reduced(owner.context);
  }

  // The glass look's own transition keeps to the animation speed itself.
  Duration _paced(Duration duration) =>
      navigator?.context.isMaterialLook ?? false
      ? MotionPace.duration(duration)
      : duration;

  @override
  Duration get transitionDuration =>
      _instant ? Duration.zero : _paced(super.transitionDuration);

  @override
  Duration get reverseTransitionDuration =>
      _instant ? Duration.zero : _paced(super.reverseTransitionDuration);

  @override
  void changedExternalState() {
    super.changedExternalState();
    final clock = controller;
    if (clock == null || !clock.isAnimating || !_instant) return;
    settleRouteAfterBuild(clock, () => _instant);
  }
}
