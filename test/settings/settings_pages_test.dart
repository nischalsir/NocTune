import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/core/app_log.dart';
import 'package:noctune/data/models/track.dart';
import 'package:noctune/features/equalizer/equalizer_screen.dart';
import 'package:noctune/features/library/library_view.dart';
import 'package:noctune/features/settings/pages/about_page.dart';
import 'package:noctune/features/settings/pages/app_page.dart';
import 'package:noctune/features/settings/pages/appearance_page.dart';
import 'package:noctune/features/settings/pages/backup_page.dart';
import 'package:noctune/features/settings/pages/local_library_page.dart';
import 'package:noctune/features/settings/pages/logs_page.dart';
import 'package:noctune/features/settings/pages/lyrics_page.dart';
import 'package:noctune/features/settings/pages/playback_page.dart';
import 'package:noctune/features/settings/pages/statistics_page.dart';
import 'package:noctune/features/settings/pages/storage_page.dart';
import 'package:noctune/features/settings/settings_controller.dart';
import 'package:noctune/features/settings/storage.dart';
import 'package:noctune/third_party/mornye/settings_rows.dart';
import 'package:noctune/third_party/mornye/slider.dart';
import 'package:noctune/third_party/mornye/switch.dart';

import 'harness.dart';

Track _track(int id, String title, String artist) => Track(
  id: id,
  uri: '/music/$id.flac',
  fileName: '$id.flac',
  folder: '/music',
  title: title,
  artist: artist,
  duration: const Duration(minutes: 3),
  dateAdded: DateTime(2026),
  dateModified: DateTime(2026),
);

void main() {
  late SettingsHarness app;
  setUp(() => app = SettingsHarness());
  AppSettings settings() => app.container.read(settingsProvider);

  /// Flips [title] by its row and back by its switch, and expects [key] to be
  /// kept for the next launch.
  Future<void> flips(
    WidgetTester tester,
    String title,
    String key,
    bool Function(AppSettings) read,
  ) async {
    final before = read(settings());
    await tapText(tester, title);
    expect(read(settings()), !before, reason: title);
    expect(app.preferences.getBool(key), !before, reason: title);
    expect(tester.widget<MornyeSwitch>(switchOf(title)).value, !before);
    await tester.tap(switchOf(title));
    await tester.pumpAndSettle();
    expect(app.preferences.getBool(key), before, reason: '$title back');
  }

  group('Appearance', () {
    testWidgets('keeps the theme and its switches', (tester) async {
      await app.pump(tester, const AppearancePage());
      await tapText(tester, 'Light');
      expect(app.preferences.getString('theme_mode'), 'light');
      await flips(
        tester,
        'Fold the navigation bar',
        'fold_navigation_on_scroll',
        (s) => s.foldNavigationOnScroll,
      );
      await flips(
        tester,
        'Hide status bar',
        'hide_status_bar',
        (s) => s.hideStatusBar,
      );
      await flips(
        tester,
        'Match the cover art',
        'accent_from_cover',
        (s) => s.accentFromCover,
      );
      await flips(
        tester,
        'Use system font',
        'system_font',
        (s) => s.systemFont,
      );
    });

    testWidgets('the look can be changed, each with options of its own', (
      tester,
    ) async {
      await app.pump(tester, const AppearancePage());
      expect(find.text('Glass clarity'), findsOneWidget);
      expect(find.text('Dynamic color'), findsNothing);
      await tapText(tester, 'Material');
      expect(app.preferences.getString('theme_style'), 'material');
      expect(find.text('Glass clarity'), findsNothing);
      await tapText(tester, 'Dynamic color');
      expect(app.preferences.getBool('use_dynamic_color'), isFalse);
      await tester.tap(find.bySemanticsLabel('Purple').first);
      await tester.pumpAndSettle();
      expect(app.preferences.getInt('seed_color'), 0xFF6750A4);
      await tapText(tester, 'Glass');
      expect(find.text('Glass clarity'), findsOneWidget);
    });

    testWidgets('keeps the language and how songs are shown', (tester) async {
      await app.pump(tester, const AppearancePage());
      await reveal(tester, find.text('App Language'));
      expect(find.text('System Default'), findsOneWidget);
      await tester.tap(find.text('App Language'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('नेपाली'));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pumpAndSettle();
      expect(app.preferences.getString('app_language'), 'ne');
      expect(find.text('नेपाली'), findsOneWidget);

      await tapText(tester, 'Grid');
      expect(app.container.read(libraryViewProvider).songsGrid, isTrue);
    });

    testWidgets('the size changes as the slider is let go', (tester) async {
      await app.pump(tester, const AppearancePage());
      await reveal(tester, find.text('Interface size'));
      final slider = find.descendant(
        of: find.ancestor(
          of: find.text('Interface size'),
          matching: find.byType(SettingsSliderRow),
        ),
        matching: find.byType(MornyeSlider),
      );
      final finger = await tester.startGesture(tester.getCenter(slider));
      await finger.moveBy(const Offset(400, 0));
      await tester.pump();
      expect(settings().interfaceScale, 1);
      await finger.up();
      await tester.pumpAndSettle();
      expect(settings().interfaceScale, AppSettings.maxInterfaceScale);
      expect(app.preferences.getDouble('interface_scale'), 1.3);
    });

    testWidgets('the theme can be chosen by sliding across its selector', (
      tester,
    ) async {
      await app.pump(tester, const AppearancePage());
      await reveal(tester, find.text('System'));
      final from = tester.getCenter(find.text('System'));
      final to = tester.getCenter(find.text('Dark'));
      final finger = await tester.startGesture(from);
      for (var i = 0; i < 6; i++) {
        await finger.moveBy((to - from) / 6);
        await tester.pump(const Duration(milliseconds: 16));
      }
      await finger.up();
      await tester.pumpAndSettle();
      expect(app.preferences.getString('theme_mode'), 'dark');
    });
  });

  group('Playback', () {
    testWidgets('keeps its switches', (tester) async {
      await app.pump(tester, const PlaybackPage());
      await flips(
        tester,
        'Wave seek bar',
        'wave_seek_bar',
        (s) => s.waveSeekBar,
      );
      await tapText(tester, 'Full screen');
      expect(app.preferences.getBool('full_screen_cover'), isTrue);
      await flips(
        tester,
        'Whole cover',
        'player_cover_whole',
        (s) => s.wholeCover,
      );
      await tapText(tester, 'Long');
      expect(settings().coverFade, CoverFade.long);
      await tapText(tester, 'Card');
      // Dimmed and out of reach while the cover is a card.
      await reveal(tester, find.text('Whole cover'));
      await tester.tap(find.text('Whole cover'), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(settings().wholeCover, isTrue);
      await flips(
        tester,
        'Moving background',
        'player_moving_background',
        (s) => s.movingBackground,
      );
      await flips(
        tester,
        'Confirm loud volume',
        'confirm_loud_volume',
        (s) => s.confirmLoudVolume,
      );
      await flips(
        tester,
        'Stop when cleared from recent apps',
        'stop_when_cleared',
        (s) => s.stopWhenCleared,
      );
    });

    testWidgets('levelling shows its rows while it is on', (tester) async {
      await app.pump(tester, const PlaybackPage());
      expect(find.text('Gain mode'), findsNothing);
      await tapText(tester, 'Volume normalization');
      expect(app.handler.applied!.levelVolume, isTrue);
      await tapText(tester, 'Album');
      await tapText(tester, 'Turn quiet songs up');
      expect(app.handler.applied!.levelByAlbum, isTrue);
      expect(app.handler.applied!.levelBoost, isTrue);
      expect(find.text('0 dB (target -18 LUFS)'), findsOneWidget);
      await tapText(tester, 'Pause when muted');
      expect(app.handler.applied!.pauseOnMute, isTrue);
      await tapText(tester, 'Fine player volume');
      expect(app.preferences.getInt('fine_volume'), 100);
      expect(app.handler.fineVolume, 1);
    });

    testWidgets('autoplay may learn, and analyse songs when asked to', (
      tester,
    ) async {
      await app.pump(tester, const PlaybackPage());
      expect(find.text('Only while charging'), findsNothing);
      await tapText(tester, 'Song analysis');
      expect(app.handler.applied!.songAnalysis, isTrue);
      await tapText(tester, 'Only while charging');
      expect(app.handler.applied!.songAnalysisOnlyWhileCharging, isFalse);
      await tapText(tester, 'Personalized autoplay');
      expect(app.preferences.getBool('autoplay_learning'), isFalse);
    });

    testWidgets('a switch is read out as one with its title', (tester) async {
      await app.pump(tester, const PlaybackPage());
      await reveal(tester, find.text('Wave seek bar'));
      final handle = tester.ensureSemantics();
      final row = tester.getSemantics(find.text('Wave seek bar'));
      expect(row.label, startsWith('Wave seek bar'));
      expect(row, isSemantics(hasToggledState: true, isToggled: false));
      handle.dispose();
    });

    testWidgets('the decoder and the rate are saved and reach the player', (
      tester,
    ) async {
      await app.pump(tester, const PlaybackPage());
      await tapText(tester, 'FFmpeg');
      await tapText(tester, '48k');
      expect(app.preferences.getString('audio_decoder'), 'ffmpeg');
      expect(app.preferences.getInt('audio_output_rate'), 48000);
      expect(app.handler.outputs, isNotEmpty);
    });

    testWidgets('iOS has no decoder rows', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      await app.pump(tester, const PlaybackPage());
      expect(find.text('Equalizer'), findsOneWidget);
      expect(find.text('Decoder'), findsNothing);
      expect(find.text('Stop when cleared from recent apps'), findsNothing);
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('the Equalizer row says it is off and opens its page', (
      tester,
    ) async {
      await app.pump(tester, const PlaybackPage());
      expect(
        find.textContaining('Off. Files are played as they are'),
        findsOneWidget,
      );
      await tapText(tester, 'Equalizer');
      expect(find.byType(EqualizerScreen), findsOneWidget);
    });
  });

  testWidgets('Lyrics keeps the text size and its switches', (tester) async {
    await app.pump(tester, const LyricsPage());
    await tester.drag(find.byType(MornyeSlider).first, const Offset(120, 0));
    await tester.pumpAndSettle();
    expect(settings().lyricsScale, greaterThan(1));
    expect(app.preferences.getDouble('lyrics_scale'), settings().lyricsScale);
    await flips(
      tester,
      'Keep screen on while viewing lyrics',
      'keep_screen_on_lyrics',
      (s) => s.keepScreenOnLyrics,
    );
    await flips(
      tester,
      'Hide controls with lyrics',
      'auto_hide_lyrics_controls',
      (s) => s.autoHideLyricsControls,
    );
  });

  testWidgets('Local library counts, scans and keeps when it scans', (
    tester,
  ) async {
    await app.pump(tester, const LocalLibraryPage());
    expect(find.text('319'), findsOneWidget);
    await tapText(tester, 'Scan Library');
    await tapText(tester, 'Force Full Scan');
    await tapText(tester, 'Add music files');
    expect(app.scans, ['scan', 'full', 'import']);

    await tapText(tester, 'Auto Scan');
    await tapText(tester, 'Weekly');
    expect(settings().autoScan, AutoScan.weekly);
    expect(app.preferences.getString('auto_scan'), 'weekly');
    expect(find.text('Weekly'), findsOneWidget);
  });

  group('App', () {
    const same = '{"version": "1.2.0", "url": "https://example.com/r"}';

    testWidgets('keeps the first tab and the Repo tab', (tester) async {
      await app.pump(tester, const AppPage());
      await tapText(tester, 'Library');
      expect(settings().startupTab, StartupTab.library);
      expect(app.preferences.getString('startup_tab'), 'library');
      await flips(
        tester,
        'Extension Repo',
        'show_repo_tab',
        (s) => s.showRepoTab,
      );
      await flips(
        tester,
        'Update extensions automatically',
        'auto_update_extensions',
        (s) => s.autoUpdateExtensions,
      );
      await flips(
        tester,
        'Detailed Logging',
        'detailed_logging',
        (s) => s.detailedLogging,
      );
    });

    testWidgets('has no update rows when checks are not set up', (
      tester,
    ) async {
      await app.pump(tester, const AppPage());
      expect(find.text('Check for updates now'), findsNothing);
      expect(find.text('Check for Updates'), findsNothing);
    });

    testWidgets('says so when nothing newer exists', (tester) async {
      await app.pump(tester, const AppPage(), fetch: (_) async => same);
      await tapText(tester, 'Check for updates now');
      expect(find.text('NocTune is up to date.'), findsOneWidget);
    });

    testWidgets('does not claim to be up to date when the check fails', (
      tester,
    ) async {
      await app.pump(
        tester,
        const AppPage(),
        fetch: (_) async => throw Exception('offline'),
      );
      await tapText(tester, 'Check for updates now');
      expect(find.text('NocTune is up to date.'), findsNothing);
      expect(find.textContaining("Couldn't check for updates"), findsOneWidget);
    });

    testWidgets('announces a newer release', (tester) async {
      await app.pump(
        tester,
        const AppPage(),
        fetch: (_) async =>
            '{"version": "1.3.0", "url": "https://example.com/r", '
            '"notes": ["Better lyrics"]}',
      );
      await tapText(tester, 'Check for updates now');
      expect(find.text('Update available'), findsOneWidget);
      expect(find.textContaining('Better lyrics'), findsOneWidget);
    });
  });

  group('Listening statistics', () {
    testWidgets('says when nothing was played', (tester) async {
      await app.pump(tester, const StatisticsPage());
      expect(find.text('Nothing played yet'), findsOneWidget);
      await tapText(tester, 'Record listening');
      expect(find.text('Recording is off'), findsOneWidget);
      expect(app.preferences.getBool('record_listening'), isFalse);
    });

    testWidgets('counts, points at a day and plays a song', (tester) async {
      final now = DateTime.now();
      app.repository.plays = [
        for (var i = 0; i < 3; i++) (trackId: 2, at: now),
        (trackId: 1, at: now),
        (trackId: 1, at: DateTime(now.year, now.month, now.day - 8, 12)),
      ];
      await app.pump(
        tester,
        const StatisticsPage(),
        tracks: [_track(1, 'One', 'Asha'), _track(2, 'Two', 'Bibek')],
      );
      expect(find.text('4 plays'), findsOneWidget);
      expect(find.text('2 songs · 1 day with music'), findsOneWidget);
      expect(find.text('Bibek · 3 plays'), findsOneWidget);

      await tester.tap(find.bySemanticsLabel(RegExp(': 0 plays')).first);
      await tester.pumpAndSettle();
      expect(find.text('0 plays'), findsOneWidget);

      await tapText(tester, 'Two');
      expect(app.handler.played?.map((t) => t.title), ['Two', 'One']);
      expect(app.handler.playedIndex, 0);

      await reveal(tester, find.byTooltip('Earlier'));
      await tester.tap(find.byTooltip('Earlier'));
      await tester.pumpAndSettle();
      expect(find.text('1 song · 1 day with music'), findsOneWidget);
    });

    testWidgets('clearing the history asks first', (tester) async {
      await app.pump(tester, const StatisticsPage());
      await tapText(tester, 'Clear listening history');
      await tapText(tester, 'Cancel');
      expect(app.repository.historyCleared, 0);
      await tapText(tester, 'Clear listening history');
      await tapText(tester, 'Clear history');
      expect(app.repository.historyCleared, 1);
      expect(find.text('Listening history cleared.'), findsOneWidget);
    });
  });

  group('Storage & cache', () {
    testWidgets('measures, and clears one kind after asking', (tester) async {
      await app.pump(tester, const StoragePage());
      expect(find.text('Estimated cache usage: 15.0 MB'), findsOneWidget);
      expect(find.textContaining('2.5 MB in 2 files'), findsWidgets);
      final covers = find.widgetWithText(TextButton, 'Clear').at(3);
      await reveal(tester, covers);
      await tester.tap(covers);
      await tester.pumpAndSettle();
      expect(find.text('Clear cache?'), findsOneWidget);
      expect(app.storage.cleared, isEmpty);
      await tester.tap(find.text('Clear').last);
      await tester.pumpAndSettle();
      expect(app.storage.cleared, [CacheKind.covers]);
      expect(find.textContaining('No cached data'), findsOneWidget);
    });

    testWidgets('leaves the files of a running download', (tester) async {
      app.storage.downloading = true;
      await app.pump(tester, const StoragePage());
      final button = find.widgetWithText(TextButton, 'Clear').at(1);
      await reveal(tester, button);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(find.textContaining('A download is using'), findsOneWidget);
      expect(app.storage.cleared, isEmpty);
    });

    testWidgets('repairs, sweeps, and recovers from an error', (tester) async {
      app.storage.fails = true;
      await app.pump(tester, const StoragePage());
      expect(find.text("Couldn't read the cache sizes"), findsOneWidget);
      app.storage.fails = false;
      await tapText(tester, 'Try again');
      expect(find.text("Couldn't read the cache sizes"), findsNothing);

      await tapText(tester, 'Repair missing artwork');
      expect(app.scans, ['scan']);
      final sweep = find.widgetWithText(TextButton, 'Clear').last;
      await reveal(tester, sweep);
      await tester.tap(sweep);
      await tester.pumpAndSettle();
      expect(app.scans, ['scan', 'scan']);
      expect(find.textContaining('3 unused pictures'), findsOneWidget);
    });
  });

  testWidgets('Backup needs at least one part', (tester) async {
    await app.pump(tester, const BackupPage());
    for (final part in [
      'App settings',
      'Download history',
      'Library collections',
      'Listening history and recommendations',
      'Extensions and their settings',
    ]) {
      await tapText(tester, part);
    }
    expect(find.textContaining('Select at least one category'), findsOneWidget);
    await tapText(tester, 'Settings only');
    expect(find.textContaining('Select at least one category'), findsNothing);
  });

  testWidgets('Playback hides its settings while another app plays the songs', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    await app.pump(tester, const PlaybackPage());
    await tapText(tester, 'External player');
    expect(find.text('Lock queue'), findsNothing);
    expect(find.textContaining('another music app. Songs'), findsOneWidget);
    await tapText(tester, 'Built-in player');
    expect(find.text('Lock queue'), findsOneWidget);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('Logs filters, searches, copies and clears', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    AppLog.instance
      ..clear()
      ..error('Playback', 'The file is gone')
      ..info('Scan', '12 songs');
    addTearDown(AppLog.instance.clear);
    await app.pump(tester, const LogsPage());
    expect(find.text('Entries (2)'), findsOneWidget);
    expect(find.text('Total errors: 1'), findsOneWidget);

    await tapText(tester, 'All');
    await tester.tap(find.text('ERROR').last);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    expect(find.text('Entries (1 filtered)'), findsOneWidget);
    expect(find.text('12 songs'), findsNothing);

    await tester.longPress(find.text('The file is gone'));
    await tester.pumpAndSettle();
    expect(find.text('1 selected'), findsOneWidget);
    await tester.tap(find.byTooltip('Copy logs'));
    await tester.pumpAndSettle();
    expect(copied, endsWith('[ERROR] [Playback] The file is gone'));
    expect(find.text('1 selected'), findsNothing);

    await tester.enterText(find.byType(TextField), 'nothing');
    await tester.pumpAndSettle();
    expect(find.text('No entries match this filter'), findsOneWidget);

    await tester.tap(find.byTooltip('Show menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear logs'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear'));
    await tester.pumpAndSettle();
    expect(AppLog.instance.entries, isEmpty);
  });

  testWidgets('About has the version and the licences', (tester) async {
    await app.pump(tester, const AboutPage());
    expect(find.text('v1.2.0'), findsOneWidget);
    await reveal(tester, find.text('Version 1.2.0 (build 3)'));
    await reveal(tester, find.text('Open-source licences'));
    await tester.tap(find.text('Open-source licences'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(LicensePage), findsOneWidget);
  });
}
