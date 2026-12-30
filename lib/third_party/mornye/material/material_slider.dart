// From Mornye (lib/widgets/app_slider.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder's parent. Changed for NocTune:
// Flutter's own expressive track and handle, with a track shape of its own
// for a slider that fills from the middle.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart' show kPressTimeout, kTouchSlop;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;

import 'slider_hold.dart';

/// The Material look's slider. The track thickens while a finger holds it, a
/// [SliderHoldScope] above hears the hold, and a drag across the middle of a
/// [centered] one plays one tick.
class MaterialSlider extends StatefulWidget {
  const MaterialSlider({
    super.key,
    required this.value,
    required this.onChanged,
    this.onChangeEnd,
    this.min = 0,
    this.max = 1,
    this.divisions,
    this.label,
    this.semanticFormatterCallback,
    this.centered = false,
    this.vertical = false,
    this.trackThickness = 16,
    this.thumbLength = 44,
  });

  final double value;
  final ValueChanged<double>? onChanged;
  final ValueChanged<double>? onChangeEnd;
  final double min;
  final double max;
  final int? divisions;
  final String? label;
  final SemanticFormatterCallback? semanticFormatterCallback;

  /// Grows the active track from the middle of the range.
  final bool centered;

  /// Lays the slider out bottom (min) to top (max).
  final bool vertical;

  /// How thick the line is at rest, and how long its handle.
  final double trackThickness;
  final double thumbLength;

  /// How much a held track thickens: half its thickness, 4 to 8 dp, and
  /// never so far that the handle stops showing past it.
  static double heldThickness(double rest, double handle) => math.max(
    rest,
    math.min(rest + (rest * 0.5).clamp(4.0, 8.0), handle - 12),
  );

  @override
  State<MaterialSlider> createState() => _MaterialSliderState();
}

class _MaterialSliderState extends State<MaterialSlider>
    with SingleTickerProviderStateMixin {
  late final _hold = AnimationController.unbounded(vsync: this);
  int? _pointer;
  Offset _down = Offset.zero;
  bool _dragged = false;
  bool _held = false;
  double? _last;
  Timer? _pressTimer;
  ValueNotifier<bool>? _scope;

  @override
  void dispose() {
    _pressTimer?.cancel();
    _hold.dispose();
    super.dispose();
  }

  void _setHeld(bool held) {
    if (held == _held) return;
    _held = held;
    _scope?.value = held;
    springHold(_hold, held, still: MediaQuery.disableAnimationsOf(context));
  }

  void _pointerDown(PointerDownEvent event) {
    if (_pointer != null || widget.onChanged == null) return;
    _pointer = event.pointer;
    _down = event.position;
    _dragged = false;
    _last = null;
    // A finger resting on the track holds it once the slider takes the
    // press, as it does after the press timeout.
    _pressTimer = Timer(kPressTimeout, () {
      if (_pointer != null && !_dragged) _setHeld(true);
    });
  }

  void _pointerMove(PointerMoveEvent event) {
    if (event.pointer != _pointer || _dragged) return;
    _dragged = (event.position - _down).distance > kTouchSlop;
  }

  void _pointerUp(PointerEvent event) {
    if (event.pointer != _pointer) return;
    _pointer = null;
    _pressTimer?.cancel();
    _setHeld(false);
  }

  void _changed(double value) {
    if (_pointer != null) {
      _setHeld(true);
      if (_dragged) _tickInTheMiddle(value);
      _last = value;
    }
    widget.onChanged!(value);
  }

  void _changeEnded(double value) {
    // A scroll that takes the finger ends the slider's press early.
    _pressTimer?.cancel();
    _setHeld(false);
    widget.onChangeEnd?.call(value);
  }

  /// One tick as a drag reaches the middle or jumps across it.
  void _tickInTheMiddle(double value) {
    if (!widget.centered) return;
    final middle = (widget.min + widget.max) / 2;
    final near = (widget.max - widget.min) * 1e-6;
    int side(double v) =>
        (v - middle).abs() <= near ? 0 : (v > middle ? 1 : -1);
    final from = side(_last ?? widget.value);
    final to = side(value);
    if (from != to && (to == 0 || from != 0)) HapticFeedback.selectionClick();
  }

  @override
  Widget build(BuildContext context) {
    _scope = SliderHoldScope.writerOf(context);
    final enabled = widget.onChanged != null;
    final slider = Listener(
      onPointerDown: _pointerDown,
      onPointerMove: _pointerMove,
      onPointerUp: _pointerUp,
      onPointerCancel: _pointerUp,
      child: AnimatedBuilder(
        animation: _hold,
        // Held, the track thickens inside the slider's fixed height and its
        // ends stay as round as at rest.
        builder: (context, slider) => SliderTheme(
          data: SliderTheme.of(context).copyWith(
            // ignore: deprecated_member_use
            year2023: false,
            // The track is as wide as the row's words.
            overlayShape: SliderComponentShape.noOverlay,
            trackHeight:
                widget.trackThickness +
                (MaterialSlider.heldThickness(
                          widget.trackThickness,
                          widget.thumbLength,
                        ) -
                        widget.trackThickness) *
                    math.max(0, _hold.value),
            thumbSize: widget.thumbLength == 44
                ? null
                : WidgetStatePropertyAll(Size(4, widget.thumbLength)),
            trackShape: widget.centered ? const _CenteredTrackShape() : null,
            // A bubble would lie on its side.
            showValueIndicator: widget.vertical
                ? ShowValueIndicator.never
                : null,
          ),
          child: SizedBox(height: 48, child: slider),
        ),
        child: Slider(
          value: widget.value,
          min: widget.min,
          max: widget.max,
          divisions: widget.divisions,
          label: widget.label,
          semanticFormatterCallback: widget.semanticFormatterCallback,
          onChanged: enabled ? _changed : null,
          onChangeEnd: enabled ? _changeEnded : null,
        ),
      ),
    );
    if (!widget.vertical) return slider;
    // Min stays at the bottom in every language.
    return Directionality(
      textDirection: TextDirection.ltr,
      child: RotatedBox(quarterTurns: 3, child: slider),
    );
  }
}

/// The gapped track whose active part grows from the middle.
class _CenteredTrackShape extends SliderTrackShape with BaseSliderTrackShape {
  const _CenteredTrackShape();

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
    final track = getPreferredRect(
      parentBox: parentBox,
      offset: offset,
      sliderTheme: sliderTheme,
      isEnabled: isEnabled,
      isDiscrete: isDiscrete,
    );
    final active = Paint()
      ..color = Color.lerp(
        sliderTheme.disabledActiveTrackColor,
        sliderTheme.activeTrackColor,
        enableAnimation.value,
      )!;
    final inactive = Paint()
      ..color = Color.lerp(
        sliderTheme.disabledInactiveTrackColor,
        sliderTheme.inactiveTrackColor,
        enableAnimation.value,
      )!;
    final gap = sliderTheme.trackGap ?? 6;
    final end = Radius.circular(track.shortestSide / 2);
    const inner = Radius.circular(2);
    final canvas = context.canvas;
    void part(double left, double right, Paint paint) {
      if (right - left <= 0) return;
      canvas.drawRRect(
        RRect.fromLTRBAndCorners(
          left,
          track.top,
          right,
          track.bottom,
          topLeft: left <= track.left ? end : inner,
          bottomLeft: left <= track.left ? end : inner,
          topRight: right >= track.right ? end : inner,
          bottomRight: right >= track.right ? end : inner,
        ),
        paint,
      );
    }

    final middle = track.center.dx;
    final before = thumbCenter.dx - gap;
    final after = thumbCenter.dx + gap;
    canvas
      ..save()
      ..clipRRect(RRect.fromRectAndRadius(track, end));
    if (after < middle) {
      part(track.left, before, inactive);
      part(after, middle - 1, active);
      part(middle + 1, track.right, inactive);
    } else if (before > middle) {
      part(track.left, middle - 1, inactive);
      part(middle + 1, before, active);
      part(after, track.right, inactive);
    } else {
      part(track.left, before, inactive);
      part(after, track.right, inactive);
    }
    canvas.restore();
  }

  @override
  bool get isRounded => true;
}
