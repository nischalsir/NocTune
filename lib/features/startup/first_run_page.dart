// From Mornye (lib/screens/setup_screen.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for what NocTune asks for.

import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../app/providers.dart';
import '../../core/app_log.dart';
import '../../core/kept_options.dart';
import '../../core/language.dart';
import '../../core/theme/app_look.dart';
import '../../core/theme/noc_palette.dart';
import '../../core/tr.dart';
import '../../core/widgets/noc_dialog.dart';
import '../../core/widgets/pill_button.dart';
import '../../third_party/mornye/onboarding/onboarding_flow.dart';
import '../../third_party/mornye/onboarding/onboarding_look.dart';
import '../../third_party/mornye/onboarding/onboarding_step.dart';
import '../extensions/download_finisher.dart';
import '../extensions/download_options.dart';
import '../library/scan/library_permission.dart';
import '../library/scan/library_sources.dart';
import '../library/scan/scan_controller.dart';
import '../settings/backup.dart';
import '../settings/restore_backup.dart';
import '../settings/settings_controller.dart';
import '../settings/settings_page_frame.dart';

/// Remembers, on the device, whether the first run is over and how far it
/// has come.
class WelcomeStore {
  WelcomeStore(this._prefs);

  static const _key = 'welcome_seen';
  static const _pageKey = 'first_run_page';
  static const _restoredKey = 'first_run_restored';

  final SharedPreferences _prefs;

  /// True only until the first run is over. An ordinary restart keeps the
  /// stored flag, so it never counts as a new installation.
  bool get isPending => !(_prefs.getBool(_key) ?? false);

  Future<void> markSeen() async {
    await _prefs.setBool(_key, true);
    await _prefs.remove(_pageKey);
    await _prefs.remove(_restoredKey);
  }

  /// The page an interrupted first run goes on at.
  OnboardingPage? get page =>
      OnboardingPage.values.asNameMap()[_prefs.getString(_pageKey)];
  set page(OnboardingPage? page) => _prefs.setString(_pageKey, page!.name);

  bool get restored => _prefs.getBool(_restoredKey) ?? false;
  set restored(bool restored) => _prefs.setBool(_restoredKey, restored);
}

/// Whether the first run is on screen instead of the app.
class FirstRun extends Notifier<bool> {
  @override
  bool build() => WelcomeStore(ref.watch(sharedPreferencesProvider)).isPending;

  void finish() => state = false;
}

final firstRunProvider = NotifierProvider<FirstRun, bool>(FirstRun.new);

/// The pages a new installation opens with: a welcome, the language, the
/// permissions, where downloads go, and a short look at the app.
class FirstRunPage extends ConsumerStatefulWidget {
  const FirstRunPage({super.key});

  @override
  ConsumerState<FirstRunPage> createState() => _FirstRunPageState();
}

class _FirstRunPageState extends ConsumerState<FirstRunPage>
    implements OnboardingSetup {
  late final _store = WelcomeStore(ref.read(sharedPreferencesProvider));
  late final AppLifecycleListener _lifecycle;
  bool _ready = false;
  bool _asksNotifications = false;
  final _allowed = <SetupTicket>{};
  late bool _hasFolder =
      _chosenFolder.isNotEmpty ||
      (_store.page?.index ?? 0) > OnboardingPage.folder.index;
  bool _busy = false;
  bool _restoring = false;

  /// The colours to pick from. The glass look has no page for them.
  late final OnboardingLook? _colors = _colorsNow();

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _look);
    unawaited(_start());
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    try {
      _asksNotifications = Platform.isAndroid && await androidSdkInt() >= 33;
      await _look();
    } on Exception catch (error) {
      AppLog.instance.error('First run', error);
    }
    if (mounted) setState(() => _ready = true);
  }

  /// The permissions as they are now. They can change in the system's
  /// settings meanwhile.
  Future<void> _look() async {
    if (!Platform.isAndroid) return;
    final music = await ref.read(libraryPermissionProvider).check();
    final notifications =
        !_asksNotifications || await Permission.notification.isGranted;
    if (!mounted) return;
    setState(() {
      _allowed
        ..clear()
        ..addAll([
          if (music == LibraryAccess.granted) SetupTicket.music,
          if (notifications) SetupTicket.notifications,
        ]);
    });
  }

  @override
  List<SetupTicket> get tickets => [
    if (Platform.isAndroid) ...[
      SetupTicket.music,
      if (_asksNotifications) SetupTicket.notifications,
    ],
  ];

  @override
  bool isAllowed(SetupTicket ticket) => _allowed.contains(ticket);

  @override
  Future<void> allow(SetupTicket ticket) async {
    final refused = switch (ticket) {
      SetupTicket.music =>
        await ref.read(libraryPermissionProvider).request() ==
            LibraryAccess.permanentlyDenied,
      SetupTicket.notifications =>
        await Permission.notification.request().isPermanentlyDenied,
    };
    await _look();
    if (refused && mounted) await _offerSettings(ticket);
  }

  Future<void> _offerSettings(SetupTicket ticket) {
    final name = switch (ticket) {
      SetupTicket.music => tr('Music and audio'),
      SetupTicket.notifications => tr('Notification'),
    };
    return showNocDialog<void>(
      context,
      builder: (context) => NocDialogCard(
        title: tr('{permissionType} Permission Required', {
          'permissionType': name,
        }),
        actions: [
          PillButton(
            label: tr('Open Settings'),
            filled: true,
            onTap: () {
              Navigator.of(context).pop();
              unawaited(openAppSettings());
            },
          ),
          PillButton(
            label: tr('Cancel'),
            onTap: () => Navigator.of(context).pop(),
          ),
        ],
        children: [
          Text(
            tr(
              '{permissionType} permission is required for the best '
              'experience. You can change this later in Settings.',
              {'permissionType': name},
            ),
          ),
        ],
      ),
    );
  }

  String get _chosenFolder =>
      ref.read(keptOptionsProvider).of(DownloadOptions.folder);

  void _keepFolder(String folder) {
    ref.read(keptOptionsProvider.notifier).set(DownloadOptions.folder, folder);
    setState(() => _hasFolder = true);
  }

  @override
  String? get folder => !_hasFolder
      ? null
      : _chosenFolder.isEmpty
      ? tr('NocTune')
      : _chosenFolder;

  @override
  bool get folderIsOwnChoice => _chosenFolder.isNotEmpty;

  @override
  Future<void> useDefaultFolder() async => _keepFolder('');

  @override
  Future<void> chooseFolder() async {
    if (_busy) return;
    _busy = true;
    try {
      final picked = await FilePicker.getDirectoryPath();
      if (picked == null || !mounted) return;
      if (picked != '/' && await canSaveIn(picked)) {
        _keepFolder(p.normalize(picked));
      } else if (mounted) {
        showSettingsMessage(
          context,
          tr(
            'NocTune can’t save there. Choose a folder inside Download or '
            'Documents.',
          ),
        );
      }
    } finally {
      _busy = false;
    }
  }

  @override
  String get locale => ref.read(keptOptionsProvider).of(languageOption);

  @override
  void chooseLocale(String code) =>
      ref.read(keptOptionsProvider.notifier).set(languageOption, code);

  @override
  bool get backupRestored => _store.restored;

  @override
  bool get restoringBackup => _restoring;

  @override
  Future<void> restoreBackup() async {
    if (_restoring) return;
    setState(() => _restoring = true);
    String? message;
    var restored = false;
    try {
      message = await restoreBackupFile(
        context,
        ref,
        // Its playlists and favourites need the songs they are about.
        before: () => ref.read(scanControllerProvider.notifier).scan(),
        onRestored: () => restored = true,
      );
    } on NotABackupException {
      message = tr('This file is not a valid NocTune backup');
    } on Exception catch (error) {
      AppLog.instance.error('Backup', error);
      message = tr('Failed to restore backup');
    }
    if (restored) _store.restored = true;
    if (!mounted) return;
    setState(() => _restoring = false);
    unawaited(_look());
    if (message != null) showSettingsMessage(context, message);
  }

  OnboardingLook? _colorsNow() {
    final look = ref.read(materialLookProvider);
    if (look == null) return null;
    return OnboardingLook(
      seed: look.seed,
      followsWallpaper: look.wallpaper,
      mode: ref.read(settingsProvider).themeMode,
      wallpaper: ref.read(wallpaperColorsProvider),
      platform: MediaQuery.platformBrightnessOf(context),
      keep: (color, mode) {
        final kept = ref.read(keptOptionsProvider.notifier);
        if (color != null) {
          final seed = color.seed;
          kept.set(wallpaperColorsOption, seed == null);
          if (seed != null) kept.set(seedColorOption, seed.toARGB32());
        }
        ref.read(settingsProvider.notifier).setThemeMode(mode);
      },
    );
  }

  @override
  void rememberPage(OnboardingPage page) => _store.page = page;

  @override
  Widget build(BuildContext context) {
    // The words of the pages change with it.
    ref.watch(keptOptionsProvider.select((o) => o.of(languageOption)));
    if (!_ready) {
      return const Scaffold(backgroundColor: OnboardingFlow.firstBackground);
    }
    return Directionality(
      // The pictures have one direction; their words follow the language.
      textDirection: TextDirection.ltr,
      child: OnboardingFlow(
        setup: this,
        scheme: ColorScheme.fromSeed(
          seedColor: context.noc.accent,
          brightness: Theme.of(context).brightness,
        ),
        look: _colors,
        hasExtensions: Platform.isAndroid,
        firstPage: _store.page,
        onDone: () => ref.read(firstRunProvider.notifier).finish(),
      ),
    );
  }
}
