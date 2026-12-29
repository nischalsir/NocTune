import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/theme/noc_palette.dart';
import '../../third_party/mornye/home_layout.dart';

/// The tab the app opens on.
enum StartupTab {
  home('Home'),
  library('Library'),
  search('Search');

  const StartupTab(this.label);

  final String label;
}

/// How often the app looks through the device's music by itself.
enum AutoScan {
  off('Off', null),
  everyOpen('Every app open', Duration.zero),
  daily('Daily', Duration(days: 1)),
  weekly('Weekly', Duration(days: 7));

  const AutoScan(this.label, this.interval);

  final String label;

  /// The time that has to pass between two scans; null for none at all.
  final Duration? interval;

  /// Whether a scan is due at [now], when the last one was at [last].
  bool isDue(DateTime? last, DateTime now) {
    final interval = this.interval;
    if (interval == null) return false;
    // A clock set back would otherwise put it off for as long.
    return last == null ||
        now.isBefore(last) ||
        now.difference(last) >= interval;
  }
}

@immutable
class AppSettings {
  const AppSettings({
    required this.themeMode,
    required this.accent,
    required this.accentFromCover,
    this.lyricsScale = 1,
    this.foldNavigationOnScroll = true,
    this.waveSeekBar = false,
    this.fullScreenCover = false,
    this.autoHideLyricsControls = true,
    this.keepScreenOnLyrics = true,
    this.navigationGlassClarity = defaultGlassClarity,
    this.lightEffects,
    this.interfaceScale = 1,
    this.animationSpeed = 1,
    this.systemFont = false,
    this.homeLayout = const HomeLayout(),
    this.hideStatusBar = false,
    this.stopWhenCleared = false,
    this.recordListening = true,
    this.showRepoTab = true,
    this.checkForUpdates = true,
    this.startupTab = StartupTab.home,
    this.autoScan = AutoScan.everyOpen,
  });

  final ThemeMode themeMode;

  /// The accent used when no cover colour applies.
  final NocAccent accent;

  /// Whether the accent follows the cover art of the track that is playing.
  final bool accentFromCover;

  /// Multiplier applied to the lyrics text size.
  final double lyricsScale;

  /// Whether the navigation bar folds away while a page is scrolled down.
  final bool foldNavigationOnScroll;

  /// Whether the player's seek bar is the animated wave rather than the
  /// plain bar.
  final bool waveSeekBar;

  /// Whether the player shows the cover over the whole width of the screen
  /// rather than as a card.
  final bool fullScreenCover;

  /// The player's controls fade away while lyrics are read untouched.
  final bool autoHideLyricsControls;

  /// The screen doesn't time out while lyrics are open.
  final bool keepScreenOnLyrics;

  /// How clear the navigation bar's glass is, from 0.25 (frosted: what is
  /// behind it is a soft blur) to 1 (clear: it shows through).
  final double navigationGlassClarity;

  /// Lighter effects as the user chose them; null follows the device.
  final bool? lightEffects;

  /// How large everything is, as a factor of its designed size.
  final double interfaceScale;

  /// How fast the app's own motion plays, as a factor of its designed speed.
  final double animationSpeed;

  /// Whether text is in the device's typeface rather than the app's.
  final bool systemFont;

  /// Which sections Home shows, and in what order.
  final HomeLayout homeLayout;

  /// Whether the system's status bar is out of sight until a swipe down.
  final bool hideStatusBar;

  /// Whether swiping the app out of the recent apps ends the music too.
  final bool stopWhenCleared;

  /// Whether plays and listening time are kept, which the statistics and
  /// Home's suggestions are made from.
  final bool recordListening;

  /// Whether the navigation bar has the extension Repo.
  final bool showRepoTab;

  /// Whether the app looks for a newer release when it opens.
  final bool checkForUpdates;

  final StartupTab startupTab;
  final AutoScan autoScan;

  /// Frosted enough that list text behind the bar doesn't compete with its
  /// labels, clear enough to still read as glass.
  static const defaultGlassClarity = 0.55;
  static const minGlassClarity = 0.25;
  static const minInterfaceScale = 0.8;
  static const maxInterfaceScale = 1.3;
  static const minAnimationSpeed = 0.5;
  static const maxAnimationSpeed = 2.0;

  AppSettings copyWith({
    ThemeMode? themeMode,
    NocAccent? accent,
    bool? accentFromCover,
    double? lyricsScale,
    bool? foldNavigationOnScroll,
    bool? waveSeekBar,
    bool? fullScreenCover,
    bool? autoHideLyricsControls,
    bool? keepScreenOnLyrics,
    double? navigationGlassClarity,
    bool? lightEffects,
    double? interfaceScale,
    double? animationSpeed,
    bool? systemFont,
    HomeLayout? homeLayout,
    bool? hideStatusBar,
    bool? stopWhenCleared,
    bool? recordListening,
    bool? showRepoTab,
    bool? checkForUpdates,
    StartupTab? startupTab,
    AutoScan? autoScan,
  }) => AppSettings(
    themeMode: themeMode ?? this.themeMode,
    accent: accent ?? this.accent,
    accentFromCover: accentFromCover ?? this.accentFromCover,
    lyricsScale: lyricsScale ?? this.lyricsScale,
    foldNavigationOnScroll:
        foldNavigationOnScroll ?? this.foldNavigationOnScroll,
    waveSeekBar: waveSeekBar ?? this.waveSeekBar,
    fullScreenCover: fullScreenCover ?? this.fullScreenCover,
    autoHideLyricsControls:
        autoHideLyricsControls ?? this.autoHideLyricsControls,
    keepScreenOnLyrics: keepScreenOnLyrics ?? this.keepScreenOnLyrics,
    navigationGlassClarity:
        navigationGlassClarity ?? this.navigationGlassClarity,
    lightEffects: lightEffects ?? this.lightEffects,
    interfaceScale: interfaceScale ?? this.interfaceScale,
    animationSpeed: animationSpeed ?? this.animationSpeed,
    systemFont: systemFont ?? this.systemFont,
    homeLayout: homeLayout ?? this.homeLayout,
    hideStatusBar: hideStatusBar ?? this.hideStatusBar,
    stopWhenCleared: stopWhenCleared ?? this.stopWhenCleared,
    recordListening: recordListening ?? this.recordListening,
    showRepoTab: showRepoTab ?? this.showRepoTab,
    checkForUpdates: checkForUpdates ?? this.checkForUpdates,
    startupTab: startupTab ?? this.startupTab,
    autoScan: autoScan ?? this.autoScan,
  );
}

/// User preferences, persisted on the device.
class SettingsController extends Notifier<AppSettings> {
  static const _themeKey = 'theme_mode';
  static const _accentKey = 'accent';
  static const _coverAccentKey = 'accent_from_cover';
  static const _lyricsScaleKey = 'lyrics_scale';
  static const _foldNavigationKey = 'fold_navigation_on_scroll';
  static const _waveSeekBarKey = 'wave_seek_bar';
  static const _fullScreenCoverKey = 'full_screen_cover';
  static const _autoHideLyricsControlsKey = 'auto_hide_lyrics_controls';
  static const _keepScreenOnLyricsKey = 'keep_screen_on_lyrics';
  static const _glassClarityKey = 'navigation_glass_clarity';
  static const _lightEffectsKey = 'light_effects';
  static const _interfaceScaleKey = 'interface_scale';
  static const _animationSpeedKey = 'animation_speed';
  static const _systemFontKey = 'system_font';
  static const _homeLayoutKey = 'home_layout';
  static const _hideStatusBarKey = 'hide_status_bar';
  static const _showRepoTabKey = 'show_repo_tab';
  static const _checkForUpdatesKey = 'check_for_updates';
  static const _startupTabKey = 'startup_tab';
  static const _autoScanKey = 'auto_scan';

  /// Read by the player's service, which runs without the app's providers.
  static const stopWhenClearedKey = 'stop_when_cleared';
  static const recordListeningKey = 'record_listening';

  /// Every setting kept here, for the backup.
  static const keys = [
    _themeKey,
    _accentKey,
    _coverAccentKey,
    _lyricsScaleKey,
    _foldNavigationKey,
    _waveSeekBarKey,
    _fullScreenCoverKey,
    _autoHideLyricsControlsKey,
    _keepScreenOnLyricsKey,
    _glassClarityKey,
    _lightEffectsKey,
    _interfaceScaleKey,
    _animationSpeedKey,
    _systemFontKey,
    _homeLayoutKey,
    _hideStatusBarKey,
    _showRepoTabKey,
    _checkForUpdatesKey,
    _startupTabKey,
    _autoScanKey,
    stopWhenClearedKey,
    recordListeningKey,
  ];

  /// Smallest and largest lyrics text multipliers offered.
  static const minLyricsScale = 0.7;
  static const maxLyricsScale = 1.5;

  @override
  AppSettings build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    return AppSettings(
      // Dark is the default: it is the look the app is designed around.
      themeMode:
          ThemeMode.values.asNameMap()[prefs.getString(_themeKey)] ??
          ThemeMode.dark,
      accent:
          NocAccent.values.asNameMap()[prefs.getString(_accentKey)] ??
          NocAccent.red,
      accentFromCover: prefs.getBool(_coverAccentKey) ?? true,
      lyricsScale: (prefs.getDouble(_lyricsScaleKey) ?? 1)
          .clamp(minLyricsScale, maxLyricsScale)
          .toDouble(),
      foldNavigationOnScroll: prefs.getBool(_foldNavigationKey) ?? true,
      waveSeekBar: prefs.getBool(_waveSeekBarKey) ?? false,
      fullScreenCover: prefs.getBool(_fullScreenCoverKey) ?? false,
      autoHideLyricsControls: prefs.getBool(_autoHideLyricsControlsKey) ?? true,
      keepScreenOnLyrics: prefs.getBool(_keepScreenOnLyricsKey) ?? true,
      navigationGlassClarity:
          (prefs.getDouble(_glassClarityKey) ?? AppSettings.defaultGlassClarity)
              .clamp(AppSettings.minGlassClarity, 1.0)
              .toDouble(),
      lightEffects: prefs.getBool(_lightEffectsKey),
      interfaceScale: (prefs.getDouble(_interfaceScaleKey) ?? 1)
          .clamp(AppSettings.minInterfaceScale, AppSettings.maxInterfaceScale)
          .toDouble(),
      animationSpeed: (prefs.getDouble(_animationSpeedKey) ?? 1)
          .clamp(AppSettings.minAnimationSpeed, AppSettings.maxAnimationSpeed)
          .toDouble(),
      systemFont: prefs.getBool(_systemFontKey) ?? false,
      homeLayout: _readHomeLayout(prefs.getString(_homeLayoutKey)),
      hideStatusBar: prefs.getBool(_hideStatusBarKey) ?? false,
      stopWhenCleared: prefs.getBool(stopWhenClearedKey) ?? false,
      recordListening: prefs.getBool(recordListeningKey) ?? true,
      showRepoTab: prefs.getBool(_showRepoTabKey) ?? true,
      checkForUpdates: prefs.getBool(_checkForUpdatesKey) ?? true,
      startupTab:
          StartupTab.values.asNameMap()[prefs.getString(_startupTabKey)] ??
          StartupTab.home,
      autoScan:
          AutoScan.values.asNameMap()[prefs.getString(_autoScanKey)] ??
          AutoScan.everyOpen,
    );
  }

  static HomeLayout _readHomeLayout(String? saved) {
    if (saved == null) return const HomeLayout();
    try {
      return HomeLayout.fromJson(jsonDecode(saved));
    } on FormatException {
      return const HomeLayout();
    }
  }

  void setHomeLayout(HomeLayout layout) {
    ref
        .read(sharedPreferencesProvider)
        .setString(_homeLayoutKey, jsonEncode(layout));
    state = state.copyWith(homeLayout: layout);
  }

  void setLightEffects(bool enabled) {
    ref.read(sharedPreferencesProvider).setBool(_lightEffectsKey, enabled);
    state = state.copyWith(lightEffects: enabled);
  }

  void setInterfaceScale(double value) {
    final scale = value
        .clamp(AppSettings.minInterfaceScale, AppSettings.maxInterfaceScale)
        .toDouble();
    ref.read(sharedPreferencesProvider).setDouble(_interfaceScaleKey, scale);
    state = state.copyWith(interfaceScale: scale);
  }

  void setAnimationSpeed(double value) {
    final speed = value
        .clamp(AppSettings.minAnimationSpeed, AppSettings.maxAnimationSpeed)
        .toDouble();
    ref.read(sharedPreferencesProvider).setDouble(_animationSpeedKey, speed);
    state = state.copyWith(animationSpeed: speed);
  }

  void setSystemFont(bool enabled) {
    ref.read(sharedPreferencesProvider).setBool(_systemFontKey, enabled);
    state = state.copyWith(systemFont: enabled);
  }

  void setThemeMode(ThemeMode mode) {
    ref.read(sharedPreferencesProvider).setString(_themeKey, mode.name);
    state = state.copyWith(themeMode: mode);
  }

  void setAccent(NocAccent accent) {
    ref.read(sharedPreferencesProvider).setString(_accentKey, accent.name);
    state = state.copyWith(accent: accent);
  }

  /// Sets the lyrics text multiplier, kept within the limits.
  void setLyricsScale(double value) {
    final scale = value.clamp(minLyricsScale, maxLyricsScale).toDouble();
    ref.read(sharedPreferencesProvider).setDouble(_lyricsScaleKey, scale);
    state = state.copyWith(lyricsScale: scale);
  }

  void setNavigationGlassClarity(double value) {
    final clarity = value.clamp(AppSettings.minGlassClarity, 1.0).toDouble();
    ref.read(sharedPreferencesProvider).setDouble(_glassClarityKey, clarity);
    state = state.copyWith(navigationGlassClarity: clarity);
  }

  void setWaveSeekBar(bool enabled) {
    ref.read(sharedPreferencesProvider).setBool(_waveSeekBarKey, enabled);
    state = state.copyWith(waveSeekBar: enabled);
  }

  void setFullScreenCover(bool enabled) {
    ref.read(sharedPreferencesProvider).setBool(_fullScreenCoverKey, enabled);
    state = state.copyWith(fullScreenCover: enabled);
  }

  void setAutoHideLyricsControls(bool enabled) {
    ref
        .read(sharedPreferencesProvider)
        .setBool(_autoHideLyricsControlsKey, enabled);
    state = state.copyWith(autoHideLyricsControls: enabled);
  }

  void setKeepScreenOnLyrics(bool enabled) {
    ref
        .read(sharedPreferencesProvider)
        .setBool(_keepScreenOnLyricsKey, enabled);
    state = state.copyWith(keepScreenOnLyrics: enabled);
  }

  void setFoldNavigationOnScroll(bool enabled) {
    ref.read(sharedPreferencesProvider).setBool(_foldNavigationKey, enabled);
    state = state.copyWith(foldNavigationOnScroll: enabled);
  }

  void setAccentFromCover(bool enabled) {
    ref.read(sharedPreferencesProvider).setBool(_coverAccentKey, enabled);
    state = state.copyWith(accentFromCover: enabled);
  }

  void setHideStatusBar(bool enabled) {
    ref.read(sharedPreferencesProvider).setBool(_hideStatusBarKey, enabled);
    state = state.copyWith(hideStatusBar: enabled);
  }

  void setStopWhenCleared(bool enabled) {
    ref.read(sharedPreferencesProvider).setBool(stopWhenClearedKey, enabled);
    state = state.copyWith(stopWhenCleared: enabled);
  }

  void setRecordListening(bool enabled) {
    ref.read(sharedPreferencesProvider).setBool(recordListeningKey, enabled);
    state = state.copyWith(recordListening: enabled);
  }

  void setShowRepoTab(bool enabled) {
    ref.read(sharedPreferencesProvider).setBool(_showRepoTabKey, enabled);
    state = state.copyWith(showRepoTab: enabled);
  }

  void setCheckForUpdates(bool enabled) {
    ref.read(sharedPreferencesProvider).setBool(_checkForUpdatesKey, enabled);
    state = state.copyWith(checkForUpdates: enabled);
  }

  void setStartupTab(StartupTab tab) {
    ref.read(sharedPreferencesProvider).setString(_startupTabKey, tab.name);
    state = state.copyWith(startupTab: tab);
  }

  void setAutoScan(AutoScan autoScan) {
    ref.read(sharedPreferencesProvider).setString(_autoScanKey, autoScan.name);
    state = state.copyWith(autoScan: autoScan);
  }
}

final settingsProvider = NotifierProvider<SettingsController, AppSettings>(
  SettingsController.new,
);
