import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../app/device_profile.dart';
import '../kept_options.dart';

/// The two designs the app can wear.
enum AppLook { glass, material }

const lookOption = KeptOption('theme_style', 'glass');

/// A new install opens in the Material look; one that is updated keeps the
/// glass it has always had. Written down, so a backup carries it.
Future<void> settleFirstLook(SharedPreferences preferences) async {
  if (preferences.containsKey(lookOption.key)) return;
  final look = preferences.getKeys().isEmpty ? AppLook.material : AppLook.glass;
  await preferences.setString(lookOption.key, look.name);
}

/// The choices of the Material look.
const wallpaperColorsOption = KeptOption('use_dynamic_color', true);
const seedColorOption = KeptOption('seed_color', 0xFFBA1A1A);
const pureBlackOption = KeptOption('use_amoled', false);
const softLightOption = KeptOption('soft_light_background', false);

final appLookOptions = [
  lookOption.key,
  wallpaperColorsOption.key,
  seedColorOption.key,
  pureBlackOption.key,
  softLightOption.key,
];

/// What the Material look is made of, or null in the glass look.
final materialLookProvider = Provider((ref) {
  final kept = ref.watch(keptOptionsProvider);
  if (kept.named(lookOption, AppLook.values) != AppLook.material) return null;
  return (
    wallpaper: kept.of(wallpaperColorsOption),
    seed: Color(kept.of(seedColorOption)),
    pureBlack: kept.of(pureBlackOption),
    softLight: kept.of(softLightOption),
  );
});

/// The colours Android takes from the wallpaper, by role.
typedef WallpaperColors = ({Map<String, Color> light, Map<String, Color> dark});

/// Null where the device has none: before Android 14, or not on Android.
Future<WallpaperColors?> readWallpaperColors() async {
  try {
    final found = await deviceProfileChannel
        .invokeMapMethod<String, Map<Object?, Object?>>('wallpaperColors');
    Map<String, Color> roles(String brightness) => {
      for (final MapEntry(:key, :value)
          in (found?[brightness] ?? const {}).entries)
        '$key': Color(value! as int),
    };
    final colors = (light: roles('light'), dark: roles('dark'));
    return colors.light.containsKey('primary') &&
            colors.dark.containsKey('primary')
        ? colors
        : null;
  } on PlatformException {
    return null;
  } on MissingPluginException {
    return null;
  }
}

class WallpaperColorsController extends Notifier<WallpaperColors?> {
  WallpaperColorsController([this._atStart]);

  final WallpaperColors? _atStart;

  @override
  WallpaperColors? build() => _atStart;

  /// The wallpaper may have been changed while the app was away.
  Future<void> refresh() async {
    final found = await readWallpaperColors();
    if (!ref.mounted || '$found' == '$state') return;
    state = found;
  }
}

final wallpaperColorsProvider =
    NotifierProvider<WallpaperColorsController, WallpaperColors?>(
      WallpaperColorsController.new,
    );

/// Marks a theme as the Material look's.
class MaterialLook extends ThemeExtension<MaterialLook> {
  const MaterialLook();

  @override
  MaterialLook copyWith() => this;

  @override
  MaterialLook lerp(MaterialLook? other, double t) => this;
}

extension AppLookContext on BuildContext {
  /// Whether this part of the app wears the Material look.
  bool get isMaterialLook => Theme.of(this).extension<MaterialLook>() != null;
}
