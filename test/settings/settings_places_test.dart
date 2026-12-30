import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/core/theme/app_look.dart';
import 'package:noctune/core/kept_options.dart';
import 'package:noctune/features/settings/places/place_tile.dart';
import 'package:noctune/features/settings/places/settings_places_root.dart';
import 'package:noctune/features/settings/settings_page_frame.dart';
import 'package:noctune/third_party/mornye/material/settings_place.dart';

import 'harness.dart';

void main() {
  late SettingsHarness app;
  setUp(() => app = SettingsHarness(kept: {'theme_style': 'material'}));

  Future<void> frames(WidgetTester tester, [int count = 40]) async {
    for (var i = 0; i < count; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Finder tile(SettingsPlace place) => find.byWidgetPredicate(
    (widget) => widget is PlaceTileBox && widget.place == place,
  );

  Future<void> open(WidgetTester tester, SettingsPlace place) async {
    await tester.ensureVisible(tile(place));
    await frames(tester, 4);
    await tester.tap(tile(place));
    await frames(tester);
  }

  Future<void> pump(WidgetTester tester) => app.pump(
    tester,
    const SettingsPageGround(child: SettingsPlacesRoot()),
    settle: false,
  );

  testWidgets('a tile grows into its page and goes back', (tester) async {
    await pump(tester);
    await frames(tester);
    expect(find.text('Interface size'), findsNothing);
    await open(tester, SettingsPlace.layout);
    expect(find.text('Interface size'), findsOneWidget);
    // A part of the same page that belongs to another tile stays out.
    expect(find.text('Dynamic color'), findsNothing);
    await tester.tap(find.byTooltip('Back').last);
    await frames(tester);
    expect(find.text('Interface size'), findsNothing);
    expect(tile(SettingsPlace.layout), findsOneWidget);
  });

  testWidgets('a tab leads to the other part of a place', (tester) async {
    await pump(tester);
    await frames(tester);
    await open(tester, SettingsPlace.appearance);
    expect(find.text('Dynamic color'), findsOneWidget);
    await tester.tap(find.text('Text and motion').last);
    await frames(tester);
    expect(find.text('Use system font'), findsOneWidget);
    expect(find.text('Dynamic color'), findsNothing);
  });

  testWidgets('a search shows the rows it finds, ready to use', (tester) async {
    await pump(tester);
    await frames(tester);
    await tester.tap(find.byTooltip('Search settings'));
    await frames(tester, 20);
    await tester.enterText(find.byType(TextField).last, 'status bar');
    await frames(tester);
    await tester.tap(switchOf('Hide status bar'));
    await frames(tester, 10);
    expect(app.preferences.getBool('hide_status_bar'), isTrue);
    await tester.enterText(find.byType(TextField).last, 'zzz');
    await frames(tester);
    expect(find.textContaining('No settings match'), findsOneWidget);
  });

  testWidgets('the words of a found row lead to its page', (tester) async {
    await pump(tester);
    await frames(tester);
    await tester.tap(find.byTooltip('Search settings'));
    await frames(tester, 20);
    await tester.enterText(find.byType(TextField).last, 'status bar');
    await frames(tester);
    await tester.tap(find.text('Hide status bar'));
    await frames(tester);
    expect(find.byType(TextField), findsNothing);
    expect(find.text('Interface size'), findsOneWidget);
  });

  testWidgets('choosing Glass inside a tile leaves its page whole', (
    tester,
  ) async {
    await pump(tester);
    await frames(tester);
    await open(tester, SettingsPlace.appearance);
    await tester.tap(find.text('Glass'));
    await frames(tester);
    expect(app.container.read(keptOptionsProvider).of(lookOption), 'glass');
    expect(find.text('Glass clarity'), findsOneWidget);
    expect(find.byType(PlaceTileBox), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
