// From Mornye (lib/widgets/eased_size.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder's parent. Changed for NocTune:
// only its imports.

import 'package:flutter/widgets.dart';

import 'material_layer.dart';

/// Moves to a new height of [child] instead of jumping there. Without motion
/// it steps aside: an [AnimatedSize] of no duration dirties itself in layout.
class EasedSize extends StatelessWidget {
  const EasedSize({
    super.key,
    this.alignment = Alignment.topCenter,
    this.clipBehavior = Clip.hardEdge,
    required this.child,
  });

  final AlignmentGeometry alignment;
  final Clip clipBehavior;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final motion = AppMotion.surface(context);
    if (motion.duration == Duration.zero) return child;
    return AnimatedSize(
      duration: motion.duration,
      curve: motion.curve,
      alignment: alignment,
      clipBehavior: clipBehavior,
      child: child,
    );
  }
}
