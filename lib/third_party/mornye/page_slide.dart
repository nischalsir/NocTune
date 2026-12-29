// From Mornye (lib/theme/page_transitions.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder. Changed for NocTune:
// only the phone's page change is kept, without the app's own pace setting.

import 'package:flutter/cupertino.dart';

import 'motion.dart';

/// Pages slide in from the side and the one below moves over a little. With
/// reduced motion on they change at once, but a back swipe still moves with
/// the finger.
class MornyePageSlide extends PageTransitionsBuilder {
  const MornyePageSlide();

  static const _slide = CupertinoPageTransitionsBuilder();

  static bool _reduced(BuildContext context, NavigatorState? navigator) =>
      MediaQuery.maybeDisableAnimationsOf(context) == true &&
      !(navigator?.userGestureInProgress ?? false);

  @override
  Duration get transitionDuration =>
      MotionPace.duration(_slide.transitionDuration);

  @override
  Duration get reverseTransitionDuration =>
      MotionPace.duration(_slide.reverseTransitionDuration);

  @override
  DelegatedTransitionBuilder? get delegatedTransition {
    final delegated = _slide.delegatedTransition;
    if (delegated == null) return null;
    return (context, animation, secondaryAnimation, allowSnapshotting, child) =>
        _reduced(context, Navigator.maybeOf(context))
        ? child
        : delegated(
            context,
            animation,
            secondaryAnimation,
            allowSnapshotting,
            child,
          );
  }

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final reduced = _reduced(context, route.navigator);
    // The Offstage is always present, so switching in and out of a gesture
    // keeps the wrapped transition's state (and its drag recognizer).
    return Offstage(
      offstage: reduced && animation.status == AnimationStatus.reverse,
      child: _slide.buildTransitions<T>(
        route,
        context,
        reduced ? kAlwaysCompleteAnimation : animation,
        reduced ? kAlwaysDismissedAnimation : secondaryAnimation,
        child,
      ),
    );
  }
}
