import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/features/extensions/extensions_screen.dart';
import 'package:noctune/features/profile/profile_card.dart';
import 'package:noctune/features/settings/pages/playback_page.dart';
import 'package:noctune/features/settings/settings_catalog.dart';
import 'package:noctune/features/settings/settings_screen.dart';
import 'package:noctune/third_party/mornye/settings_rows.dart';

import 'harness.dart';

void main() {
  late SettingsHarness app;
  setUp(() => app = SettingsHarness());

  testWidgets('lists the listener and every page', (tester) async {
    await app.pump(tester, const SettingsScreen());

    expect(find.byType(ProfileCard), findsOneWidget);
    for (final page in [
      'Appearance',
      'Playback',
      'Lyrics',
      'Local Library',
      'Extensions',
      'App',
      'Notifications and widgets',
      'Storage & Cache',
      'Backup & Restore',
      'Logs',
      'About',
    ]) {
      await reveal(tester, find.text(page));
      expect(find.text(page), findsOneWidget, reason: page);
    }
  });

  testWidgets('iOS has no pages for what only Android can do', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    await app.pump(tester, const SettingsScreen());

    expect(find.text('Extensions', skipOffstage: false), findsNothing);
    expect(
      find.text('Notifications and widgets', skipOffstage: false),
      findsNothing,
    );
    expect(find.text('About', skipOffstage: false), findsOneWidget);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('a page opens and goes back', (tester) async {
    await app.pump(tester, const SettingsScreen());
    await tapText(tester, 'Playback');
    expect(find.byType(PlaybackPage), findsOneWidget);

    await tester.tap(find.byTooltip('Back').last);
    await tester.pumpAndSettle();
    expect(find.byType(PlaybackPage), findsNothing);
    expect(find.byType(ProfileCard), findsOneWidget);
  });

  testWidgets('the search leads to one setting and points at it', (
    tester,
  ) async {
    await app.pump(tester, const SettingsScreen());
    await tester.enterText(find.byType(TextField), 'seek WAVE');
    await tester.pumpAndSettle();

    expect(find.byType(ProfileCard), findsNothing);
    expect(find.byType(SettingsItem), findsOneWidget);
    expect(find.text('Playback'), findsOneWidget); // Where it is.

    await tester.tap(find.text('Wave seek bar'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    expect(find.byType(PlaybackPage), findsOneWidget);
    expect(
      find.byKey(const ValueKey('settings-highlight:Wave seek bar')),
      findsOneWidget,
    );
    await tester.pumpAndSettle();
  });

  testWidgets('a search without results says so', (tester) async {
    await app.pump(tester, const SettingsScreen());
    await tester.enterText(find.byType(TextField), 'zzz');
    await tester.pumpAndSettle();
    expect(find.text('No settings match “zzz”'), findsOneWidget);
  });

  test('a page is found by its name and by other words for it', () {
    final catalog = settingsCatalog(
      android: true,
      updates: true,
      recommendations: true,
      performance: false,
    );
    expect(searchSettings(catalog, '  '), isEmpty);
    final found = searchSettings(catalog, 'dark mode');
    expect(found.single.page.title, 'Appearance');
    expect(found.single.setting, isNull);
  });

  // A search result that leads to nothing would be a dead end.
  final pages = settingsCatalog(
    android: true,
    updates: true,
    recommendations: false,
    performance: false,
  ).expand((group) => group);
  for (final page in pages) {
    testWidgets('${page.title} has every setting the search names', (
      tester,
    ) async {
      await app.pump(
        tester,
        page.page(),
        fetch: (_) async => '{"version": "1.2.0", "url": "https://e.com/r"}',
      );
      final labels = {
        for (final target in tester.widgetList<SettingsSearchTarget>(
          find.byType(SettingsSearchTarget, skipOffstage: false),
        ))
          target.label,
      };
      expect(labels, containsAll(page.settings));
      expect(tester.takeException(), isNull);
    });

    testWidgets('${page.title} fits large text on a small phone', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await app.pump(tester, page.page());
      tester.view.physicalSize = const Size(320, 568);
      await tester.pumpAndSettle();
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -3000));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the Extensions page opens from Settings', (tester) async {
    await app.pump(tester, const SettingsScreen());
    await tapText(tester, 'Extensions');
    expect(find.byType(ExtensionsScreen), findsOneWidget);
  });
}
