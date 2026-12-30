// From Mornye (lib/widgets/expressive_pressable.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder. Changed for NocTune:
// the give alone, for a control that reports its own press.

import 'package:flutter/material.dart';

import 'material_springs.dart';

/// Gives under a finger, and springs back.
class MaterialPressGive extends StatefulWidget {
  const MaterialPressGive({
    super.key,
    this.pressedScale = .97,
    required this.builder,
  });

  final double pressedScale;

  /// Builds the control, which passes its highlight on.
  final Widget Function(
    BuildContext context,
    ValueChanged<bool> onHighlightChanged,
  )
  builder;

  @override
  State<MaterialPressGive> createState() => _MaterialPressGiveState();
}

class _MaterialPressGiveState extends State<MaterialPressGive> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final motion = MaterialMotion.spatialFast(context);
    return AnimatedScale(
      scale: _pressed ? widget.pressedScale : 1,
      duration: motion.duration,
      curve: motion.curve,
      child: widget.builder(context, (pressed) {
        if (mounted) setState(() => _pressed = pressed);
      }),
    );
  }
}
