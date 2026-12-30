// From Mornye (lib/screens/onboarding/onboarding_look.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder's parent. Changed for NocTune:
// the app's own red comes first, and a choice is kept by the caller.

import 'package:flutter/material.dart';

import '../../../core/theme/app_look.dart' show WallpaperColors;
import '../material/material_look_theme.dart';
import 'onboarding_motion.dart';

/// A colour to pick. Without a [seed] it follows the wallpaper.
@immutable
class LookColor {
  const LookColor(this.seed, this.swatch);

  final Color? seed;

  /// How the swatch is painted, brighter than its seed.
  final Color swatch;
}

/// The colours and the brightness picked on the look step, as the real
/// schemes of the app. A new choice floods over the one before.
class OnboardingLook {
  OnboardingLook({
    required Color seed,
    required bool followsWallpaper,
    required ThemeMode mode,
    required WallpaperColors? wallpaper,
    required Brightness platform,
    required this.keep,
  }) : _wallpaper = wallpaper,
       _platform = platform,
       _mode = mode {
    colors = [
      if (wallpaper != null) LookColor(null, wallpaper.light['primary']!),
      ..._seeds.take(wallpaper == null ? 6 : 5),
    ];
    _index = followsWallpaper && wallpaper != null
        ? 0
        : colors.indexWhere(
            (color) => color.seed?.toARGB32() == seed.toARGB32(),
          );
    _ownSeed = seed;
    _scheme = _former = _schemeOf(_index);
  }

  static const _seeds = [
    LookColor(Color(0xFFBA1A1A), Color(0xFFFF5449)),
    LookColor(Color(0xFF6750A4), Color(0xFF8F74FF)),
    LookColor(Color(0xFF006874), Color(0xFF2FBFC4)),
    LookColor(Color(0xFF984061), Color(0xFFFF6F8F)),
    LookColor(Color(0xFFFFB02E), Color(0xFFFFB02E)),
    LookColor(Color(0xFF0061A4), Color(0xFF4D95FF)),
  ];

  /// Stores a choice. The seed is null for the wallpaper's colours, and the
  /// colour is null altogether when none was picked.
  final void Function(LookColor? color, ThemeMode mode) keep;

  final WallpaperColors? _wallpaper;
  late final List<LookColor> colors;

  /// The colour in use when none of [colors] is.
  late final Color _ownSeed;
  final _schemes = <(int, Brightness), ColorScheme>{};
  final _change = StageSpring(1, stiffness: 90, damping: 1);

  late int _index;
  ThemeMode _mode;
  Brightness _platform;
  late ColorScheme _scheme;
  late ColorScheme _former;
  (double, ColorScheme)? _mixed;

  int get index => _index;
  ThemeMode get mode => _mode;

  /// Where on the picture the last choice was touched.
  Offset from = Offset.zero;

  /// Whether a choice waits to be stored.
  bool isChanged = false;

  ColorScheme get scheme => _scheme;
  ColorScheme get former => _former;

  /// How far the new colour has flooded the screen, 0 to 1.
  double get change => _change.value;
  bool get isFlooding => _change.value < .995;

  /// The scheme on the way from the former one.
  ColorScheme get mixed {
    final t = (_change.value * 1.25).clamp(0.0, 1.0);
    if (t >= 1) return _scheme;
    final cached = _mixed;
    if (cached != null && cached.$1 == t) return cached.$2;
    final scheme = ColorScheme.lerp(_former, _scheme, t);
    _mixed = (t, scheme);
    return scheme;
  }

  ColorScheme _schemeOf(int index) {
    final brightness = switch (_mode) {
      ThemeMode.system => _platform,
      ThemeMode.light => Brightness.light,
      ThemeMode.dark => Brightness.dark,
    };
    return _schemes[(index, brightness)] ??= () {
      final color = index < 0 ? LookColor(_ownSeed, _ownSeed) : colors[index];
      final seed = color.seed;
      final wallpaper = _wallpaper;
      return MaterialLookTheme.refreshedScheme(
        seed == null && wallpaper != null
            ? MaterialLookTheme.wallpaperScheme(
                brightness,
                brightness == Brightness.dark
                    ? wallpaper.dark
                    : wallpaper.light,
              )
            : ColorScheme.fromSeed(
                seedColor: seed ?? _ownSeed,
                brightness: brightness,
              ),
      );
    }();
  }

  /// Changes the look. False when nothing changes on screen.
  bool choose({int? color, ThemeMode? mode, required Offset from}) {
    if ((color ?? _index) == _index && (mode ?? _mode) == _mode) return false;
    _index = color ?? _index;
    _mode = mode ?? _mode;
    isChanged = true;
    return _flood(from);
  }

  /// Follows the system when it turns light or dark.
  void followPlatform(Brightness brightness) {
    if (brightness == _platform) return;
    _platform = brightness;
    _flood(from);
  }

  bool _flood(Offset from) {
    final next = _schemeOf(_index);
    if (next == _scheme) return false;
    _former = _scheme;
    _scheme = next;
    _change
      ..jump(0)
      ..target = 1;
    this.from = from;
    return true;
  }

  void step(double seconds) => _change.step(seconds);

  void store() {
    if (!isChanged) return;
    isChanged = false;
    keep(_index < 0 ? null : colors[_index], _mode);
  }
}

/// The parts of a scheme that shapes on a coloured page use.
extension StageTones on ColorScheme {
  Color get page => primaryContainer;
  Color get onPage => onPrimaryContainer;
  Color get pageShape => Color.lerp(primaryContainer, primary, .16)!;
  Color get quietShape => Color.lerp(primaryContainer, tertiary, .3)!;
  Color get accentShape => tertiaryFixedDim;
}
