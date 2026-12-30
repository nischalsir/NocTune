import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../app/providers.dart';
import '../../core/theme/noc_palette.dart';
import '../../core/tr.dart';
import '../../third_party/mornye/home_layout.dart';
import '../../third_party/mornye/lock_player/lock_player_look.dart';
import '../../third_party/mornye/outside/outside_look.dart';

/// The tab the app opens on.
enum StartupTab {
  home('Home'),
  library('Library'),
  search('Search');

  const StartupTab(this._label);

  final String _label;
  String get label => tr(_label);
}

/// How often the app looks through the device's music by itself.
enum AutoScan {
  off('Off', null),
  everyOpen('Every app open', Duration.zero),
  daily('Daily', Duration(days: 1)),
  weekly('Weekly', Duration(days: 7));

  const AutoScan(this._label, this.interval);

  final String _label;
  String get label => tr(_label);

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

/// How far up the full screen cover the blur reaches: [reach] times the
/// usual way.
enum CoverFade {
  short('Short', 0.65),
  medium('Medium', 1),
  long('Long', 1.4);

  const CoverFade(this.label, this.reach);

  final String label;
  final double reach;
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
    this.coverSize = 1,
    this.coverFade = CoverFade.medium,
    this.wholeCover = true,
    this.movingBackground = false,
    this.confirmLoudVolume = false,
    this.loudVolumeLevel = 80,
    this.autoHideLyricsControls = true,
    this.keepScreenOnLyrics = true,
    this.navigationGlassClarity = defaultGlassClarity,
    this.fullLiquidGlass = true,
    this.glassOutlines = true,
    this.forceBlur = false,
    this.performanceMode = true,
    this.lightEffects,
    this.heroAnimations = true,
    this.interfaceScale = 1,
    this.animationSpeed = 1,
    this.systemFont = false,
    this.customFont = '',
    this.customFontName = '',
    this.homeLayout = const HomeLayout(),
    this.hideStatusBar = false,
    this.stopWhenCleared = false,
    this.recordListening = true,
    this.showRepoTab = true,
    this.checkForUpdates = true,
    this.autoUpdateExtensions = true,
    this.saveDownloadHistory = true,
    this.previewUpdates = false,
    this.detailedLogging = false,
    this.outsideLook = const OutsideLook(),
    this.lockPlayer = const LockPlayerLook(),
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

  /// How large the cover card is in the player, as a part of its full size.
  final double coverSize;

  /// How far up the full screen cover the blur reaches.
  final CoverFade coverFade;

  /// Whether the full screen cover keeps its sides, and so ends higher up.
  final bool wholeCover;

  /// Whether the cover's colours drift behind the player.
  final bool movingBackground;

  /// Whether the volume bar asks before it goes over [loudVolumeLevel].
  final bool confirmLoudVolume;

  /// In percent, one of [loudVolumeLevels].
  final int loudVolumeLevel;

  /// The player's controls fade away while lyrics are read untouched.
  final bool autoHideLyricsControls;

  /// The screen doesn't time out while lyrics are open.
  final bool keepScreenOnLyrics;

  /// How clear the glass is, from 0 (tinted: it hides what is behind it) to 1
  /// (clear: it shows through).
  final double navigationGlassClarity;

  /// Whether the navigation bar and the mini-player bend what is behind them,
  /// rather than only blur it.
  final bool fullLiquidGlass;

  /// Whether glass has its bright edges.
  final bool glassOutlines;

  /// Whether glass shows on every device, and where the system asks for more
  /// contrast.
  final bool forceBlur;

  /// Asks the phone for more speed while something moves.
  final bool performanceMode;

  /// Lighter effects as the user chose them; null follows the device.
  final bool? lightEffects;

  /// Whether covers fly from one page to the next.
  final bool heroAnimations;

  /// How large everything is, as a factor of its designed size.
  final double interfaceScale;

  /// How fast the app's own motion plays, as a factor of its designed speed.
  final double animationSpeed;

  /// Whether text is in the device's typeface rather than the app's.
  final bool systemFont;

  /// The font file chosen for the app's text (`CustomFont`), and its name.
  /// Empty for none.
  final String customFont;
  final String customFontName;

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

  /// Whether newer versions of the extensions install by themselves.
  final bool autoUpdateExtensions;

  /// Whether finished downloads stay listed after the app closes.
  final bool saveDownloadHistory;

  /// Whether releases marked as a preview are offered too.
  final bool previewUpdates;

  /// Whether the logs also keep what the app does step by step.
  final bool detailedLogging;

  /// How notifications and widgets look, and which notices are sent.
  final OutsideLook outsideLook;

  /// The player over the phone's lock screen.
  final LockPlayerLook lockPlayer;

  final StartupTab startupTab;
  final AutoScan autoScan;

  /// Frosted enough that list text behind the bar doesn't compete with its
  /// labels, clear enough to still read as glass.
  static const defaultGlassClarity = 0.55;
  static const minCoverSize = 0.5;
  static const loudVolumeLevels = [60, 70, 80, 90];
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
    double? coverSize,
    CoverFade? coverFade,
    bool? wholeCover,
    bool? movingBackground,
    bool? confirmLoudVolume,
    int? loudVolumeLevel,
    bool? autoHideLyricsControls,
    bool? keepScreenOnLyrics,
    double? navigationGlassClarity,
    bool? fullLiquidGlass,
    bool? glassOutlines,
    bool? forceBlur,
    bool? performanceMode,
    bool? lightEffects,
    bool? heroAnimations,
    double? interfaceScale,
    double? animationSpeed,
    bool? systemFont,
    String? customFont,
    String? customFontName,
    HomeLayout? homeLayout,
    bool? hideStatusBar,
    bool? stopWhenCleared,
    bool? recordListening,
    bool? showRepoTab,
    bool? checkForUpdates,
    bool? autoUpdateExtensions,
    bool? saveDownloadHistory,
    bool? previewUpdates,
    bool? detailedLogging,
    OutsideLook? outsideLook,
    LockPlayerLook? lockPlayer,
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
    coverSize: coverSize ?? this.coverSize,
    coverFade: coverFade ?? this.coverFade,
    wholeCover: wholeCover ?? this.wholeCover,
    movingBackground: movingBackground ?? this.movingBackground,
    confirmLoudVolume: confirmLoudVolume ?? this.confirmLoudVolume,
    loudVolumeLevel: loudVolumeLevel ?? this.loudVolumeLevel,
    autoHideLyricsControls:
        autoHideLyricsControls ?? this.autoHideLyricsControls,
    keepScreenOnLyrics: keepScreenOnLyrics ?? this.keepScreenOnLyrics,
    navigationGlassClarity:
        navigationGlassClarity ?? this.navigationGlassClarity,
    fullLiquidGlass: fullLiquidGlass ?? this.fullLiquidGlass,
    glassOutlines: glassOutlines ?? this.glassOutlines,
    forceBlur: forceBlur ?? this.forceBlur,
    performanceMode: performanceMode ?? this.performanceMode,
    lightEffects: lightEffects ?? this.lightEffects,
    heroAnimations: heroAnimations ?? this.heroAnimations,
    interfaceScale: interfaceScale ?? this.interfaceScale,
    animationSpeed: animationSpeed ?? this.animationSpeed,
    systemFont: systemFont ?? this.systemFont,
    customFont: customFont ?? this.customFont,
    customFontName: customFontName ?? this.customFontName,
    homeLayout: homeLayout ?? this.homeLayout,
    hideStatusBar: hideStatusBar ?? this.hideStatusBar,
    stopWhenCleared: stopWhenCleared ?? this.stopWhenCleared,
    recordListening: recordListening ?? this.recordListening,
    showRepoTab: showRepoTab ?? this.showRepoTab,
    checkForUpdates: checkForUpdates ?? this.checkForUpdates,
    autoUpdateExtensions: autoUpdateExtensions ?? this.autoUpdateExtensions,
    saveDownloadHistory: saveDownloadHistory ?? this.saveDownloadHistory,
    previewUpdates: previewUpdates ?? this.previewUpdates,
    detailedLogging: detailedLogging ?? this.detailedLogging,
    outsideLook: outsideLook ?? this.outsideLook,
    lockPlayer: lockPlayer ?? this.lockPlayer,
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
  static const _coverSizeKey = 'player_cover_size';
  static const _coverFadeKey = 'player_cover_fade';
  static const _wholeCoverKey = 'player_cover_whole';
  static const _movingBackgroundKey = 'player_moving_background';
  static const _confirmLoudKey = 'confirm_loud_volume';
  static const _loudLevelKey = 'loud_volume_level';
  static const _autoHideLyricsControlsKey = 'auto_hide_lyrics_controls';
  static const _keepScreenOnLyricsKey = 'keep_screen_on_lyrics';
  static const _glassClarityKey = 'navigation_glass_clarity';
  static const _fullLiquidGlassKey = 'full_liquid_glass';
  static const _glassOutlinesKey = 'glass_outlines';
  static const _forceBlurKey = 'force_blur';
  static const _performanceModeKey = 'performance_mode';
  static const _lightEffectsKey = 'light_effects';
  static const _heroAnimationsKey = 'hero_animations';
  static const _interfaceScaleKey = 'interface_scale';
  static const _animationSpeedKey = 'animation_speed';
  static const _systemFontKey = 'system_font';
  // Not in the backup: the font file itself isn't.
  static const customFontKey = 'custom_font';
  static const _customFontNameKey = 'custom_font_name';
  static const _homeLayoutKey = 'home_layout';
  static const _hideStatusBarKey = 'hide_status_bar';
  static const _showRepoTabKey = 'show_repo_tab';
  static const _checkForUpdatesKey = 'check_for_updates';
  static const _autoUpdateExtensionsKey = 'auto_update_extensions';
  static const _saveDownloadHistoryKey = 'save_download_history';
  static const _previewUpdatesKey = 'preview_updates';
  static const _detailedLoggingKey = 'detailed_logging';
  static const _outsideLookKey = 'outside_look';
  static const _lockPlayerKey = 'lock_player';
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
    _coverSizeKey,
    _coverFadeKey,
    _wholeCoverKey,
    _movingBackgroundKey,
    _confirmLoudKey,
    _loudLevelKey,
    _autoHideLyricsControlsKey,
    _keepScreenOnLyricsKey,
    _glassClarityKey,
    _fullLiquidGlassKey,
    _glassOutlinesKey,
    _forceBlurKey,
    _performanceModeKey,
    _lightEffectsKey,
    _heroAnimationsKey,
    _interfaceScaleKey,
    _animationSpeedKey,
    _systemFontKey,
    _homeLayoutKey,
    _hideStatusBarKey,
    _showRepoTabKey,
    _checkForUpdatesKey,
    _autoUpdateExtensionsKey,
    _saveDownloadHistoryKey,
    _previewUpdatesKey,
    _detailedLoggingKey,
    _outsideLookKey,
    _lockPlayerKey,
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
          // Its name until 2.4.1.
          (prefs.getString(_accentKey) == 'ember'
              ? NocAccent.orange
              : NocAccent.red),
      accentFromCover: prefs.getBool(_coverAccentKey) ?? true,
      lyricsScale: (prefs.getDouble(_lyricsScaleKey) ?? 1)
          .clamp(minLyricsScale, maxLyricsScale)
          .toDouble(),
      foldNavigationOnScroll: prefs.getBool(_foldNavigationKey) ?? true,
      waveSeekBar: prefs.getBool(_waveSeekBarKey) ?? false,
      fullScreenCover: prefs.getBool(_fullScreenCoverKey) ?? false,
      coverSize: (prefs.getDouble(_coverSizeKey) ?? 1)
          .clamp(AppSettings.minCoverSize, 1.0)
          .toDouble(),
      coverFade:
          CoverFade.values.asNameMap()[prefs.getString(_coverFadeKey)] ??
          CoverFade.medium,
      wholeCover: prefs.getBool(_wholeCoverKey) ?? true,
      movingBackground: prefs.getBool(_movingBackgroundKey) ?? false,
      confirmLoudVolume: prefs.getBool(_confirmLoudKey) ?? false,
      loudVolumeLevel: switch (prefs.getInt(_loudLevelKey)) {
        final level? when AppSettings.loudVolumeLevels.contains(level) => level,
        _ => 80,
      },
      autoHideLyricsControls: prefs.getBool(_autoHideLyricsControlsKey) ?? true,
      keepScreenOnLyrics: prefs.getBool(_keepScreenOnLyricsKey) ?? true,
      navigationGlassClarity:
          (prefs.getDouble(_glassClarityKey) ?? AppSettings.defaultGlassClarity)
              .clamp(0.0, 1.0)
              .toDouble(),
      fullLiquidGlass: prefs.getBool(_fullLiquidGlassKey) ?? true,
      glassOutlines: prefs.getBool(_glassOutlinesKey) ?? true,
      forceBlur: prefs.getBool(_forceBlurKey) ?? false,
      performanceMode: prefs.getBool(_performanceModeKey) ?? true,
      lightEffects: prefs.getBool(_lightEffectsKey),
      heroAnimations: prefs.getBool(_heroAnimationsKey) ?? true,
      interfaceScale: (prefs.getDouble(_interfaceScaleKey) ?? 1)
          .clamp(AppSettings.minInterfaceScale, AppSettings.maxInterfaceScale)
          .toDouble(),
      animationSpeed: (prefs.getDouble(_animationSpeedKey) ?? 1)
          .clamp(AppSettings.minAnimationSpeed, AppSettings.maxAnimationSpeed)
          .toDouble(),
      systemFont: prefs.getBool(_systemFontKey) ?? false,
      customFont: prefs.getString(customFontKey) ?? '',
      customFontName: prefs.getString(_customFontNameKey) ?? '',
      homeLayout: _readHomeLayout(prefs.getString(_homeLayoutKey)),
      hideStatusBar: prefs.getBool(_hideStatusBarKey) ?? false,
      stopWhenCleared: prefs.getBool(stopWhenClearedKey) ?? false,
      recordListening: prefs.getBool(recordListeningKey) ?? true,
      showRepoTab: prefs.getBool(_showRepoTabKey) ?? true,
      checkForUpdates: prefs.getBool(_checkForUpdatesKey) ?? true,
      autoUpdateExtensions: prefs.getBool(_autoUpdateExtensionsKey) ?? true,
      saveDownloadHistory: prefs.getBool(_saveDownloadHistoryKey) ?? true,
      previewUpdates: prefs.getBool(_previewUpdatesKey) ?? false,
      detailedLogging: prefs.getBool(_detailedLoggingKey) ?? false,
      outsideLook: OutsideLook.fromJson(_readMap(prefs, _outsideLookKey)),
      lockPlayer: LockPlayerLook.fromJson(_readMap(prefs, _lockPlayerKey)),
      startupTab:
          StartupTab.values.asNameMap()[prefs.getString(_startupTabKey)] ??
          StartupTab.home,
      autoScan:
          AutoScan.values.asNameMap()[prefs.getString(_autoScanKey)] ??
          AutoScan.everyOpen,
    );
  }

  static Map<String, dynamic> _readMap(SharedPreferences prefs, String key) {
    try {
      return jsonDecode(prefs.getString(key) ?? '{}') as Map<String, dynamic>;
    } on Object {
      return const {};
    }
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

  /// Lighter effects and glass everywhere rule each other out: turning one on
  /// turns the other off.
  void setLightEffects(bool enabled) {
    final forceBlur = state.forceBlur && !enabled;
    ref.read(sharedPreferencesProvider)
      ..setBool(_lightEffectsKey, enabled)
      ..setBool(_forceBlurKey, forceBlur);
    state = state.copyWith(lightEffects: enabled, forceBlur: forceBlur);
  }

  void setPerformanceMode(bool enabled) {
    ref.read(sharedPreferencesProvider).setBool(_performanceModeKey, enabled);
    state = state.copyWith(performanceMode: enabled);
  }

  void setForceBlur(bool enabled) {
    ref.read(sharedPreferencesProvider).setBool(_forceBlurKey, enabled);
    state = state.copyWith(forceBlur: enabled);
    if (enabled) setLightEffects(false);
  }

  void setFullLiquidGlass(bool enabled) {
    ref.read(sharedPreferencesProvider).setBool(_fullLiquidGlassKey, enabled);
    state = state.copyWith(fullLiquidGlass: enabled);
  }

  void setGlassOutlines(bool enabled) {
    ref.read(sharedPreferencesProvider).setBool(_glassOutlinesKey, enabled);
    state = state.copyWith(glassOutlines: enabled);
  }

  void setHeroAnimations(bool enabled) {
    ref.read(sharedPreferencesProvider).setBool(_heroAnimationsKey, enabled);
    state = state.copyWith(heroAnimations: enabled);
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

  /// Uses the font [id] was given by `CustomFont`, or none when it is empty.
  void setCustomFont(String id, String name) {
    ref.read(sharedPreferencesProvider)
      ..setString(customFontKey, id)
      ..setString(_customFontNameKey, name);
    state = state.copyWith(customFont: id, customFontName: name);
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
    final clarity = value.clamp(0.0, 1.0).toDouble();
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

  void setCoverSize(double value) {
    ref.read(sharedPreferencesProvider).setDouble(_coverSizeKey, value);
    state = state.copyWith(coverSize: value);
  }

  void setCoverFade(CoverFade value) {
    ref.read(sharedPreferencesProvider).setString(_coverFadeKey, value.name);
    state = state.copyWith(coverFade: value);
  }

  void setWholeCover(bool value) {
    ref.read(sharedPreferencesProvider).setBool(_wholeCoverKey, value);
    state = state.copyWith(wholeCover: value);
  }

  void setMovingBackground(bool value) {
    ref.read(sharedPreferencesProvider).setBool(_movingBackgroundKey, value);
    state = state.copyWith(movingBackground: value);
  }

  void setConfirmLoudVolume(bool value) {
    ref.read(sharedPreferencesProvider).setBool(_confirmLoudKey, value);
    state = state.copyWith(confirmLoudVolume: value);
  }

  void setLoudVolumeLevel(int value) {
    ref.read(sharedPreferencesProvider).setInt(_loudLevelKey, value);
    state = state.copyWith(loudVolumeLevel: value);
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

  void setAutoUpdateExtensions(bool enabled) {
    ref
        .read(sharedPreferencesProvider)
        .setBool(_autoUpdateExtensionsKey, enabled);
    state = state.copyWith(autoUpdateExtensions: enabled);
  }

  void setSaveDownloadHistory(bool enabled) {
    ref
        .read(sharedPreferencesProvider)
        .setBool(_saveDownloadHistoryKey, enabled);
    state = state.copyWith(saveDownloadHistory: enabled);
  }

  void setPreviewUpdates(bool enabled) {
    ref.read(sharedPreferencesProvider).setBool(_previewUpdatesKey, enabled);
    state = state.copyWith(previewUpdates: enabled);
  }

  void setDetailedLogging(bool enabled) {
    ref.read(sharedPreferencesProvider).setBool(_detailedLoggingKey, enabled);
    state = state.copyWith(detailedLogging: enabled);
  }

  void setOutsideLook(OutsideLook look) {
    ref
        .read(sharedPreferencesProvider)
        .setString(_outsideLookKey, jsonEncode(look.toJson()));
    state = state.copyWith(outsideLook: look);
  }

  void setLockPlayer(LockPlayerLook look) {
    ref
        .read(sharedPreferencesProvider)
        .setString(_lockPlayerKey, jsonEncode(look.toJson()));
    state = state.copyWith(lockPlayer: look);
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
