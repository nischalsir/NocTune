// From Mornye (lib/widgets/app_icon_button.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder's parent. Changed for NocTune:
// its own names and imports.

import 'package:flutter/material.dart';

import 'expressive_pressable.dart';
import 'glyph_swap.dart';
import 'material_layer.dart';

export 'glyph_swap.dart' show GlyphSwapKind;

enum _AppIconButtonVariant { standard, filled, tonal }

/// Drop-in [IconButton] with the Material 3 Expressive shape and press motion.
///
/// Mornye, reduced motion and dense buttons ([padding], [constraints],
/// [visualDensity] or a sizing [style]) keep the exact [IconButton] layout.
class AppIconButton extends StatelessWidget {
  const AppIconButton({
    super.key,
    required this.icon,
    required this.onPressed,
    this.tooltip,
    this.color,
    this.iconSize,
    this.isSelected,
    this.selectedIcon,
    this.style,
    this.padding,
    this.constraints,
    this.visualDensity,
    this.selectedSwap = GlyphSwapKind.pop,
  }) : _variant = _AppIconButtonVariant.standard;

  const AppIconButton.filled({
    super.key,
    required this.icon,
    required this.onPressed,
    this.tooltip,
    this.color,
    this.iconSize,
    this.isSelected,
    this.selectedIcon,
    this.style,
    this.padding,
    this.constraints,
    this.visualDensity,
    this.selectedSwap = GlyphSwapKind.pop,
  }) : _variant = _AppIconButtonVariant.filled;

  const AppIconButton.filledTonal({
    super.key,
    required this.icon,
    required this.onPressed,
    this.tooltip,
    this.color,
    this.iconSize,
    this.isSelected,
    this.selectedIcon,
    this.style,
    this.padding,
    this.constraints,
    this.visualDensity,
    this.selectedSwap = GlyphSwapKind.pop,
  }) : _variant = _AppIconButtonVariant.tonal;

  final Widget icon;
  final VoidCallback? onPressed;
  final String? tooltip;
  final Color? color;
  final double? iconSize;
  final bool? isSelected;
  final Widget? selectedIcon;
  final ButtonStyle? style;
  final EdgeInsetsGeometry? padding;
  final BoxConstraints? constraints;
  final VisualDensity? visualDensity;

  /// How [selectedIcon] comes in when the button becomes selected on a
  /// Material phone: [GlyphSwapKind.love] for a heart, which then settles
  /// back out. Either way the glyphs swap with a spring, not in one frame.
  final GlyphSwapKind selectedSwap;
  final _AppIconButtonVariant _variant;

  bool get _keepsMaterialLayout {
    final style = this.style;
    return padding != null ||
        constraints != null ||
        visualDensity != null ||
        style != null &&
            (style.padding != null ||
                style.minimumSize != null ||
                style.fixedSize != null ||
                style.maximumSize != null ||
                style.visualDensity != null ||
                style.tapTargetSize != null ||
                style.shape != null ||
                style.iconSize != null);
  }

  @override
  Widget build(BuildContext context) {
    // A plain button in a toned row takes the row's container.
    final tone =
        _variant == _AppIconButtonVariant.standard &&
            this.style == null &&
            color == null
        ? AppIconButtonTone.maybeOf(context)
        : null;
    final expressive =
        materialRefreshedLayout(context) &&
        !MediaQuery.disableAnimationsOf(context) &&
        !_keepsMaterialLayout;
    var style = this.style ?? tone;
    if (expressive) style = style?.merge(_expressiveStyle) ?? _expressiveStyle;
    final variant = tone == null ? _variant : _AppIconButtonVariant.tonal;
    var icon = this.icon;
    var selectedIcon = this.selectedIcon == null
        ? null
        : this.selectedIcon;
    final selected = isSelected;
    if (selectedIcon != null &&
        selected != null &&
        materialRefreshedLayout(context)) {
      // One glyph in both slots, so a change of selection swaps it on a
      // spring in place of in one frame.
      icon = selectedIcon = GlyphSwap(
        value: selected,
        kind: selected
            ? selectedSwap
            : selectedSwap == GlyphSwapKind.love
            ? GlyphSwapKind.settle
            : GlyphSwapKind.pop,
        child: selected ? selectedIcon : icon,
      );
    }
    final button = switch (variant) {
      _AppIconButtonVariant.standard => IconButton(
        icon: icon,
        selectedIcon: selectedIcon,
        onPressed: onPressed,
        tooltip: tooltip,
        color: color,
        iconSize: iconSize,
        isSelected: isSelected,
        style: style,
        padding: padding,
        constraints: constraints,
        visualDensity: visualDensity,
      ),
      _AppIconButtonVariant.filled => IconButton.filled(
        icon: icon,
        selectedIcon: selectedIcon,
        onPressed: onPressed,
        tooltip: tooltip,
        color: color,
        iconSize: iconSize,
        isSelected: isSelected,
        style: style,
        padding: padding,
        constraints: constraints,
        visualDensity: visualDensity,
      ),
      _AppIconButtonVariant.tonal => IconButton.filledTonal(
        icon: icon,
        selectedIcon: selectedIcon,
        onPressed: onPressed,
        tooltip: tooltip,
        color: color,
        iconSize: iconSize,
        isSelected: isSelected,
        style: style,
        padding: padding,
        constraints: constraints,
        visualDensity: visualDensity,
      ),
    };
    return expressive
        ? button
        : PhonePressGive(enabled: onPressed != null, child: button);
  }

  /// Material 3 Expressive's round button, which squares off under a finger.
  static final _expressiveStyle = ButtonStyle(
    shape: WidgetStateProperty.resolveWith(
      (states) => RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(
          states.contains(WidgetState.pressed) ? 8 : 20,
        ),
      ),
    ),
  );
}

/// Gives the plain [AppIconButton]s under it [style] and a tonal container,
/// as a bar does so its actions match its back button.
class AppIconButtonTone extends InheritedWidget {
  const AppIconButtonTone({
    super.key,
    required ButtonStyle this.style,
    required super.child,
  });

  /// Keeps the buttons under it plain inside a toned row, such as a search
  /// field's own clear button.
  const AppIconButtonTone.plain({super.key, required super.child})
    : style = null;

  final ButtonStyle? style;

  static ButtonStyle? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppIconButtonTone>()?.style;

  @override
  bool updateShouldNotify(AppIconButtonTone oldWidget) =>
      style != oldWidget.style;
}
