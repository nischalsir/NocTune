// From Mornye (lib/widgets/expressive_button.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder's parent. Changed for NocTune:
// its own names and imports.

import 'package:flutter/material.dart';

import 'expressive_pressable.dart';

/// Expressive actions retain caller colors, disabled states and flexible labels.
class ExpressiveButton extends StatelessWidget {
  const ExpressiveButton({
    super.key,
    required this.onPressed,
    required this.child,
    this.icon,
    this.style,
    this.outlined = false,
    this.tonal = false,
    this.text = false,
  });

  final VoidCallback? onPressed;
  final Widget child;
  final Widget? icon;
  final ButtonStyle? style;
  final bool outlined;
  final bool tonal;

  /// Low-emphasis action without a container, like [TextButton].
  final bool text;

  /// [style] with its text style in the theme's font: a button's own text
  /// style replaces the theme's label style whole, family included.
  static ButtonStyle? _inThemeFont(BuildContext context, ButtonStyle? style) {
    final text = style?.textStyle;
    final family = Theme.of(context).textTheme.labelLarge?.fontFamily;
    if (style == null || text == null || family == null) return style;
    return style.copyWith(
      textStyle: WidgetStateProperty.resolveWith((states) {
        final resolved = text.resolve(states);
        return resolved == null || resolved.fontFamily != null
            ? resolved
            : resolved.copyWith(fontFamily: family);
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final icon = this.icon;
    final style = _inThemeFont(context, this.style);
    const target = ButtonStyle(
      minimumSize: WidgetStatePropertyAll(Size.square(48)),
    );
    final effectiveStyle = style?.merge(target) ?? target;
    final button = switch ((text, outlined, tonal)) {
      (true, _, _) => TextButton.icon(
        onPressed: onPressed,
        style: effectiveStyle,
        icon: icon,
        label: child,
      ),
      (_, true, _) => OutlinedButton.icon(
        onPressed: onPressed,
        style: effectiveStyle,
        icon: icon,
        label: child,
      ),
      (_, _, true) => FilledButton.tonalIcon(
        onPressed: onPressed,
        style: effectiveStyle,
        icon: icon,
        label: child,
      ),
      _ => FilledButton.icon(
        onPressed: onPressed,
        style: effectiveStyle,
        icon: icon,
        label: child,
      ),
    };
    return PhonePressGive(enabled: onPressed != null, child: button);
  }
}
