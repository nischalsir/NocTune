import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/interface_scale.dart';
import '../core/kept_options.dart';
import '../core/language.dart';
import '../core/theme/app_look.dart';
import '../core/theme/cover_accent.dart';
import '../core/theme/noc_palette.dart';
import '../core/theme/noc_theme.dart';
import '../core/theme/theme_glide.dart';
import '../core/tr.dart';
import '../features/settings/settings_controller.dart';
import '../features/startup/first_run_page.dart';
import '../core/widgets/light_effects.dart';
import '../third_party/mornye/material/theme_reveal.dart';
import '../third_party/mornye/app_icon/app_icon_provider.dart';
import '../third_party/mornye/app_icon/app_icon_variant.dart';
import '../third_party/mornye/frame_boost.dart';
import '../third_party/mornye/glass_messenger.dart';
import '../third_party/mornye/material/material_look_theme.dart';
import '../third_party/mornye/motion.dart';
import '../third_party/mornye/opening/app_opening.dart';
import 'app_shell.dart';
import 'device_profile.dart';
import 'providers.dart';
import 'status_bar.dart';

/// Root navigator used for dialogs triggered outside a page context (such as
/// signed-session download verification).
final rootNavigatorKey = GlobalKey<NavigatorState>();

/// Done once the system's splash screen no longer hides the app, for
/// [AppOpening] to go on from it. `main` sets it; without it the app is there
/// at once.
final openingShownProvider = Provider<Future<void>?>((ref) => null);

/// The icon in whose colours the system started the app this time.
final openingIconProvider = Provider<AppIconVariant>(
  (ref) => AppIconVariant.fromId(
    ref.read(sharedPreferencesProvider).getString(openingIconKey),
  ),
);

class NocTuneApp extends ConsumerWidget {
  const NocTuneApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final cover = settings.accentFromCover
        ? ref.watch(coverAccentProvider)
        : (light: null, dark: null);
    appLanguage = resolveLanguage(
      ref.watch(keptOptionsProvider.select((kept) => kept.of(languageOption))),
    );
    useSystemFont(settings.systemFont);
    final material = ref.watch(materialLookProvider);
    final wallpaper = material?.wallpaper ?? false
        ? ref.watch(wallpaperColorsProvider)
        : null;
    ThemeData theme(Brightness brightness, Color? cover) => material == null
        ? appNocTheme(brightness, settings.accent, coverAccent: cover)
        : MaterialLookTheme.build(
            brightness,
            wallpaper: brightness == Brightness.dark
                ? wallpaper?.dark
                : wallpaper?.light,
            seed: material.seed,
            pureBlack: material.pureBlack,
            softLight: material.softLight,
            fontFamily:
                customFontFamily ??
                (settings.systemFont
                    ? null
                    : MaterialLookTheme.bundledFontFamily),
          );
    MotionPace.speed = settings.animationSpeed;
    setFrameBoostWanted(settings.performanceMode);
    return MaterialApp(
      navigatorKey: rootNavigatorKey,
      title: 'NocTune',
      debugShowCheckedModeBanner: false,
      locale: Locale(appLanguage),
      supportedLocales: [for (final code in appLanguages.keys) Locale(code)],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: theme(Brightness.light, cover.light),
      darkTheme: theme(Brightness.dark, cover.dark),
      themeMode: settings.themeMode,
      // [ThemeGlide] has the accent glide from one cover's colour to the next.
      themeAnimationStyle: AnimationStyle.noAnimation,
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
        child: ThemeGlide(
          child: InterfaceScale(
            scale: settings.interfaceScale,
            child: LightEffects(
              on: ref.watch(lightEffectsProvider),
              child: Builder(
                builder: (context) => AppOpening(
                  shown: ref.watch(openingShownProvider),
                  onHome: settings.startupTab == StartupTab.home,
                  quiet:
                      ref.watch(lightEffectsProvider) ||
                      ref.read(firstRunProvider),
                  page: context.noc.background,
                  icon: ref.watch(openingIconProvider),
                  scale: settings.interfaceScale,
                  child: ThemeReveal(
                    child: GlassMessenger(
                      child: FrameBoostScrolls(
                        child: _InLanguage(
                          language: appLanguage,
                          child: child!,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
      home: const _Home(),
    );
  }
}

/// The app, or the pages it opens with the very first time.
class _Home extends ConsumerWidget {
  const _Home();

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      ref.watch(firstRunProvider) ? const FirstRunPage() : const AppShell();
}

/// Builds everything below again in another [language], open pages included.
class _InLanguage extends StatefulWidget {
  const _InLanguage({required this.language, required this.child});

  final String language;
  final Widget child;

  @override
  State<_InLanguage> createState() => _InLanguageState();
}

class _InLanguageState extends State<_InLanguage> {
  @override
  void didUpdateWidget(_InLanguage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.language == widget.language) return;
    void rebuild(Element element) {
      element
        ..markNeedsBuild()
        ..visitChildren(rebuild);
    }

    context.visitChildElements(rebuild);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
