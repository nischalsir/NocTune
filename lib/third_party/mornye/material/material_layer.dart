// From Mornye (lib/theme/app_motion.dart, lib/theme/material_motion.dart and
// lib/theme/app_tokens.dart), https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder's parent. Changed for NocTune: the
// names Mornye's Material parts are written with, over NocTune's own motion,
// icons and player, so those parts keep their code.

import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show Display, FlutterView;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart' as app;
import '../../../core/screen_surface.dart';
import '../../../core/theme/app_look.dart';
import '../../../core/widgets/light_effects.dart';
import '../motion.dart';
import 'look_icon.dart';
import 'material_springs.dart';

export '../motion.dart' show MotionPace;

typedef AppIcon = LookIcon;
typedef AppMotionSpec = MotionSpec;

/// NocTune is a phone app.
const isDesktopPlatform = false;

bool materialRefreshedLayout(BuildContext context) => context.isMaterialLook;
bool materialPhoneLayout(BuildContext context) => context.isMaterialLook;

extension MornyeLook on BuildContext {
  /// The glass look.
  bool get isMornye => !isMaterialLook;
}

/// The app's size setting already reaches every coordinate here.
abstract final class AdaptiveUiScale {
  static double of(BuildContext context) => 1;
  static Offset fromWindow(BuildContext context, Offset at) => at;
}

/// Whether a picture may be made of what is drawn.
abstract final class RasterSnapshots {
  static ValueListenable<bool> get readiness => drawsOnScreen;
  static bool get ready => drawsOnScreen.value;
}

bool isHttpCoverUrl(String? source) =>
    source != null &&
    (source.startsWith('http://') || source.startsWith('https://'));

/// A cover's address: its URL, or the file it names.
String? coverImageSource(String? source) {
  if (source == null || source.isEmpty) return null;
  if (isHttpCoverUrl(source)) return source;
  if (!source.startsWith('file://')) return source;
  try {
    return Uri.parse(source).toFilePath();
  } on Object {
    return null;
  }
}

ImageProvider? coverImageProvider(String? source, {int? cacheWidth}) {
  final found = coverImageSource(source);
  if (found == null) return null;
  return ResizeImage.resizeIfNeeded(
    cacheWidth,
    null,
    isHttpCoverUrl(found)
        ? NetworkImage(found)
        : FileImage(File(found)) as ImageProvider,
  );
}

ImageProvider cachedCoverImageProvider(String source, {int? width}) =>
    NetworkImage(source);

/// Material 3 Expressive's springs, as published by Google.
abstract final class Springs {
  static SpringDescription _spring(double stiffness, double ratio) =>
      SpringDescription.withDampingRatio(
        mass: 1,
        stiffness: stiffness,
        ratio: ratio,
      );

  static final standardFastSpatial = _spring(1400, .9);
  static final standardDefaultSpatial = _spring(700, .9);
  static final standardSlowSpatial = _spring(300, .9);
  static final expressiveFastSpatial = _spring(800, .6);
  static final expressiveDefaultSpatial = _spring(380, .8);
  static final expressiveSlowSpatial = _spring(200, .8);
  static final expressiveFastEffects = _spring(3800, 1);
  static final expressiveDefaultEffects = _spring(1600, 1);
}

class SpringCurve extends SettlingCurve {
  SpringCurve.of(super.spring) : super.of();

  static final standardFast = SpringCurve.of(Springs.standardFastSpatial);
  static final standardDefault = SpringCurve.of(Springs.standardDefaultSpatial);
  static final standardSlow = SpringCurve.of(Springs.standardSlowSpatial);
  static final expressiveSlow = SpringCurve.of(Springs.expressiveSlowSpatial);
  static final expressiveFast = SpringCurve.of(Springs.expressiveFastSpatial);
  static final expressiveDefault = SpringCurve.of(
    Springs.expressiveDefaultSpatial,
  );
  static final effectsFast = SpringCurve.of(Springs.expressiveFastEffects);
  static final effectsDefault = SpringCurve.of(
    Springs.expressiveDefaultEffects,
  );
}

abstract final class AppMotion {
  static MotionSpec _or(BuildContext context, MotionSpec? still, MotionSpec to) =>
      still != null && MediaQuery.disableAnimationsOf(context) ? still : to;

  static final _effectsFast = MotionSpec(
    SpringCurve.effectsFast.duration,
    SpringCurve.effectsFast,
  );

  static MotionSpec surface(BuildContext context) =>
      MaterialMotion.surface(context);
  static MotionSpec spatial(BuildContext context, [MotionSpec? still]) =>
      _or(context, still, MaterialMotion.spatial(context));
  static MotionSpec spatialFast(BuildContext context, [MotionSpec? still]) =>
      _or(context, still, MaterialMotion.spatialFast(context));
  static MotionSpec spatialSlow(BuildContext context, [MotionSpec? still]) =>
      _or(context, still, MaterialMotion.spatialSlow(context));
  static MotionSpec effects(BuildContext context, [MotionSpec? still]) =>
      _or(context, still, MaterialMotion.effects(context));
  static MotionSpec effectsFast(BuildContext context, [MotionSpec? still]) =>
      MediaQuery.disableAnimationsOf(context)
      ? still ?? MotionSpec.still
      : _effectsFast.paced;
}

/// How much decoration the phone can afford: Performance mode asks for the
/// least of it.
enum MaterialMotionTier {
  low,
  mid,
  high,
  flagship;

  bool atLeast(MaterialMotionTier minimum) => index >= minimum.index;

  /// Cap both area and longest side of a temporary transition image. A
  /// panoramic window can fit the area budget and still exceed a texture.
  double snapshotRatio(Size size, double devicePixelRatio) {
    final dpr = devicePixelRatio.isFinite && devicePixelRatio > 0
        ? math.min(3.0, devicePixelRatio)
        : 1.0;
    if (size.isEmpty || !size.isFinite) return dpr;
    final pixels = switch (this) {
      low => 1280 * 720,
      mid => 1600 * 900,
      high => 2400 * 1080,
      flagship => 3840 * 2160,
    };
    final side = this == flagship ? 8192 : 4096;
    return math.min(
      math.min(dpr, side / size.longestSide),
      math.sqrt(pixels / (size.width * size.height)),
    );
  }
}

abstract final class MaterialMotionScope {
  static MaterialMotionTier of(BuildContext context) => LightEffects.of(context)
      ? MaterialMotionTier.low
      : MaterialMotionTier.flagship;

  static bool reduced(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context);

  static bool allows(BuildContext context, MaterialMotionTier minimum) =>
      of(context).atLeast(minimum) && !reduced(context);
}

/// The time at which [curve], which must only rise, reaches [value].
double curveTimeFor(Curve curve, double value) {
  if (value <= 0) return 0;
  if (value >= 1) return 1;
  var low = 0.0;
  var high = 1.0;
  for (var i = 0; i < 24; i++) {
    final middle = (low + high) / 2;
    if (curve.transform(middle) < value) {
      low = middle;
    } else {
      high = middle;
    }
  }
  return (low + high) / 2;
}

/// The display [view] is on, or null.
Display? displayOf(FlutterView? view) => view?.display;

/// Ticks that leave out the time a transition's first frames took.
///
/// A new page's first frames are its heaviest, and a ticker counts the time
/// they took: the next frame would show the transition already well under
/// way. Here a late frame among a run's first counts as one frame, so the
/// transition starts late and plays whole.
class SteadyStartTicks implements TickerProvider {
  const SteadyStartTicks(
    this.vsync, {
    this.held,
    this.enabled,
    this.smoothGaps = false,
  });

  final TickerProvider vsync;

  /// A controller shared with another transition can pass its ticks
  /// through unchanged, then start fresh when the next entrance begins.
  final bool Function()? enabled;

  /// True while a run that has not moved yet should stay at its start. No
  /// run waits longer than [holdLimit].
  final bool Function()? held;

  /// For an autonomous page transition, spread an occasional missed frame
  /// over the next few ticks. Never use this to sample a finger or playback.
  final bool smoothGaps;

  /// The longest a run stays at its start: past it, waiting reads as a
  /// touch that did nothing.
  static const Duration holdLimit = Duration(milliseconds: 200);

  /// A frame is late when it brings more than this many frames at once.
  static const double _late = 2.5;

  /// Cover the first three frames and the same opening at higher refresh
  /// rates. Count real time here so a slow device cannot prolong the window.
  static const int _first = 3;
  static const Duration _opening = Duration(milliseconds: 50);

  // Catch up at once on resume. A missed frame as long as the opening
  // window can still be smoothed during a running transition.
  static const Duration _pause = Duration(milliseconds: 100);

  // One listener for the app. It holds no reference to a page or its clocks.
  static final _visibility = _MotionVisibility();

  /// The lead for an entrance that must already show on its first frame.
  /// Keep the 60 Hz lead on a slow or missing display: a low idle rate
  /// reported before the touch must not skip most of the entrance.
  static Duration frameFor(BuildContext context) {
    final rate = displayOf(View.maybeOf(context))?.refreshRate;
    final frame = frameForRate(rate != null && rate > 60 ? rate : 60);
    // At half speed on a 480 Hz display, one tick of the effects spring
    // still rounds to zero alpha. Its first visible sample is at 2 ms
    // of designed time. Only the entrance lead needs this minimum.
    final visible = MotionPace.duration(const Duration(milliseconds: 2));
    return frame < visible ? visible : frame;
  }

  @visibleForTesting
  static Duration frameForRate(double? rate) {
    final hz = rate != null && rate.isFinite && rate > 0 ? rate : 60;
    return Duration(microseconds: (1e6 / hz).round());
  }

  // A smaller limit never releases accumulated time in a single frame.
  static Duration _defer(Duration pending, Duration extra, Duration limit) {
    if (pending >= limit) return pending;
    final total = pending + extra;
    return total < limit ? total : limit;
  }

  @override
  Ticker createTicker(TickerCallback onTick) {
    int? startedAt;
    var lastReturn = _visibility.returns;
    var last = Duration.zero;
    var leftOut = Duration.zero;
    var frames = 0;
    var openingEnd = Duration.zero;
    var lastRegular = Duration.zero;
    var shortest = _pause;
    var pending = Duration.zero;
    return vsync.createTicker((elapsed) {
      if (!(enabled?.call() ?? true)) {
        startedAt = null;
        onTick(elapsed);
        return;
      }
      // A run restarted inside a frame can have a first tick later than
      // the last tick of the previous run. Compare their actual start times.
      final binding = WidgetsBinding.instance;
      final start =
          binding.currentFrameTimeStamp.inMicroseconds - elapsed.inMicroseconds;
      final newRun = startedAt != start;
      final resumed = !newRun && lastReturn != _visibility.returns;
      lastReturn = _visibility.returns;
      if (newRun) {
        startedAt = start;
        last = Duration.zero;
        leftOut = Duration.zero;
        frames = 0;
        lastRegular = Duration.zero;
        shortest = _pause;
        pending = Duration.zero;
      }
      final previous = last;
      last = elapsed;
      if (frames == 0 && elapsed < holdLimit && (held?.call() ?? false)) {
        // Not begun: none of the time so far counts.
        leftOut = elapsed;
        return;
      }
      final step = elapsed - previous;
      if (step > Duration.zero) {
        final opening = frames < _first || previous < openingEnd;
        final onPace = lastRegular > Duration.zero;
        if (smoothGaps && !onPace && step < shortest) shortest = step;
        var late = false;
        var trimmed = false;
        var stepLimit = Duration.zero;
        if (opening || smoothGaps) {
          // The display may also slow down after the touch. Use its current
          // interval when deciding which frames can make up lost time.
          final dispatcher = binding.platformDispatcher;
          final display =
              displayOf(dispatcher.implicitView) ??
              dispatcher.displays.firstOrNull;
          final frame = frameForRate(display?.refreshRate);
          if (smoothGaps) stepLimit = frame * 1.5;
          if (frames == 0) {
            // Round to the nearest frame, excluding any hold before it.
            openingEnd = previous + _opening - frame * 0.5;
          }
          late = step > frame * _late;
          // A backgrounded sheet can have its first long gap before the
          // third tick. Let it finish instead of replaying the close.
          if (late && !(resumed && step >= _pause)) {
            // A cold image can stall twice. The first pause may have used up
            // the wall-clock window with only a few frames drawn. Protect the
            // remaining opening on a display that has shown a regular tick,
            // for at most one extra window. Never extend a resume this way.
            if (opening ||
                (smoothGaps &&
                    onPace &&
                    step < _pause &&
                    previous < openingEnd + _opening &&
                    previous - leftOut - pending < _opening - frame * 0.5)) {
              leftOut += step - frame;
              trimmed = true;
            }
          }
        }
        if (smoothGaps && !trimmed) {
          // Catch up by at most a third of each regular interval. A long
          // pause or a new run clears the delay.
          if (step >= _pause) {
            pending = Duration.zero;
            lastRegular = Duration.zero;
            shortest = _pause;
          } else if (step <= stepLimit) {
            lastRegular = elapsed;
            if (pending > Duration.zero) {
              final extra = step ~/ 3;
              pending = pending > extra ? pending - extra : Duration.zero;
            }
          } else if (!onPace) {
            // The first few frames can all be late. Compare them with the
            // fastest interval actually seen and defer at most one gap.
            // A steady slow display adds no delay, even at a high Hz setting.
            if (previous < holdLimit && step > shortest) {
              final gap = step - stepLimit;
              pending = _defer(
                pending,
                step - shortest,
                gap < _opening ? gap : _opening,
              );
            }
          } else {
            // Several short gaps can use up the opening before its motion
            // has been shown. For a large stall count from the visible
            // start. A steady slower cadence still uses wall time and
            // loses the extra allowance once regular ticks stop coming.
            final end = openingEnd + _opening;
            final age = late ? previous - leftOut : previous;
            final catchingUp =
                previous - pending < end ||
                (leftOut > Duration.zero && age < holdLimit);
            final cold =
                previous < end ||
                (catchingUp && previous - lastRegular < _pause);
            final limit = cold ? _opening : const Duration(milliseconds: 24);
            pending = _defer(pending, step - stepLimit, limit);
          }
        }
        frames++;
      }
      final time = elapsed - leftOut;
      onTick(smoothGaps ? time - pending : time);
    });
  }
}

// Changing window focus alone is common on desktop. Only count a return
// when the app actually disappeared, including a pause without a hide event.
class _MotionVisibility with WidgetsBindingObserver {
  _MotionVisibility() {
    WidgetsBinding.instance.addObserver(this);
  }

  int returns = 0;
  bool _away = false;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final away =
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached;
    if (_away && !away) returns++;
    _away = away;
  }
}

/// [simulation], started [seconds] in.
class TimeShiftedSimulation extends Simulation {
  TimeShiftedSimulation(this.simulation, this.seconds)
    : super(tolerance: simulation.tolerance);

  final Simulation simulation;
  final double seconds;

  @override
  double x(double time) => simulation.x(time + seconds);

  @override
  double dx(double time) => simulation.dx(time + seconds);

  @override
  bool isDone(double time) => simulation.isDone(time + seconds);
}

/// Finishing a pop can remove the route and release a Hero placeholder.
/// Wait until after layout and leave a reversed or held transition alone.
void settleRouteAfterBuild(AnimationController clock, bool Function() still) {
  final direction = clock.status;
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!clock.isAnimating || clock.status != direction || !still()) return;
    clock.value = direction == AnimationStatus.reverse ? 0 : 1;
  });
}

/// A route whose transition waits out its own slow first frames, on
/// [SteadyStartTicks].
mixin SteadyStartRoute<T> on TransitionRoute<T> {
  int _holds = 0;

  @protected
  bool get smoothFrameGaps => false;

  @override
  void handleCancelBackGesture() {
    if (isCurrent && !controller!.isCompleted) {
      // The page can be removed mid-return. Disposal cancels the ticker
      // without a final animation status, and detaches the navigator.
      final owner = navigator!;
      controller!.forward().whenCompleteOrCancel(() {
        if (owner.mounted) owner.didStopUserGesture();
      });
      return;
    }
    // The framework only restores the current route. A dialog may already
    // cover a page that the system swipe left partway through its pop.
    if (!isCurrent && isActive) controller!.value = 1;
    super.handleCancelBackGesture();
  }

  /// The real transition, even during the offstage layout used by Hero.
  Animation<double>? get entranceAnimation => controller?.view;

  /// Keeps the entrance at its start until [ready] completes, for a page
  /// that needs a moment before it can show whole. Bounded by
  /// [SteadyStartTicks.holdLimit]; an entrance already moving is left alone.
  void holdStart(Future<void> ready) {
    final controller = this.controller;
    if (controller == null ||
        controller.status != AnimationStatus.forward ||
        controller.value > 0) {
      return;
    }
    _holds++;
    void release([Object? _]) => _holds--;
    ready.then(release, onError: release);
  }

  @override
  AnimationController createAnimationController() => AnimationController(
    duration: transitionDuration,
    reverseDuration: reverseTransitionDuration,
    debugLabel: debugLabel,
    vsync: SteadyStartTicks(
      navigator!,
      smoothGaps: smoothFrameGaps,
      held: () => _holds > 0 && controller?.status == AnimationStatus.forward,
    ),
  );
}

/// Where the song on air is.
final playbackPositionProvider = Provider<Duration>(
  (ref) => ref.watch(app.playbackPositionProvider).value ?? Duration.zero,
);

String formatClock(int seconds) {
  final minutes = seconds ~/ 60;
  String two(int value) => '$value'.padLeft(2, '0');
  return minutes < 60
      ? '$minutes:${two(seconds % 60)}'
      : '${minutes ~/ 60}:${two(minutes % 60)}:${two(seconds % 60)}';
}

/// Mornye's measures on a phone.
class AppTokens {
  const AppTokens._();

  static const standard = AppTokens._();

  double get radiusBadge => 6;
  double get radiusThumb => 8;
  double get radiusCover => 12;
  double get radiusControl => 16;
  double get radiusCard => 20;
  double get radiusSheet => 28;
  double get gapXs => 4;
  double get gapSm => 8;
  double get gapMd => 12;
  double get gapLg => 16;
  double get gapXl => 24;
  double get coverMini => 44;
  double get coverCompact => 48;
  double get coverList => 56;
  double get badgeFontSize => 11;
  EdgeInsets get badgePadding =>
      const EdgeInsets.symmetric(horizontal: 6, vertical: 2);
  double get minTouchTarget => 48;
  double get headerExpandedHeight => 120;
  double get headerCollapsedTitleSize => 20;
  double get headerExpandedTitleSize => 28;
  Duration get motionFast => const Duration(milliseconds: 150);
  Duration get motionMedium => const Duration(milliseconds: 250);
  Duration get motionSlow => const Duration(milliseconds: 400);
  double get rowPaddingH => 20;
  double get rowPaddingV => 16;
  double get rowPaddingVCompact => 12;
  double get rowIconGap => 16;
  double get rowIconDividerIndent => 56;
  double get rowChevronSize => 24;
  double get rowMinHeight => 0;
  double get trackRowPaddingV => 10;
  double get headerSubtitleSize => 16;
  double get playerControlGap => 20;
  double get dialogInsetH => 40;

  BorderRadius get borderRadiusBadge => BorderRadius.circular(radiusBadge);
  BorderRadius get borderRadiusThumb => BorderRadius.circular(radiusThumb);
  BorderRadius get borderRadiusCover => BorderRadius.circular(radiusCover);
  BorderRadius get borderRadiusCard => BorderRadius.circular(radiusCard);
}

extension AppTokensContext on BuildContext {
  AppTokens get tokens => AppTokens.standard;
}

/// How far a bar's buttons stand from the edge.
double detailHeaderEdgeInset(BuildContext context) => 8;

/// A phone's lists run the whole width.
double wideListInset(BuildContext context, {double? contentMaxWidth}) => 0;

/// Whether glass may blur what is behind it.
bool backdropBlurOf(BuildContext context) => !LightEffects.of(context);
