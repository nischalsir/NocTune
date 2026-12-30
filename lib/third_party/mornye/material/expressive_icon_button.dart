// From Mornye (lib/widgets/expressive_icon_button.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder's parent. Changed for NocTune:
// the shapes of
// Material 3 Expressive's buttons are written out here.

import 'package:flutter/material.dart';

import 'expressive_button_group.dart';
import 'material_layer.dart';

/// The corners of Material 3 Expressive's three button sizes: at rest square,
/// and under a finger.
enum ExpressiveButtonSize {
  small(12, 8),
  medium(16, 12),
  large(28, 16);

  const ExpressiveButtonSize(this.square, this.pressed);

  final double square;
  final double pressed;
}

/// A shape that is round at rest, square once selected, and tighter under a
/// finger. [round] false keeps it square throughout.
WidgetStateProperty<OutlinedBorder> expressiveShape({
  required double height,
  ExpressiveButtonSize size = ExpressiveButtonSize.small,
  bool round = true,
}) => WidgetStateProperty.resolveWith((states) {
  final radius = states.contains(WidgetState.pressed)
      ? size.pressed
      : round && !states.contains(WidgetState.selected)
      ? height / 2
      : size.square;
  return RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius));
});

/// Compact expressive transport/header actions with the same accessible target
/// and tooltip as the standard Material fallback.
class ExpressiveIconButton extends StatelessWidget {
  const ExpressiveIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.selected,
    this.size = 48,
    this.width,
    this.iconSize = 24,
    this.foregroundColor,
    this.backgroundColor,
    this.disabledForegroundColor,
    this.disabledBackgroundColor,
  });

  final Widget icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool? selected;
  final double size;

  /// Wider than [size] tall for a pill, as a button group's segments are;
  /// square by default.
  final double? width;
  final double iconSize;
  final Color? foregroundColor;
  final Color? backgroundColor;

  /// The usual faded colors by default. A filled button that eases on and
  /// off gives its own.
  final Color? disabledForegroundColor;
  final Color? disabledBackgroundColor;

  @override
  Widget build(BuildContext context) {
    final expressive = !MaterialMotionScope.reduced(context);
    final slot = expressive ? ExpressiveButtonGroupSlot.widthOf(context) : null;
    final style =
        expressiveFill(
          Theme.of(context).colorScheme,
          foregroundColor,
          backgroundColor,
          disabledForeground: disabledForegroundColor,
          disabledBackground: disabledBackgroundColor,
        ).copyWith(
          fixedSize: WidgetStatePropertyAll(Size(slot ?? width ?? size, size)),
          minimumSize: const WidgetStatePropertyAll(Size.zero),
          padding: const WidgetStatePropertyAll(EdgeInsets.zero),
          shape: expressive ? expressiveShape(height: size) : null,
        );
    final create = backgroundColor == null ? IconButton.new : IconButton.filled;
    return create(
      icon: icon,
      iconSize: iconSize,
      tooltip: tooltip,
      onPressed: onPressed,
      isSelected: selected,
      style: style,
    );
  }
}

/// Icon button colors that fade like Material's when disabled. Without a
/// [background] the button stays transparent.
ButtonStyle expressiveFill(
  ColorScheme scheme,
  Color? foreground,
  Color? background, {
  Color? disabledForeground,
  Color? disabledBackground,
}) => ButtonStyle(
  foregroundColor: WidgetStateProperty.resolveWith(
    (states) => states.contains(WidgetState.disabled)
        ? disabledForeground ?? scheme.onSurface.withValues(alpha: 0.38)
        : foreground,
  ),
  backgroundColor: WidgetStateProperty.resolveWith(
    (states) => background == null
        ? Colors.transparent
        : states.contains(WidgetState.disabled)
        ? disabledBackground ?? scheme.onSurface.withValues(alpha: 0.12)
        : background,
  ),
);
