// From Mornye (lib/widgets/mornye_page_sheet.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder. Changed for NocTune:
// the springs are written out here; the system back swipe, the tinted
// overlay behind it and the wide-window forms are left out.

import 'dart:math' as math;

import 'package:flutter/cupertino.dart'
    show CupertinoDynamicColor, kCupertinoModalBarrierColor;
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import '../../core/motion.dart';
import '../../core/theme/app_look.dart';
import 'motion.dart';

/// The page sheet's fill: the elevated grouped background, a step above the
/// black page in dark mode so the sheet reads as a layer.
Color mornyePageSheetColor(BuildContext context) => context.isMaterialLook
    ? Theme.of(context).colorScheme.surface
    : Theme.of(context).brightness == Brightness.dark
    ? const Color(0xff1c1c1e)
    : const Color(0xfff2f2f7);

/// Marks the pages of a [showMornyePageSheet] sheet, so the first of them
/// can offer to close it.
class MornyePageSheetScope extends InheritedWidget {
  const MornyePageSheetScope({
    super.key,
    required this.close,
    required super.child,
  });

  /// Dismisses the whole sheet.
  final VoidCallback close;

  static MornyePageSheetScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<MornyePageSheetScope>();

  @override
  bool updateShouldNotify(MornyePageSheetScope oldWidget) => false;
}

/// Presents [builder]'s page as a page sheet: it rises over the current page
/// (tab bar included) to just under the status bar, and pages pushed from it
/// open inside it. A drag down at the top of the first page, the Close
/// button, or Back on the first page dismisses it.
Future<T?> showMornyePageSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
}) => Navigator.of(context, rootNavigator: true).push(
  _PageSheetRoute<T>(
    builder: builder,
    barrierColor: CupertinoDynamicColor.resolve(
      kCupertinoModalBarrierColor,
      context,
    ),
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    reducedMotion: MediaQuery.disableAnimationsOf(context),
  ),
);

class _PageSheetRoute<T> extends PopupRoute<T> {
  _PageSheetRoute({
    required this.builder,
    required this.barrierColor,
    required this.barrierLabel,
    required this.reducedMotion,
  });

  static final _leaving = SpringDescription.withDurationAndBounce(
    duration: const Duration(milliseconds: 250),
  );
  static final _settling = SpringDescription.withDurationAndBounce(
    duration: const Duration(milliseconds: 350),
  );

  final WidgetBuilder builder;
  final bool reducedMotion;

  @override
  final Color barrierColor;

  @override
  final String barrierLabel;

  @override
  bool get barrierDismissible => true;

  @override
  Duration get transitionDuration => reducedMotion
      ? Duration.zero
      : MotionPace.duration(const Duration(milliseconds: 700));

  @override
  Duration get reverseTransitionDuration => reducedMotion
      ? Duration.zero
      : MotionPace.duration(const Duration(milliseconds: 350));

  /// True while a finger, and the settle after it, places the sheet.
  bool _followsFinger = false;
  late final CurvedAnimation _eased = CurvedAnimation(
    parent: animation!,
    // The 500 ms and 250 ms springs.
    curve: const SpringCurve(frequency: 12.57, seconds: 0.7),
    reverseCurve: const FlippedCurve(
      SpringCurve(frequency: 25.13, seconds: 0.35),
    ),
  );

  double get _height => subtreeContext?.size?.height ?? 0;

  late final _slide = animation!.drive(
    Animatable<double>.fromCallback(
      (value) => 1 - (_followsFinger ? value : _eased.value),
    ),
  );

  /// Moves the sheet down by [delta] pixels and returns what is left over
  /// once it is fully open again, for the list to scroll.
  double _dragBy(double delta) {
    final controller = this.controller!;
    final height = _height;
    if (height <= 0 || !isCurrent) return delta;
    _followsFinger = true;
    final next = controller.value - delta / height;
    if (next >= 1) {
      controller.value = 1;
      _followsFinger = false;
      return (1 - next) * height;
    }
    controller.value = math.max(next, 0);
    return 0;
  }

  /// Ends a drag that moved the sheet, at [velocity] pixels a second
  /// downwards: it closes on a quick flick or past a third of the way.
  void _release(double velocity) {
    if (!_followsFinger) return;
    final controller = this.controller!;
    final height = _height;
    final offset = (1 - controller.value) * height;
    final unitVelocity = height > 0 ? -velocity / height : 0.0;
    final dismiss =
        isCurrent &&
        (velocity > 700 || (velocity > -300 && offset > height / 3));
    if (dismiss) {
      navigator!.pop();
      if (!reducedMotion) {
        controller.animateBackWith(
          SpringSimulation(
            MotionPace.spring(_leaving),
            controller.value,
            0,
            unitVelocity,
          ),
        );
      }
      return;
    }
    if (reducedMotion || controller.value >= 1) {
      controller.value = 1;
      _followsFinger = false;
      return;
    }
    controller
        .animateWith(
          SpringSimulation(
            MotionPace.spring(_settling),
            controller.value,
            1,
            unitVelocity,
          ),
        )
        // A new drag or a pop cancels the settle and keeps the finger mode.
        .then((_) {
          if (!isActive) return;
          controller.value = 1;
          _followsFinger = false;
        });
  }

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => _PageSheet(route: this);

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) =>
      FractionalTranslation(translation: Offset(0, _slide.value), child: child);

  @override
  void dispose() {
    _eased.dispose();
    super.dispose();
  }
}

class _PageSheet extends StatefulWidget {
  const _PageSheet({required this.route});

  final _PageSheetRoute<Object?> route;

  @override
  State<_PageSheet> createState() => _PageSheetState();
}

class _PageSheetState extends State<_PageSheet> {
  /// The strip of the page behind that shows under the status bar.
  static const double _topGap = 10;
  static const double _radius = 38;

  final _navigatorKey = GlobalKey<NavigatorState>();
  late final _scroll = _SheetScrollController(widget.route);

  void _close() {
    if (widget.route.isCurrent) Navigator.of(context).pop();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final color = mornyePageSheetColor(context);
    return Padding(
      padding: EdgeInsets.only(top: media.padding.top + _topGap),
      child: ClipRSuperellipse(
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(_radius),
        ),
        child: Material(
          color: color,
          child: Builder(
            builder: (context) => MediaQuery(
              // Pages lay out in the sheet, below the status bar. The size
              // stays the screen's: glass finds what is behind it by it, and
              // with the sheet's own size it showed what is further down.
              data: media
                  .removePadding(removeTop: true)
                  .removeViewPadding(removeTop: true),
              child: MornyePageSheetScope(
                close: _close,
                child: HeroControllerScope.none(
                  child: NavigatorPopHandler<Object?>(
                    onPopWithResult: (_) =>
                        _navigatorKey.currentState?.maybePop(),
                    child: Navigator(
                      key: _navigatorKey,
                      onGenerateInitialRoutes: (_, _) => [
                        MaterialPageRoute<void>(
                          builder: (context) => PrimaryScrollController(
                            controller: _scroll,
                            child: widget.route.builder(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The first page's list: a drag down at its top moves the sheet instead.
class _SheetScrollController extends ScrollController {
  _SheetScrollController(this.sheet);

  final _PageSheetRoute<Object?> sheet;

  @override
  ScrollPosition createScrollPosition(
    ScrollPhysics physics,
    ScrollContext context,
    ScrollPosition? oldPosition,
  ) => _SheetScrollPosition(
    sheet: sheet,
    physics: physics,
    context: context,
    oldPosition: oldPosition,
    initialPixels: initialScrollOffset,
    keepScrollOffset: keepScrollOffset,
    debugLabel: debugLabel,
  );
}

class _SheetScrollPosition extends ScrollPositionWithSingleContext {
  _SheetScrollPosition({
    required this.sheet,
    required super.physics,
    required super.context,
    super.oldPosition,
    super.initialPixels,
    super.keepScrollOffset,
    super.debugLabel,
  });

  final _PageSheetRoute<Object?> sheet;
  bool _movesSheet = false;

  @override
  void applyUserOffset(double delta) {
    if (axis == Axis.vertical &&
        (_movesSheet || (delta > 0 && pixels <= minScrollExtent))) {
      final rest = sheet._dragBy(delta);
      _movesSheet = sheet._followsFinger;
      if (rest != 0) super.applyUserOffset(rest);
      return;
    }
    super.applyUserOffset(delta);
  }

  @override
  void goBallistic(double velocity) {
    if (_movesSheet) {
      _movesSheet = false;
      sheet._release(-velocity);
      super.goBallistic(0);
      return;
    }
    super.goBallistic(velocity);
  }

  @override
  void dispose() {
    if (_movesSheet) sheet._release(0);
    super.dispose();
  }
}
