import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/interface_scale.dart';
import '../core/theme/cover_accent.dart';
import '../core/theme/noc_theme.dart';
import '../features/settings/settings_controller.dart';
import '../core/widgets/light_effects.dart';
import '../third_party/mornye/glass_messenger.dart';
import '../third_party/mornye/motion.dart';
import 'app_shell.dart';
import 'device_profile.dart';
import 'status_bar.dart';

/// Root navigator used for dialogs triggered outside a page context (such as
/// signed-session download verification).
final rootNavigatorKey = GlobalKey<NavigatorState>();

class NocTuneApp extends ConsumerWidget {
  const NocTuneApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final cover = settings.accentFromCover
        ? ref.watch(coverAccentProvider)
        : (light: null, dark: null);
    useSystemFont(settings.systemFont);
    MotionPace.speed = settings.animationSpeed;
    return MaterialApp(
      navigatorKey: rootNavigatorKey,
      title: 'NocTune',
      debugShowCheckedModeBanner: false,
      theme: buildNocTheme(
        Brightness.light,
        settings.accent,
        coverAccent: cover.light,
      ),
      darkTheme: buildNocTheme(
        Brightness.dark,
        settings.accent,
        coverAccent: cover.dark,
      ),
      themeMode: settings.themeMode,
      // Slow enough that the accent glides from one cover's colour to the next.
      themeAnimationDuration: const Duration(milliseconds: 450),
      themeAnimationCurve: Curves.easeInOut,
      // Lists bounce at their ends, as on an iPhone. Android's stretch draws a
      // list apart from its page, and the glass on it then goes dark.
      scrollBehavior: const MaterialScrollBehavior().copyWith(
        physics: const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        overscroll: false,
      ),
      builder: (context, child) => StatusBarVisibility(
        hidden: settings.hideStatusBar,
        child: InterfaceScale(
          scale: settings.interfaceScale,
          child: LightEffects(
            on: ref.watch(lightEffectsProvider),
            child: GlassMessenger(child: child!),
          ),
        ),
      ),
      home: const AppShell(),
    );
  }
}
