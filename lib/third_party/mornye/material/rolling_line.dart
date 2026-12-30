// From Mornye (lib/widgets/motion/rolling_line.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder's parent. Changed for NocTune:
// its own names and imports.

import 'package:flutter/material.dart';

import 'material_layer.dart';

/// One line of text whose next words roll in from below as the old ones
/// leave above, or the other way with [back].
class RollingLine extends StatelessWidget {
  const RollingLine(
    this.text, {
    super.key,
    this.style,
    this.back = false,
    this.alignment = AlignmentDirectional.centerStart,
  });

  final String text;
  final TextStyle? style;

  /// The way it turns: true comes from above.
  final bool back;
  final AlignmentDirectional alignment;

  /// Reduced motion changes the words in place.
  static const _still = AppMotionSpec(Duration.zero, Curves.linear);

  @override
  Widget build(BuildContext context) {
    final motion = AppMotion.effects(context, _still);
    final label = Text(
      text,
      key: ValueKey(text),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: style,
    );
    if (motion.duration == Duration.zero ||
        MaterialMotionScope.of(context) == MaterialMotionTier.low ||
        !TickerMode.valuesOf(context).enabled) {
      return Align(
        alignment: alignment,
        widthFactor: 1,
        heightFactor: 1,
        child: label,
      );
    }
    final from = back ? -0.8 : 0.8;
    return ClipRect(
      child: AnimatedSwitcher(
        duration: motion.duration,
        switchInCurve: motion.curve,
        switchOutCurve: motion.leaving,
        layoutBuilder: (current, previous) =>
            Stack(alignment: alignment, children: [...previous, ?current]),
        transitionBuilder: (child, animation) {
          final arrives = child.key == ValueKey(text);
          return FadeTransition(
            opacity: animation,
            child: SlideTransition(
              position: Tween(
                begin: Offset(0, arrives ? from : -from),
                end: Offset.zero,
              ).animate(animation),
              child: child,
            ),
          );
        },
        child: label,
      ),
    );
  }
}
