// The text sizes of Mornye's glass style (lib/theme/mornye_theme.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune's palette.

import 'package:flutter/material.dart';

import '../../third_party/spotiflac/mornye_theme.dart';
import 'app_look.dart';
import 'noc_palette.dart';
import 'noc_theme.dart';

/// Mornye's type scale, for the pages laid out as its own.
TextTheme mornyeTextTheme(NocPalette palette) {
  final text = TextStyle(
    fontFamily: nocFontFamily,
    fontSize: 17,
    letterSpacing: -0.41,
    color: palette.textPrimary,
  );
  final display = text.copyWith(
    fontSize: 34,
    fontWeight: FontWeight.w700,
    letterSpacing: 0.38,
  );
  return TextTheme(
    displayLarge: display.copyWith(fontSize: 57),
    displaySmall: display.copyWith(fontSize: 36),
    headlineLarge: display,
    headlineMedium: display.copyWith(fontSize: 28, letterSpacing: 0.36),
    headlineSmall: display.copyWith(fontSize: 22, letterSpacing: 0.35),
    titleLarge: display.copyWith(fontSize: 20, fontWeight: FontWeight.w600),
    titleMedium: text.copyWith(fontWeight: FontWeight.w500),
    titleSmall: text.copyWith(
      fontSize: 15,
      fontWeight: FontWeight.w600,
      letterSpacing: -0.23,
    ),
    bodyLarge: text,
    bodyMedium: text.copyWith(fontSize: 15, letterSpacing: -0.23),
    bodySmall: text.copyWith(
      fontSize: 13,
      letterSpacing: -0.08,
      color: palette.textSecondary,
    ),
    labelLarge: text.copyWith(fontWeight: FontWeight.w600),
    labelMedium: text.copyWith(
      fontSize: 13,
      fontWeight: FontWeight.w500,
      letterSpacing: -0.08,
    ),
    labelSmall: text.copyWith(
      fontSize: 11,
      fontWeight: FontWeight.w500,
      letterSpacing: -0.24,
      color: palette.textSecondary,
    ),
  );
}

/// Sets [child] in Mornye's type scale, with the app's own colours.
class MornyeType extends StatelessWidget {
  const MornyeType({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Theme(
    // The Material look has a type scale of its own.
    data: context.isMaterialLook
        ? Theme.of(context)
        : Theme.of(context).copyWith(textTheme: mornyeTextTheme(context.noc)),
    child: child,
  );
}

/// The theme of Mornye's glass over [app]'s: its surfaces and text sizes,
/// with NocTune's accent, typeface and palette.
ThemeData mornyeGlassTheme(ThemeData app, {required double glassClarity}) {
  final palette = app.extension<NocPalette>()!;
  final base = MornyeTheme.build(app.brightness, glassClarity: glassClarity);
  // The Material look has its own surfaces, shapes and type.
  if (app.extension<MaterialLook>() != null) {
    return app.copyWith(
      extensions: [...base.extensions.values, ...app.extensions.values],
    );
  }
  return base.copyWith(
    colorScheme: base.colorScheme.copyWith(primary: palette.accent),
    textTheme: base.textTheme.apply(fontFamily: nocFontFamily),
    extensions: [...base.extensions.values, palette],
  );
}
