// From Mornye (lib/providers/app_icon_provider.dart and
// lib/services/app_icon_service.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder's parent. Changed for NocTune:
// no holiday icon, and the settings come from NocTune's store.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../features/settings/settings_controller.dart';
import 'app_icon_variant.dart';

const _iconKey = 'app_icon';
const _matchColorKey = 'app_icon_match_color';

/// The icon in whose colours the system starts the app the next time, for
/// the first frame to go on in.
const openingIconKey = 'opening_icon';

/// What the system says about the launcher icon.
@immutable
class AppIconPlatformState {
  const AppIconPlatformState({
    required this.supported,
    required this.icon,
    this.opening = AppIconVariant.brand,
  });

  static const unsupported = AppIconPlatformState(
    supported: false,
    icon: AppIconVariant.brand,
  );

  final bool supported;
  final AppIconVariant icon;

  /// The icon whose colours the system shows while the app starts next time.
  final AppIconVariant opening;

  static AppIconPlatformState fromMap(Object? value) {
    if (value is! Map) return unsupported;
    return AppIconPlatformState(
      supported: value['supported'] == true,
      icon: AppIconVariant.fromId(value['icon'] as String?),
      opening: AppIconVariant.fromId(value['opening'] as String?),
    );
  }
}

/// The launcher icon through `noctune/app_icon`: activity aliases on Android.
class AppIconService {
  AppIconService() {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'taskRemovalAhead') _taskRemovalAheadAt = _now();
    });
  }

  static const _channel = MethodChannel('noctune/app_icon');

  Future<AppIconPlatformState> state() => _call('state');

  Future<AppIconPlatformState> choose(AppIconVariant icon) =>
      _call('choose', icon.id);

  Future<AppIconPlatformState> _call(String method, [Object? argument]) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return AppIconPlatformState.unsupported;
    }
    try {
      return AppIconPlatformState.fromMap(
        await _channel.invokeMethod<Object?>(method, argument),
      );
    } on MissingPluginException {
      return AppIconPlatformState.unsupported;
    } on PlatformException catch (error) {
      debugPrint('App icon $method failed: ${error.message}');
      return AppIconPlatformState.unsupported;
    }
  }

  // Android removes the task started from the old launcher entry; the
  // playback service then hears of a task removal the person did not make.
  static DateTime? _taskRemovalAheadAt;
  static const _taskRemovalWindow = Duration(seconds: 10);

  static DateTime _now() => DateTime.now();

  /// Whether a task removal now comes from an icon switch, not from the
  /// recent apps.
  static bool taskRemovalFromIconChange() {
    final at = _taskRemovalAheadAt;
    return at != null && _now().difference(at) < _taskRemovalWindow;
  }
}

/// The launcher icon choice. It stays on this device: it is left out of
/// backups.
@immutable
class AppIconSettings {
  const AppIconSettings({
    this.icon = AppIconVariant.brand,
    this.matchAppColor = false,
  });

  final AppIconVariant icon;

  /// The icon follows the app's accent instead of a picked one.
  final bool matchAppColor;
}

final appIconServiceProvider = Provider<AppIconService>(
  (ref) => AppIconService(),
);

/// Whether this device can change its icon: Android 8 and up.
final appIconSupportedProvider = FutureProvider<bool>(
  (ref) async => (await ref.read(appIconServiceProvider).state()).supported,
);

final appIconProvider = NotifierProvider<AppIconNotifier, AppIconSettings>(
  AppIconNotifier.new,
);

class AppIconNotifier extends Notifier<AppIconSettings> {
  @override
  AppIconSettings build() {
    ref.listen(settingsProvider.select((s) => s.accent), (_, _) => _follow());
    final prefs = ref.read(sharedPreferencesProvider);
    unawaited(Future(_restore));
    return AppIconSettings(
      icon: AppIconVariant.fromId(prefs.getString(_iconKey)),
      matchAppColor: prefs.getBool(_matchColorKey) ?? false,
    );
  }

  /// Asks again for a stored choice the platform lost (a switch cut short).
  Future<void> _restore() async {
    if (!ref.mounted) return;
    final platform = await ref.read(appIconServiceProvider).state();
    if (!ref.mounted) return;
    if (platform.supported && platform.icon != state.icon) {
      await _apply(state.icon);
    } else {
      await _keepOpening(platform);
    }
  }

  Future<void> _apply(AppIconVariant icon) async =>
      _keepOpening(await ref.read(appIconServiceProvider).choose(icon));

  Future<void> _keepOpening(AppIconPlatformState platform) async {
    if (!ref.mounted) return;
    final prefs = ref.read(sharedPreferencesProvider);
    if (prefs.getString(openingIconKey) != platform.opening.id) {
      await prefs.setString(openingIconKey, platform.opening.id);
    }
  }

  void _follow() {
    if (!state.matchAppColor) return;
    _set(
      AppIconVariant.forAccent(ref.read(settingsProvider).accent),
      matches: true,
    );
  }

  void _set(AppIconVariant icon, {required bool matches}) {
    final changed = icon != state.icon;
    state = AppIconSettings(icon: icon, matchAppColor: matches);
    ref.read(sharedPreferencesProvider)
      ..setString(_iconKey, icon.id)
      ..setBool(_matchColorKey, matches);
    if (changed) unawaited(_apply(icon));
  }

  /// Picks [icon] and stops following the app's accent.
  void choose(AppIconVariant icon) => _set(icon, matches: false);

  void setMatchAppColor(bool value) {
    _set(state.icon, matches: value);
    _follow();
  }
}
