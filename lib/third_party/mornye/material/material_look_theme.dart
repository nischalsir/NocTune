// From Mornye (lib/theme/app_theme.dart, lib/theme/dynamic_color_wrapper.dart
// and lib/theme/app_tokens.dart), https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder. Changed for NocTune: phones only,
// Flutter's own Material library in place of material_ui, whose expressive
// button shapes are set here, and NocTune's palette filled from the scheme.

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/app_look.dart';
import '../../../core/theme/noc_palette.dart';
import 'phone_page_transition.dart';

class MaterialLookTheme {
  /// Shared surfaces use one radius scale; actions use round Material shapes.
  static const radiusCover = 12.0;
  static const radiusControl = 16.0;
  static const radiusCard = 20.0;
  static const radiusSheet = 28.0;

  /// The bundled variable face; its wght and ROND axes stay variable.
  static const String bundledFontFamily = 'Google Sans Flex';

  /// Full ROND for the Expressive brand roles of [bundledFontFamily].
  static const double brandRoundness = 100;

  /// The refreshed look keeps every role of a seed or wallpaper scheme, so
  /// surfaces carry its hue. Only the page moves to the base tone of its own
  /// container ladder: a wallpaper scheme's older page matches its low tier,
  /// which would hide the quiet fills.
  static ColorScheme refreshedScheme(ColorScheme scheme) => scheme.copyWith(
    surface: scheme.brightness == Brightness.dark
        ? scheme.surfaceDim
        : scheme.surfaceBright,
  );

  static final _made = <Object, ThemeData>{};

  /// The theme for one brightness: in the [wallpaper]'s colours, or in a
  /// scheme made from [seed].
  static ThemeData build(
    Brightness brightness, {
    required Map<String, Color>? wallpaper,
    required Color seed,
    required bool pureBlack,
    required bool softLight,
    required String? fontFamily,
  }) {
    final key = (
      brightness,
      '$wallpaper',
      wallpaper == null ? seed : null,
      pureBlack,
      softLight,
      fontFamily,
      defaultTargetPlatform,
    );
    if (_made[key] case final made?) return made;
    // Light and dark of the last two choices.
    if (_made.length >= 4) _made.remove(_made.keys.first);

    var scheme = ColorScheme.fromSeed(
      seedColor: wallpaper?['primary'] ?? seed,
      brightness: brightness,
    );
    if (wallpaper != null) scheme = _inWallpaper(scheme, wallpaper);
    // The page tone settles before pure black, which wins.
    scheme = refreshedScheme(scheme);
    final dark = brightness == Brightness.dark;
    if (!dark && softLight) scheme = _softLightScheme(scheme);
    if (dark && pureBlack) scheme = _applyAmoledColors(scheme);
    return _made[key] = _build(
      scheme,
      family: fontFamily,
      isAmoled: dark && pureBlack,
    );
  }

  /// The scheme of the [wallpaper]'s colours for one brightness.
  static ColorScheme wallpaperScheme(
    Brightness brightness,
    Map<String, Color> wallpaper,
  ) => _inWallpaper(
    ColorScheme.fromSeed(
      seedColor: wallpaper['primary']!,
      brightness: brightness,
    ),
    wallpaper,
  );

  static ColorScheme _inWallpaper(ColorScheme base, Map<String, Color> c) {
    // A container is dark in the dark, and light in the light. Newer versions
    // of Android turn some of them round, and text that crosses from one onto
    // the page could then not be read.
    ({Color? container, Color? on}) pair(String role) {
      final container = c['${role}_container'];
      final on = c['on_${role}_container'];
      if (container == null || on == null) {
        return (container: container, on: on);
      }
      final dark = base.brightness == Brightness.dark;
      final turned =
          container.computeLuminance() > on.computeLuminance() == dark;
      return turned
          ? (container: on, on: container)
          : (container: container, on: on);
    }

    final primary = pair('primary');
    final secondary = pair('secondary');
    final tertiary = pair('tertiary');
    return base.copyWith(
      primary: c['primary'],
      onPrimary: c['on_primary'],
      primaryContainer: primary.container,
      onPrimaryContainer: primary.on,
      secondary: c['secondary'],
      onSecondary: c['on_secondary'],
      secondaryContainer: secondary.container,
      onSecondaryContainer: secondary.on,
      tertiary: c['tertiary'],
      onTertiary: c['on_tertiary'],
      tertiaryContainer: tertiary.container,
      onTertiaryContainer: tertiary.on,
      error: c['error'],
      onError: c['on_error'],
      errorContainer: c['error_container'],
      onErrorContainer: c['on_error_container'],
      surface: c['surface'],
      onSurface: c['on_surface'],
      onSurfaceVariant: c['on_surface_variant'],
      surfaceBright: c['surface_bright'],
      surfaceDim: c['surface_dim'],
      surfaceContainerLowest: c['surface_container_lowest'],
      surfaceContainerLow: c['surface_container_low'],
      surfaceContainer: c['surface_container'],
      surfaceContainerHigh: c['surface_container_high'],
      surfaceContainerHighest: c['surface_container_highest'],
      outline: c['outline'],
      outlineVariant: c['outline_variant'],
    );
  }

  /// NocTune's colour roles in [scheme]: what draws glass in the other look
  /// is a plain container here.
  static NocPalette _palette(ColorScheme scheme) => NocPalette(
    background: scheme.surface,
    glass: scheme.surfaceContainerLow,
    glassSolid: scheme.surfaceContainerLow,
    glassChrome: scheme.surfaceContainer,
    glassBorder: Colors.transparent,
    accent: scheme.primary,
    onAccent: scheme.onPrimary,
    textPrimary: scheme.onSurface,
    textSecondary: scheme.onSurfaceVariant,
    textTertiary: scheme.outline,
    coolBlue: scheme.tertiary,
    scrim: scheme.scrim.withValues(alpha: .5),
  );

  static ThemeData _build(
    ColorScheme scheme, {
    required String? family,
    required bool isAmoled,
  }) {
    final textTheme = _expressiveTextTheme(family);
    final button = _pressShape;

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      pageTransitionsTheme: PageTransitionsTheme(
        builders: {
          for (final platform in TargetPlatform.values)
            platform: const MaterialPhonePageTransitionsBuilder(),
        },
      ),
      scaffoldBackgroundColor: scheme.surface,
      appBarTheme: _appBarTheme(scheme, family, isAmoled: isAmoled),
      cardTheme: _cardTheme(scheme),
      iconButtonTheme: IconButtonThemeData(style: ButtonStyle(shape: button)),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          elevation: 1,
          padding: _buttonPadding,
        ).copyWith(shape: button),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(padding: _buttonPadding)
            .copyWith(shape: button),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(padding: _buttonPadding)
            .copyWith(shape: button),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        ).copyWith(shape: button),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        elevation: 3,
        backgroundColor: scheme.primaryContainer,
        foregroundColor: scheme.onPrimaryContainer,
      ),
      inputDecorationTheme: _inputDecorationTheme(scheme),
      listTileTheme: _listTileTheme(scheme),
      dialogTheme: _dialogTheme(scheme),
      bottomSheetTheme: _bottomSheetTheme(scheme),
      navigationBarTheme: _navigationBarTheme(scheme),
      snackBarTheme: _snackBarTheme(scheme, family),
      progressIndicatorTheme: _progressIndicatorTheme(scheme),
      sliderTheme: _sliderTheme(scheme),
      switchTheme: switchTheme(scheme),
      chipTheme: _chipTheme(scheme, family),
      popupMenuTheme: _popupMenuTheme(scheme),
      menuTheme: _menuTheme(scheme),
      menuButtonTheme: _menuButtonTheme,
      tabBarTheme: _tabBarTheme(scheme, family),
      dividerTheme: _dividerTheme(scheme),
      extensions: [_palette(scheme), const MaterialLook()],
      fontFamily: family,
      fontFamilyFallback: _fontFallback(family),
      textTheme: textTheme,
      primaryTextTheme: textTheme,
    );
  }

  /// Expressive buttons are pills whose corners tighten under the finger.
  static final _pressShape = WidgetStateProperty.resolveWith<OutlinedBorder?>(
    (states) => states.contains(WidgetState.pressed)
        ? RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))
        : RoundedRectangleBorder(borderRadius: BorderRadius.circular(100)),
  );

  /// Google Sans Flex has no stars, music notes, arrows or check marks, so a
  /// missing symbol takes Inter's, which is bundled and matches it, before the
  /// system font that would clash. Imported and system fonts keep their own.
  static List<String>? _fontFallback(String? family) =>
      family == bundledFontFamily ? const ['Inter'] : null;

  // Display, headline and title roles are the Expressive brand roles, so they
  // take Google Sans Flex's rounded terminals. Body and label roles carry long
  // reading text and small UI labels, where the default cut terminals stay
  // crisper; they keep ROND 0, the M3 Expressive brand and plain split.
  // Only ROND is set: with no wght entry the engine still takes the weight
  // from fontWeight, so a later copyWith(fontWeight: ...) keeps working.
  // Imported and system fonts get no axes.
  static final _roundedRoles = _headingRoles(
    _brandVariations(bundledFontFamily),
  );
  static final _plainRoles = _headingRoles(null);

  static TextTheme _expressiveTextTheme(String? family) =>
      family == bundledFontFamily ? _roundedRoles : _plainRoles;

  static TextTheme _headingRoles(List<FontVariation>? axes) {
    // Headings are bold and tight (about -0.02em); body and label roles keep
    // the M3 scale.
    TextStyle heading(double size, {double? height, double? tracking}) =>
        TextStyle(
          fontSize: size,
          height: height == null ? null : height / size,
          fontWeight: FontWeight.w700,
          letterSpacing: tracking ?? -0.02 * size,
          fontVariations: axes,
        );
    TextStyle title(FontWeight weight) =>
        TextStyle(fontWeight: weight, fontVariations: axes);
    final roles = TextTheme(
      displayLarge: heading(57),
      displayMedium: heading(45),
      displaySmall: heading(36),
      headlineLarge: heading(32),
      headlineMedium: heading(28),
      headlineSmall: heading(26, height: 32, tracking: -0.4),
      titleLarge: heading(20, height: 26, tracking: -0.2),
      titleMedium: title(FontWeight.w600),
      titleSmall: title(FontWeight.w600),
    );
    return roles;
  }

  // A component given its own text style takes nothing from the text theme,
  // so each style below names the family, and a title role its roundness.
  static List<FontVariation>? _brandVariations(String? family) =>
      family == bundledFontFamily
      ? const [FontVariation('ROND', brandRoundness)]
      : null;

  static AppBarTheme _appBarTheme(
    ColorScheme scheme,
    String? family, {
    bool isAmoled = false,
  }) => AppBarTheme(
    // The bar is flat: content scrolls under the page colour.
    elevation: 0,
    scrolledUnderElevation: 0,
    backgroundColor: isAmoled ? Colors.black : scheme.surface,
    foregroundColor: scheme.onSurface,
    surfaceTintColor: Colors.transparent,
    centerTitle: true,
    titleTextStyle: TextStyle(
      color: scheme.onSurface,
      fontSize: 22,
      fontWeight: FontWeight.w500,
      fontFamily: family,
      fontVariations: _brandVariations(family),
    ),
    systemOverlayStyle: SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: scheme.brightness == Brightness.dark
          ? Brightness.light
          : Brightness.dark,
      systemNavigationBarColor: isAmoled
          ? Colors.black
          : scheme.surfaceContainer,
      systemNavigationBarIconBrightness: scheme.brightness == Brightness.dark
          ? Brightness.light
          : Brightness.dark,
    ),
  );

  static CardThemeData _cardTheme(ColorScheme scheme) => CardThemeData(
    elevation: 0,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(radiusCard),
    ),
    color: scheme.surfaceContainerLow,
    surfaceTintColor: Colors.transparent,
  );

  static const _buttonPadding = EdgeInsets.symmetric(
    horizontal: 24,
    vertical: 12,
  );

  // Fields match the search field: a borderless pill on a single line (the
  // sheet radius is half a 56dp field), a rounded box when multi-line.
  static InputDecorationTheme _inputDecorationTheme(ColorScheme scheme) {
    final radius = BorderRadius.circular(radiusSheet);
    return InputDecorationTheme(
      filled: true,
      fillColor: scheme.surfaceContainerHigh,
      border: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: scheme.primary, width: 2),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: scheme.error, width: 1),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
    );
  }

  static ListTileThemeData _listTileTheme(ColorScheme scheme) =>
      ListTileThemeData(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusControl),
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      );

  // Caps modal sheet width on tablets/landscape (no effect on phones, whose
  // screens are narrower); Flutter centers the sheet when narrower than the
  // screen. The shape is set here so no call site has to repeat it: every
  // sheet inherits the token radius.
  static BottomSheetThemeData _bottomSheetTheme(ColorScheme scheme) =>
      BottomSheetThemeData(
        constraints: const BoxConstraints(maxWidth: 640),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(radiusSheet),
          ),
        ),
        backgroundColor: scheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
      );

  static DialogThemeData _dialogTheme(ColorScheme scheme) => DialogThemeData(
    elevation: 6,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(radiusSheet),
    ),
    backgroundColor: scheme.surfaceContainerHigh,
    surfaceTintColor: Colors.transparent,
  );

  // Navigation keeps its container tier on AMOLED too, so the bar stays apart
  // from the black page. The indicator is the scheme's selected container.
  static NavigationBarThemeData _navigationBarTheme(ColorScheme scheme) =>
      NavigationBarThemeData(
        elevation: 0,
        backgroundColor: scheme.surfaceContainer,
        indicatorColor: scheme.secondaryContainer,
        surfaceTintColor: Colors.transparent,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      );

  static SnackBarThemeData _snackBarTheme(ColorScheme scheme, String? family) =>
      SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusControl),
        ),
        backgroundColor: scheme.inverseSurface,
        contentTextStyle: TextStyle(
          color: scheme.onInverseSurface,
          fontFamily: family,
          fontSize: 15,
          height: 1.35,
          fontWeight: FontWeight.w600,
        ),
      );

  static ProgressIndicatorThemeData _progressIndicatorTheme(
    ColorScheme scheme,
  ) => ProgressIndicatorThemeData(
    color: scheme.primary,
    linearTrackColor: scheme.surfaceContainerHighest,
    circularTrackColor: scheme.surfaceContainerHighest,
  );

  static SliderThemeData _sliderTheme(ColorScheme scheme) => SliderThemeData(
    activeTrackColor: scheme.primary,
    inactiveTrackColor: scheme.secondaryContainer,
    thumbColor: scheme.primary,
  );

  static SwitchThemeData switchTheme(ColorScheme scheme) => SwitchThemeData(
    thumbColor: WidgetStateProperty.resolveWith((states) {
      if (states.contains(WidgetState.selected)) {
        return scheme.onPrimary;
      }
      return scheme.outline;
    }),
    trackColor: WidgetStateProperty.resolveWith((states) {
      if (states.contains(WidgetState.selected)) {
        return scheme.primary;
      }
      return scheme.surfaceContainerHighest;
    }),
    thumbIcon: WidgetStateProperty.resolveWith((states) {
      if (states.contains(WidgetState.selected)) {
        return Icon(Icons.check, color: scheme.primary);
      }
      return null;
    }),
  );

  // Menus take the M3 Expressive menu shape and lift, on the high tier,
  // apart from the page.
  static PopupMenuThemeData _popupMenuTheme(ColorScheme scheme) =>
      PopupMenuThemeData(
        color: scheme.surfaceContainerHigh,
        surfaceTintColor: Colors.transparent,
        elevation: 3,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusControl),
        ),
        menuPadding: const EdgeInsets.symmetric(vertical: 8),
      );

  // Anchored menus share the popup skin; items sit 4dp in from the edge with
  // rounded corners.
  static MenuThemeData _menuTheme(ColorScheme scheme) => MenuThemeData(
    style: MenuStyle(
      backgroundColor: WidgetStatePropertyAll(scheme.surfaceContainerHigh),
      surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
      elevation: const WidgetStatePropertyAll(3),
      padding: const WidgetStatePropertyAll(EdgeInsets.all(4)),
      shape: WidgetStatePropertyAll(
        RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusControl),
        ),
      ),
    ),
  );

  static final MenuButtonThemeData _menuButtonTheme = MenuButtonThemeData(
    style: MenuItemButton.styleFrom(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(radiusCover),
      ),
    ),
  );

  static TabBarThemeData _tabBarTheme(ColorScheme scheme, String? family) {
    // Keep selected and unselected font metrics and variable-font axes
    // identical so tab transitions interpolate only color instead of
    // re-rasterizing glyph atlases on every frame.
    final labelStyle = TextStyle(
      fontWeight: FontWeight.w600,
      fontFamily: family,
      fontVariations: _brandVariations(family),
    );
    return TabBarThemeData(
      indicatorSize: TabBarIndicatorSize.label,
      indicator: UnderlineTabIndicator(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
        borderSide: BorderSide(color: scheme.primary, width: 3),
      ),
      labelStyle: labelStyle,
      unselectedLabelStyle: labelStyle,
    );
  }

  // Chips are pills: a low fill at rest and the scheme's selected container
  // when chosen, as Material 3 filter chips.
  static ChipThemeData _chipTheme(ColorScheme scheme, String? family) =>
      ChipThemeData(
        shape: const StadiumBorder(),
        side: BorderSide.none,
        showCheckmark: false,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        color: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) {
            return scheme.onSurface.withValues(alpha: 0.05);
          }
          return states.contains(WidgetState.selected)
              ? scheme.secondaryContainer
              : scheme.surfaceContainerLow;
        }),
        labelStyle: TextStyle(
          fontFamily: family,
          fontFamilyFallback: _fontFallback(family),
          fontSize: 14,
          height: 20 / 14,
          fontWeight: FontWeight.w500,
          letterSpacing: 0.1,
          color: WidgetStateColor.resolveWith((states) {
            if (states.contains(WidgetState.disabled)) {
              return scheme.onSurface.withValues(alpha: 0.38);
            }
            return states.contains(WidgetState.selected)
                ? scheme.onSecondaryContainer
                : scheme.onSurfaceVariant;
          }),
        ),
      );

  static DividerThemeData _dividerTheme(ColorScheme scheme) =>
      DividerThemeData(color: scheme.outlineVariant, thickness: 1, space: 1);

  /// Lower the light surfaces together so cards still stand apart from the
  /// page. The tint follows the wallpaper or seed and leaves accents alone.
  static ColorScheme _softLightScheme(ColorScheme scheme) {
    final tint = scheme.onSurface.withValues(alpha: 0.05);
    Color soften(Color surface) => Color.alphaBlend(tint, surface);
    return scheme.copyWith(
      surface: soften(scheme.surface),
      surfaceBright: soften(scheme.surfaceBright),
      surfaceDim: soften(scheme.surfaceDim),
      surfaceContainerLowest: soften(scheme.surfaceContainerLowest),
      surfaceContainerLow: soften(scheme.surfaceContainerLow),
      surfaceContainer: soften(scheme.surfaceContainer),
      surfaceContainerHigh: soften(scheme.surfaceContainerHigh),
      surfaceContainerHighest: soften(scheme.surfaceContainerHighest),
    );
  }

  /// Apply AMOLED colors: a pure black page with a neutral container ladder.
  /// Runs after [refreshedScheme], so its black surfaces win.
  ///
  /// The tiers keep the M3 dark tone steps around the container (low -2,
  /// high +5, highest +10), anchored near tone 7 so the lowest raised tier,
  /// used by menus, still reads against black where shadows do not show.
  static ColorScheme _applyAmoledColors(ColorScheme scheme) {
    return scheme.copyWith(
      surface: Colors.black,
      onSurface: Colors.white,
      surfaceContainerLowest: Colors.black,
      surfaceContainerLow: const Color(0xFF111111),
      surfaceContainer: const Color(0xFF161616),
      surfaceContainerHigh: const Color(0xFF1F1F1F),
      surfaceContainerHighest: const Color(0xFF2A2A2A),
      inverseSurface: Colors.white,
      onInverseSurface: Colors.black,
    );
  }
}
