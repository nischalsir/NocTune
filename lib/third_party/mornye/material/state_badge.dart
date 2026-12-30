// From Mornye (lib/widgets/error_card.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder's parent. Changed for NocTune:
// only the badge.

import 'package:flutter/material.dart';

import 'material_layer.dart';

/// The glyph of an empty or a failed page in a tonal circle.
class StateBadge extends StatelessWidget {
  const StateBadge({
    super.key,
    required this.icon,
    this.failure = false,
    this.size = pageSize,
  });

  /// A state that has the page or a section to itself.
  static const pageSize = 56.0;

  /// A state drawn as one boxed row.
  static const inlineSize = 40.0;

  final IconData icon;
  final bool failure;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: failure
              ? Color.alphaBlend(
                  colors.error.withValues(alpha: 0.14),
                  colors.surface,
                )
              : colors.secondaryContainer,
          shape: BoxShape.circle,
        ),
        child: AppIcon(
          icon,
          size: size / 2,
          color: failure ? colors.error : colors.onSecondaryContainer,
        ),
      ),
    );
  }
}
