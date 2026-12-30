import 'package:flutter/material.dart';

import '../tr.dart';

/// Accent colours the user can choose between in Settings: the app's red and
/// the system colours of iOS, as Mornye has them (lib/theme/mornye_theme.dart).
enum NocAccent {
  red('Red (default)', Color(0xFFE5182B), Color(0xFFC8101F)),
  orange('Orange', Color(0xFFFF9F0A), Color(0xFFC93400)),
  green('Green', Color(0xFF30D158), Color(0xFF24863D)),
  teal('Teal', Color(0xFF64D2FF), Color(0xFF0071A4)),
  blue('Blue', Color(0xFF0A84FF), Color(0xFF0071E3)),
  purple('Purple', Color(0xFFBF5AF2), Color(0xFF8944AB)),
  pink('Pink', Color(0xFFFF375F), Color(0xFFD30F45));

  const NocAccent(this._label, this.onDark, this.onLight);

  final String _label;
  String get label => tr(_label);

  /// Accent used on dark surfaces.
  final Color onDark;

  /// Darker variant that keeps contrast on light surfaces.
  final Color onLight;
}

/// NocTune's colour roles. Widgets read these instead of raw colours so the
/// light theme, dark theme and the user's accent all flow through one place.
@immutable
class NocPalette extends ThemeExtension<NocPalette> {
  const NocPalette({
    required this.background,
    required this.glass,
    required this.glassSolid,
    required this.glassChrome,
    required this.glassBorder,
    required this.accent,
    required this.onAccent,
    required this.textPrimary,
    required this.textSecondary,
    required this.textTertiary,
    required this.coolBlue,
    required this.scrim,
  });

  factory NocPalette.dark(NocAccent accent) => NocPalette(
    background: Colors.black,
    // `#1C1C1E` over the page, and translucent over anything else.
    glass: const Color(0x1FEBEBFA),
    glassSolid: const Color(0xFF1C1C1E),
    glassChrome: const Color(0xC4121214),
    glassBorder: const Color(0x1FFFFFFF),
    accent: accent.onDark,
    onAccent:
        ThemeData.estimateBrightnessForColor(accent.onDark) == Brightness.dark
        ? Colors.white
        : Colors.black,
    textPrimary: Colors.white,
    textSecondary: const Color(0xFF98989F),
    textTertiary: const Color(0xFF7C7C82),
    coolBlue: const Color(0xFF6C8FD9),
    scrim: const Color(0xB3000000),
  );

  factory NocPalette.light(NocAccent accent) => NocPalette(
    background: Colors.white,
    glass: const Color(0xE6EFEFF5),
    glassSolid: const Color(0xFFF2F2F7),
    glassChrome: const Color(0xE0FFFFFF),
    glassBorder: const Color(0x1A0B1020),
    accent: accent.onLight,
    onAccent: Colors.white,
    textPrimary: Colors.black,
    textSecondary: const Color(0xFF6C6C70),
    textTertiary: const Color(0xFF74747A),
    coolBlue: const Color(0xFF2F5FC4),
    scrim: const Color(0x66000000),
  );

  /// Page base colour.
  final Color background;

  /// Translucent fill for glass panels.
  final Color glass;

  /// Opaque stand-in for [glass] when blur is unavailable or contrast is raised.
  final Color glassSolid;

  /// Denser fill for floating chrome (navigation, mini-player) that sits over
  /// arbitrary content, so its labels stay legible above bright artwork.
  final Color glassChrome;

  /// Hairline edge of glass panels.
  final Color glassBorder;

  final Color accent;
  final Color onAccent;
  final Color textPrimary;
  final Color textSecondary;
  final Color textTertiary;

  /// Restrained secondary accent for informational detail.
  final Color coolBlue;

  /// Dimming layer behind modal surfaces and over artwork.
  final Color scrim;

  @override
  NocPalette copyWith({Color? accent, Color? onAccent}) => NocPalette(
    background: background,
    glass: glass,
    glassSolid: glassSolid,
    glassChrome: glassChrome,
    glassBorder: glassBorder,
    accent: accent ?? this.accent,
    onAccent: onAccent ?? this.onAccent,
    textPrimary: textPrimary,
    textSecondary: textSecondary,
    textTertiary: textTertiary,
    coolBlue: coolBlue,
    scrim: scrim,
  );

  @override
  NocPalette lerp(NocPalette? other, double t) {
    if (other == null) return this;
    return NocPalette(
      background: Color.lerp(background, other.background, t)!,
      glass: Color.lerp(glass, other.glass, t)!,
      glassSolid: Color.lerp(glassSolid, other.glassSolid, t)!,
      glassChrome: Color.lerp(glassChrome, other.glassChrome, t)!,
      glassBorder: Color.lerp(glassBorder, other.glassBorder, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      onAccent: Color.lerp(onAccent, other.onAccent, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      textTertiary: Color.lerp(textTertiary, other.textTertiary, t)!,
      coolBlue: Color.lerp(coolBlue, other.coolBlue, t)!,
      scrim: Color.lerp(scrim, other.scrim, t)!,
    );
  }
}

extension NocPaletteContext on BuildContext {
  NocPalette get noc => Theme.of(this).extension<NocPalette>()!;
}
