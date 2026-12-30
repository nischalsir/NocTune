// From Mornye (lib/widgets/app_switch.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder. Changed for NocTune:
// only the glass style's switch is kept, and the lens is drawn by
// liquid_glass_easy.

import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:flutter/cupertino.dart' show CupertinoColors;
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liquid_glass_easy/liquid_glass_easy.dart' show LiquidGlassBatch;

import '../../core/theme/app_look.dart';
import '../spotiflac/mornye_liquid_backdrop.dart';
import '../spotiflac/runtime_profile_provider.dart';
import 'motion.dart';
import 'slide_transition.dart';

/// The iOS 27 switch: a wide oval thumb that can be dragged across, and that
/// turns into a clear lens under a finger that rests on it.
class MornyeSwitch extends StatelessWidget {
  const MornyeSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    this.semanticLabel,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) => context.isMaterialLook
      ? Semantics(
          label: semanticLabel,
          child: Switch(value: value, onChanged: onChanged),
        )
      : _GlassSwitch(
          value: value,
          onChanged: onChanged,
          semanticLabel: semanticLabel,
        );
}

class _GlassSwitch extends StatefulWidget {
  const _GlassSwitch({
    required this.value,
    required this.onChanged,
    required this.semanticLabel,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;
  final String? semanticLabel;

  @override
  State<_GlassSwitch> createState() => _SwitchState();
}

class _SwitchState extends State<_GlassSwitch> with TickerProviderStateMixin {
  /// How far the thumb travels, from off to on.
  static const double _travel = 22;
  static const double _thumbWidth = 37;

  /// The held lens at iOS 27's size: 58 x 38.33 around the 37 x 24 thumb.
  static const double _heldWidthGrowth = 21;
  static const double _heldHeightGrowth = 43 / 3;

  /// A tap lifts its finger before this, and keeps the thumb white.
  static const _liftDelay = Duration(milliseconds: 200);
  Timer? _lift;

  double? _dragPosition;
  bool _dragCancelled = false;

  /// The thumb, from off (0) to on (1). A drag places it under the finger;
  /// otherwise the snappy spring carries it to rest, starting from the
  /// finger's velocity on release and from its own velocity when a new
  /// value interrupts it.
  late final AnimationController _thumb = AnimationController.unbounded(
    vsync: this,
    value: widget.value ? 1 : 0,
  );

  /// The side the thumb is moving to, or null after a drag placed it.
  late double? _thumbTarget = _thumb.value;

  /// The finger's velocity, in thumb travels a second, for the next move.
  double? _releaseVelocity;

  /// How far a held thumb has turned to glass.
  late final AnimationController _press = AnimationController.unbounded(
    vsync: this,
  );

  @override
  void didUpdateWidget(_GlassSwitch oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.onChanged == null) {
      _lift?.cancel();
      if (_press.value != 0) _press.value = 0;
    }
  }

  @override
  void dispose() {
    _lift?.cancel();
    _thumb.dispose();
    _press.dispose();
    super.dispose();
  }

  /// The lens lifts within about 120 ms and settles more slowly, as on iOS 27.
  void _hold(bool held) {
    _lift?.cancel();
    if (!held && _press.value == 0 && !_press.isAnimating) return;
    _press.animateWith(
      SpringSimulation(
        held ? MornyeMotion.effectsFastSpring : MornyeMotion.fastSpring,
        _press.value,
        held ? 1 : 0,
        _press.velocity,
        snapToEnd: true,
      ),
    );
  }

  /// Sends the thumb to the current value's side unless a drag holds it.
  /// Runs during build, after the parent has applied a new value, so a
  /// released thumb never heads for the old side first.
  void _followValue() {
    if (_dragPosition != null) return;
    final target = widget.value ? 1.0 : 0.0;
    final velocity = _releaseVelocity;
    _releaseVelocity = null;
    if (MediaQuery.disableAnimationsOf(context)) {
      _thumbTarget = target;
      if (_thumb.value != target) _thumb.value = target;
      return;
    }
    if (target == _thumbTarget && velocity == null) return;
    _thumbTarget = target;
    _thumb.animateWith(
      SpringSimulation(
        MornyeMotion.snappySpring,
        _thumb.value,
        target,
        velocity ?? _thumb.velocity,
        snapToEnd: true,
      ),
    );
  }

  void _place(double position) {
    final wasOn = (_dragPosition ?? (widget.value ? 1.0 : 0.0)) >= 0.5;
    _dragPosition = position;
    _thumbTarget = null;
    _thumb.value = position;
    if ((position >= 0.5) != wasOn) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    // Only a device that draws shader lenses reads the glass settings.
    final lensPossible =
        ImageFilter.isShaderFilterSupported &&
        !MediaQuery.disableAnimationsOf(context);
    if (!lensPossible) return _build(context, lens: false);
    return Consumer(
      builder: (context, ref, _) => _build(
        context,
        // The lens is small and only there while held, so lighter effects
        // and low clarity keep it.
        lens:
            widget.onChanged != null &&
            !ref.watch(
              mornyeGlassContrastBlockedProvider(
                MediaQuery.highContrastOf(context),
              ),
            ),
      ),
    );
  }

  /// The thumb as a clear lens, grown around its resting center.
  Widget _heldThumb(double held) {
    final height = 24 + _heldHeightGrowth * held;
    final radius = BorderRadius.circular(height / 2);
    return SizedBox(
      width: _thumbWidth,
      height: 24,
      child: OverflowBox(
        minWidth: _thumbWidth + _heldWidthGrowth * held,
        maxWidth: _thumbWidth + _heldWidthGrowth * held,
        minHeight: height,
        maxHeight: height,
        // A held lens lies over the track and reads it, even inside a group.
        child: LiquidGlassBatch.exclude(
          child: MornyeLiquidBackdrop(
            borderRadius: radius,
            clarity: 1,
            blurSigma: 0,
            interaction: true,
            progress: held,
            refractionDepth: 0.24,
            refractionWidth: 14,
            // The white thumb fills the growing lens and fades as it lifts.
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Colors.white.withValues(
                  alpha: (1 - held * 1.4).clamp(0.0, 1.0),
                ),
                borderRadius: radius,
              ),
              child: const SizedBox.expand(),
            ),
          ),
        ),
      ),
    );
  }

  Widget _build(BuildContext context, {required bool lens}) {
    final value = widget.value;
    final onChanged = widget.onChanged;
    final scheme = Theme.of(context).colorScheme;
    final active = CupertinoColors.systemGreen.resolveFrom(context);
    final enabled = onChanged != null;
    final fade = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : MornyeMotion.effectsFast.duration;
    final inactive = scheme.brightness == Brightness.dark
        ? const Color(0xff39393d)
        : const Color(0xff8e8e93);
    _followValue();

    final thumb = AnimatedBuilder(
      animation: _press,
      builder: (context, child) {
        final held = lens ? _press.value.clamp(0.0, 1.0) : 0.0;
        return held > 0 ? _heldThumb(held) : child!;
      },
      child: Container(
        width: _thumbWidth,
        height: 24,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
        ),
      ),
    );
    final position = _dragPosition ?? (value ? 1.0 : 0.0);
    final control = AnimatedContainer(
      duration: fade,
      curve: MornyeMotion.effectsFast.curve,
      width: 63,
      height: 28,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: position >= 0.5 ? active : inactive,
        borderRadius: BorderRadius.circular(14),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          // Only a resize changes the travel. Keep the thumb inside a narrow
          // track and clamp the spring at both ends while it settles.
          final travel = (constraints.maxWidth - _thumbWidth).clamp(
            0.0,
            _travel,
          );
          final rtl = Directionality.of(context) == TextDirection.rtl;
          final distance = (rtl ? -travel : travel) / _thumbWidth;
          return Align(
            alignment: AlignmentDirectional.centerStart,
            child: RepaintingSlideTransition(
              position: _thumb.drive(
                Animatable<Offset>.fromCallback(
                  (value) => Offset(value.clamp(0.0, 1.0) * distance, 0),
                ),
              ),
              child: thumb,
            ),
          );
        },
      ),
    );

    return Listener(
      onPointerDown: (_) => _dragCancelled = false,
      onPointerUp: (_) => _hold(false),
      onPointerCancel: (_) {
        _dragCancelled = true;
        _hold(false);
      },
      child: Semantics(
        label: widget.semanticLabel,
        toggled: value,
        enabled: enabled,
        child: Opacity(
          opacity: enabled ? 1 : 0.5,
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: enabled ? () => onChanged(!value) : null,
              borderRadius: BorderRadius.circular(22),
              // InkWell supplies keyboard and accessible activation. The
              // thumb uses only paint/layout, even on a page of switches.
              child: ExcludeSemantics(
                child: GestureDetector(
                  // The thumb turns to glass under a finger that rests on it
                  // or drags it. A tap would only blink it clear mid-move.
                  onHorizontalDragDown: enabled && lens
                      ? (_) {
                          _lift?.cancel();
                          _lift = Timer(_liftDelay, () => _hold(true));
                        }
                      : null,
                  // A drag picks the thumb up where it is, also mid-move.
                  onHorizontalDragStart: enabled
                      ? (_) {
                          if (lens) _hold(true);
                          _place(_thumb.value.clamp(0.0, 1.0));
                        }
                      : null,
                  onHorizontalDragUpdate: enabled
                      ? (event) {
                          final direction =
                              Directionality.of(context) == TextDirection.rtl
                              ? -1.0
                              : 1.0;
                          _place(
                            ((_dragPosition ?? (value ? 1 : 0)) +
                                    event.delta.dx * direction / _travel)
                                .clamp(0.0, 1.0),
                          );
                        }
                      : null,
                  onHorizontalDragEnd: enabled
                      ? (details) {
                          final next =
                              (_dragPosition ?? (value ? 1 : 0)) >= 0.5;
                          final direction =
                              Directionality.of(context) == TextDirection.rtl
                              ? -1.0
                              : 1.0;
                          setState(() {
                            _dragPosition = null;
                            // The thumb leaves the finger at its speed.
                            _releaseVelocity =
                                (details.primaryVelocity ?? 0) *
                                direction /
                                _travel;
                          });
                          _hold(false);
                          if (!_dragCancelled && next != value) onChanged(next);
                        }
                      : null,
                  onHorizontalDragCancel: enabled
                      ? () {
                          setState(() => _dragPosition = null);
                          _hold(false);
                        }
                      : null,
                  child: SizedBox(
                    width: 71,
                    height: 44,
                    child: Center(child: control),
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
