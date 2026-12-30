import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';

import '../../third_party/mornye/page_slide.dart';
import 'cover_accent.dart';
import 'noc_palette.dart';

/// The app's typeface, or the device's own.
String nocFontFamily = 'Inter';

/// The family of a font file the user chose, once it is loaded.
String? customFontFamily;

/// Uses the device's typeface from the next theme built on. A font of the
/// user's own goes before both.
void useSystemFont(bool system) =>
    nocFontFamily = customFontFamily ?? (system ? 'sans-serif' : 'Inter');

final _appThemes =
    <Brightness, ((NocAccent, Color?, String, TargetPlatform), ThemeData)>{};

/// The app's theme as [buildNocTheme] makes it. The same object as long as
/// nothing it is made of changes: a new one has the whole app rebuilt.
ThemeData appNocTheme(
  Brightness brightness,
  NocAccent accent, {
  Color? coverAccent,
}) {
  final from = (accent, coverAccent, nocFontFamily, defaultTargetPlatform);
  if (_appThemes[brightness] case (final before, final theme)
      when before == from) {
    return theme;
  }
  final theme = buildNocTheme(brightness, accent, coverAccent: coverAccent);
  _appThemes[brightness] = (from, theme);
  return theme;
}

/// Builds the Material theme for one brightness and accent. A [coverAccent],
/// taken from the playing track's artwork, replaces the chosen accent. The
/// player sets its own [fontFamily], and a page with a colour of its own all
/// of its palette in [page].
ThemeData buildNocTheme(
  Brightness brightness,
  NocAccent accent, {
  Color? coverAccent,
  String? fontFamily,
  NocPalette? page,
}) {
  fontFamily ??= nocFontFamily;
  final dark = brightness == Brightness.dark;
  final base = dark ? NocPalette.dark(accent) : NocPalette.light(accent);
  final palette =
      page ??
      (coverAccent == null
          ? base
          : base.copyWith(
              accent: coverAccent,
              onAccent: onAccentFor(coverAccent),
            ));

  final scheme =
      ColorScheme.fromSeed(
        seedColor: palette.accent,
        brightness: brightness,
      ).copyWith(
        primary: palette.accent,
        onPrimary: palette.onAccent,
        surface: palette.background,
        onSurface: palette.textPrimary,
        onSurfaceVariant: palette.textSecondary,
        outline: palette.textSecondary,
        outlineVariant: page != null
            ? const Color(0x29FFFFFF)
            : dark
            ? const Color(0xFF38383A)
            : const Color(0xFFC6C6C8),
        surfaceContainerLowest: palette.background,
        surfaceContainerLow: palette.glassSolid,
        surfaceContainer: palette.glassSolid,
        surfaceContainerHigh: page != null
            ? Color.alphaBlend(const Color(0x1FFFFFFF), page.background)
            : dark
            ? const Color(0xFF2C2C2E)
            : palette.glassSolid,
        surfaceContainerHighest: page != null
            ? Color.alphaBlend(const Color(0x2EFFFFFF), page.background)
            : dark
            ? const Color(0xFF3A3A3C)
            : const Color(0xFFE5E5EA),
        surfaceTint: Colors.transparent,
      );

  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    scaffoldBackgroundColor: palette.background,
    extensions: [palette],
    fontFamily: fontFamily,
    textTheme: _textTheme(palette),
    splashFactory: NoSplash.splashFactory,
    pageTransitionsTheme: PageTransitionsTheme(
      builders: {
        for (final platform in TargetPlatform.values)
          platform: const MornyePageSlide(),
      },
    ),
    iconTheme: IconThemeData(color: palette.textPrimary),
    dividerTheme: DividerThemeData(color: scheme.outlineVariant, space: 1),
    // Shapes are left to the slider itself, which draws the current
    // Material track and bar-shaped handle.
    sliderTheme: SliderThemeData(
      activeTrackColor: palette.accent,
      inactiveTrackColor: palette.textTertiary.withValues(alpha: 0.35),
      thumbColor: palette.accent,
      overlayColor: palette.accent.withValues(alpha: 0.16),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: palette.glassSolid,
      contentTextStyle: TextStyle(color: palette.textPrimary),
      actionTextColor: palette.accent,
      disabledActionTextColor: palette.textSecondary,
    ),
    // Every menu looks like the Home list's: a solid rounded panel.
    popupMenuTheme: PopupMenuThemeData(
      color: brightness == Brightness.light
          ? Colors.white
          : scheme.surfaceContainerHigh,
      surfaceTintColor: Colors.transparent,
      elevation: 3,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      menuPadding: const EdgeInsets.symmetric(vertical: 12),
      labelTextStyle: WidgetStatePropertyAll(
        TextStyle(
          fontFamily: fontFamily,
          fontSize: 16,
          color: palette.textPrimary,
        ),
      ),
    ),
  );
}

// Tracking is set per size: display text is tightened as it grows, body stays
// near zero, and the small uppercase eyebrow labels are opened up.
TextTheme _textTheme(NocPalette p) {
  return TextTheme(
    displaySmall: TextStyle(
      fontSize: 38,
      height: 1.02,
      fontWeight: FontWeight.w800,
      letterSpacing: -1.1,
      color: p.textPrimary,
    ),
    headlineSmall: TextStyle(
      fontSize: 26,
      height: 1.1,
      fontWeight: FontWeight.w800,
      letterSpacing: -0.6,
      color: p.textPrimary,
    ),
    titleLarge: TextStyle(
      fontSize: 20,
      height: 1.2,
      fontWeight: FontWeight.w700,
      letterSpacing: -0.3,
      color: p.textPrimary,
    ),
    titleMedium: TextStyle(
      fontSize: 16,
      height: 1.25,
      fontWeight: FontWeight.w600,
      letterSpacing: -0.1,
      color: p.textPrimary,
    ),
    titleSmall: TextStyle(
      fontSize: 14,
      height: 1.3,
      fontWeight: FontWeight.w600,
      color: p.textPrimary,
    ),
    bodyLarge: TextStyle(fontSize: 16, height: 1.45, color: p.textPrimary),
    bodyMedium: TextStyle(fontSize: 14, height: 1.45, color: p.textSecondary),
    bodySmall: TextStyle(fontSize: 12, height: 1.4, color: p.textSecondary),
    labelLarge: TextStyle(
      fontSize: 14,
      fontWeight: FontWeight.w600,
      letterSpacing: 0.1,
      color: p.textPrimary,
    ),
    labelMedium: TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w600,
      letterSpacing: 0.2,
      color: p.textSecondary,
    ),
    labelSmall: TextStyle(
      fontSize: 11,
      fontWeight: FontWeight.w700,
      letterSpacing: 1.2,
      color: p.textSecondary,
    ),
  );
}
