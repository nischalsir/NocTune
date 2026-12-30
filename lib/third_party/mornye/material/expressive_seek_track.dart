// From Mornye (lib/widgets/expressive_seek_track.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder's parent. Changed for NocTune:
// its own names and imports, and it draws the wave itself, as the painter of
// material_3_expressive 1.1.3 (MIT) does.

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../decorative_phase.dart';
import 'material_layer.dart';
import 'repaint_on_change.dart';
import 'slider_hold.dart';

/// Expressive track motion around the native slider's seeking and accessibility.
class ExpressiveSeekTrack extends StatefulWidget {
  const ExpressiveSeekTrack({
    super.key,
    required this.playing,
    required this.child,
    this.held = false,
  });

  final bool playing;
  final Widget child;

  /// A finger is scrubbing: the track doubles to [heldTrack] and the handle grows to [heldHandle] until it
  /// lets go.
  final bool held;

  static const double restTrack = 4;
  static const double heldTrack = 8;
  static const Size restHandle = Size(4, 24);
  static const Size heldHandle = Size(4, 32);

  @override
  State<ExpressiveSeekTrack> createState() => _ExpressiveSeekTrackState();
}

class _ExpressiveSeekTrackState extends State<ExpressiveSeekTrack>
    with TickerProviderStateMixin {
  final _phase = DecorativePhase(const Duration(milliseconds: 1800));
  late final _amplitude =
      AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 250),
      )..addStatusListener((status) {
        if (status == AnimationStatus.dismissed) _phase.stop();
      });
  late final _amplitudeCurve = CurvedAnimation(
    parent: _amplitude,
    curve: Curves.easeInOutCubic,
  );
  late final _hold = AnimationController.unbounded(vsync: this);
  late final _animation = Listenable.merge([_phase, _amplitude, _hold]);
  late final _trackShape = ExpressiveSeekTrackShape(
    phase: _phase,
    amplitude: _amplitudeCurve,
    hold: _hold,
  );
  late final _thumbShape = _HeldHandleShape(_hold);
  late SliderThemeData _theme;
  bool _motionEnabled = false;
  bool _movesWave = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _motionEnabled =
        !MediaQuery.disableAnimationsOf(context) &&
        TickerMode.valuesOf(context).enabled;
    _movesWave = MaterialMotionScope.of(context)
        .atLeast(MaterialMotionTier.mid);
    // Reuse the shapes and colors while playback or a drag moves the thumb.
    _theme = SliderTheme.of(context).copyWith(
      trackHeight: ExpressiveSeekTrack.restTrack,
      trackShape: _trackShape,
      thumbShape: _thumbShape,
      thumbSize: const WidgetStatePropertyAll(ExpressiveSeekTrack.restHandle),
    );
    _syncHold();
    final motion = AppMotion.effects(
      context,
      const AppMotionSpec(Duration(milliseconds: 250), Curves.easeInOutCubic),
    );
    _amplitude.duration = motion.duration;
    _amplitudeCurve.curve = motion.curve;
    _amplitudeCurve.reverseCurve = motion.leaving;
    _syncAnimation();
  }

  @override
  void didUpdateWidget(ExpressiveSeekTrack oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.playing != widget.playing) _syncAnimation();
    if (oldWidget.held != widget.held) _syncHold();
  }

  void _syncHold() => springHold(
    _hold,
    widget.held,
    still: MediaQuery.disableAnimationsOf(context),
  );

  void _syncAnimation() {
    if (!_motionEnabled || !_movesWave) {
      // A still wave can mark playback without frames between positions.
      _phase.stop();
      _amplitude.value = _motionEnabled && widget.playing ? 1 : 0;
    } else if (widget.playing) {
      _phase.start();
      _amplitude.forward();
    } else {
      _amplitude.reverse();
      if (_amplitude.isDismissed) _phase.stop();
    }
  }

  @override
  void dispose() {
    _hold.dispose();
    _amplitudeCurve.dispose();
    _amplitude.dispose();
    _phase.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    // Keep wave ticks out of SliderTheme and its dependents.
    child: RepaintOnChange(
      repaint: _animation,
      child: SliderTheme(data: _theme, child: widget.child),
    ),
  );
}

/// The handle bar, grown toward [ExpressiveSeekTrack.heldHandle] by [hold].
class _HeldHandleShape extends HandleThumbShape {
  const _HeldHandleShape(this.hold);

  final Animation<double> hold;

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    final t = hold.value;
    super.paint(
      context,
      center,
      activationAnimation: activationAnimation,
      enableAnimation: enableAnimation,
      isDiscrete: isDiscrete,
      labelPainter: labelPainter,
      parentBox: parentBox,
      sliderTheme: t <= 0
          ? sliderTheme
          : sliderTheme.copyWith(
              thumbSize: WidgetStatePropertyAll(
                Size.lerp(
                  ExpressiveSeekTrack.restHandle,
                  ExpressiveSeekTrack.heldHandle,
                  t,
                ),
              ),
            ),
      textDirection: textDirection,
      value: value,
      textScaleFactor: textScaleFactor,
      sizeWithOverflow: sizeWithOverflow,
    );
  }
}

/// The played part as a wave, without changing the slider's gestures.
class ExpressiveSeekTrackShape extends RoundedRectSliderTrackShape {
  const ExpressiveSeekTrackShape({
    required ValueListenable<double> phase,
    required Animation<double> amplitude,
    ValueListenable<double>? hold,
  }) : _phase = phase,
       _amplitude = amplitude,
       _hold = hold;

  final ValueListenable<double> _phase;
  final Animation<double> _amplitude;
  final ValueListenable<double>? _hold;

  double get phase => _phase.value * 2 * math.pi;
  double get amplitude => _amplitude.value;

  /// How far a scrub has thickened the track, 0 to 1.
  double get hold => _hold?.value ?? 0;

  @override
  void paint(
    PaintingContext context,
    Offset offset, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required TextDirection textDirection,
    required Offset thumbCenter,
    Offset? secondaryOffset,
    bool isDiscrete = false,
    bool isEnabled = false,
    double additionalActiveTrackHeight = 2,
  }) {
    final preferred = getPreferredRect(
      parentBox: parentBox,
      offset: offset,
      sliderTheme: sliderTheme,
      isEnabled: isEnabled,
      isDiscrete: isDiscrete,
    );
    if (preferred.isEmpty) return;
    // A scrub thickens the track about its centre line; touch and layout
    // keep the resting track.
    final held = hold;
    final track = held <= 0
        ? preferred
        : Rect.fromCenter(
            center: preferred.center,
            width: preferred.width,
            height:
                preferred.height *
                (1 +
                    held *
                        (ExpressiveSeekTrack.heldTrack /
                                ExpressiveSeekTrack.restTrack -
                            1)),
          );
    final rtl = textDirection == TextDirection.rtl;
    final fraction =
        ((rtl ? track.right - thumbCenter.dx : thumbCenter.dx - track.left) /
                track.width)
            .clamp(0.0, 1.0);
    final active = Color.lerp(
      sliderTheme.disabledActiveTrackColor,
      sliderTheme.activeTrackColor,
      enableAnimation.value,
    )!;
    final inactive = Color.lerp(
      sliderTheme.disabledInactiveTrackColor,
      sliderTheme.inactiveTrackColor,
      enableAnimation.value,
    )!;
    final canvas = context.canvas;
    canvas.save();
    // The whole line mirrors, the wave and the end mark with it.
    canvas.translate(rtl ? track.right : track.left, track.top);
    if (rtl) canvas.scale(-1, 1);
    _paintLine(canvas, track.size, track.width * fraction, active, inactive);
    canvas.restore();
  }

  /// Clear of the handle on either side: a gap past its half thickness.
  static const _clear = 6.0 + 2.0;
  static const _innerCorner = 2.0;
  static const _wave = 3.0;
  static const _wavelength = 40.0;
  static const _stop = 4.0;
  static const _stopInset = 2.0;

  void _paintLine(
    Canvas canvas,
    Size size,
    double thumb,
    Color active,
    Color inactive,
  ) {
    final corner = Radius.circular(size.height / 2);
    const inner = Radius.circular(_innerCorner);
    final rest = thumb + _clear;
    if (rest < size.width - corner.x) {
      canvas.drawRRect(
        RRect.fromLTRBAndCorners(
          rest,
          0,
          size.width,
          size.height,
          topLeft: inner,
          bottomLeft: inner,
          topRight: corner,
          bottomRight: corner,
        ),
        Paint()..color = inactive,
      );
    }
    final played = thumb - _clear;
    if (played > corner.x) {
      if (amplitude > 0) {
        _paintWave(canvas, size, played, active);
      } else {
        canvas.drawRRect(
          RRect.fromLTRBAndCorners(
            0,
            0,
            played,
            size.height,
            topLeft: corner,
            bottomLeft: corner,
            topRight: inner,
            bottomRight: inner,
          ),
          Paint()..color = active,
        );
      }
    }
    final stop = size.width - _stopInset - _stop / 2;
    if (stop - _stop / 2 >= rest) {
      canvas.drawCircle(
        Offset(stop, size.height / 2),
        _stop / 2,
        Paint()..color = active,
      );
    }
  }

  /// Its ends are half the stroke in, so the round caps end where the flat
  /// line would.
  void _paintWave(Canvas canvas, Size size, double end, Color color) {
    final half = size.height / 2;
    final last = end - half;
    if (last <= half) return;
    final height = _wave * amplitude.clamp(0.0, 1.0);
    double at(double x) =>
        half + height * math.sin(phase + x * 2 * math.pi / _wavelength);
    final path = Path()..moveTo(half, at(half));
    for (var x = half + 1.5; x <= last; x += 1.5) {
      path.lineTo(x, at(x));
    }
    path.lineTo(last, at(last));
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = size.height
        ..color = color,
    );
  }
}
