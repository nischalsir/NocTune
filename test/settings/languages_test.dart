import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/core/language.dart';
import 'package:noctune/core/tr.dart';
import 'package:noctune/features/settings/pages/about_page.dart';
import 'package:noctune/features/settings/pages/app_page.dart';
import 'package:noctune/features/settings/pages/appearance_page.dart';
import 'package:noctune/features/settings/pages/backup_page.dart';
import 'package:noctune/features/settings/pages/download_page.dart';
import 'package:noctune/features/settings/pages/files_page.dart';
import 'package:noctune/features/settings/pages/local_library_page.dart';
import 'package:noctune/features/settings/pages/lock_player_page.dart';
import 'package:noctune/features/settings/pages/logs_page.dart';
import 'package:noctune/features/settings/pages/lyrics_page.dart';
import 'package:noctune/features/settings/pages/metadata_page.dart';
import 'package:noctune/features/settings/pages/notifications_page.dart';
import 'package:noctune/features/settings/pages/playback_page.dart';
import 'package:noctune/features/settings/pages/statistics_page.dart';
import 'package:noctune/features/settings/pages/storage_page.dart';
import 'package:noctune/features/settings/settings_screen.dart';

import 'harness.dart';

const _pages = <Widget>[
  SettingsScreen(),
  AboutPage(),
  AppPage(),
  AppearancePage(),
  BackupPage(),
  DownloadPage(),
  FilesPage(),
  LocalLibraryPage(),
  LockPlayerSettingsPage(),
  LogsPage(),
  LyricsPage(),
  MetadataPage(),
  NotificationsPage(),
  PlaybackPage(),
  StatisticsPage(),
  StoragePage(),
];

void main() {
  tearDown(() => appLanguage = 'en');

  for (final language in appLanguages.keys) {
    testWidgets('every page of Settings has room for its words in $language', (
      tester,
    ) async {
      final direction = language == 'ar'
          ? TextDirection.rtl
          : TextDirection.ltr;
      final wrong = <String>[];
      for (final page in _pages) {
        appLanguage = language;
        await SettingsHarness().pump(
          tester,
          Directionality(textDirection: direction, child: page),
        );
        final list = find.byType(Scrollable).first;
        for (var part = 0; part < 12; part++) {
          final error = tester.takeException();
          if (error != null) wrong.add('${page.runtimeType}: $error');
          await tester.drag(list, const Offset(0, -500), warnIfMissed: false);
          await tester.pumpAndSettle();
        }
        await tester.pumpWidget(const SizedBox());
      }
      expect(wrong, isEmpty);
    });
  }
}
