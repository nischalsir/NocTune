import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/app/providers.dart';
import 'package:noctune/core/theme/noc_palette.dart';
import 'package:noctune/core/theme/noc_theme.dart';
import 'package:noctune/features/library/cover_file.dart';
import 'package:noctune/features/library/cover_viewer.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGA'
  'WjR9awAAAABJRU5ErkJggg==',
);

void main() {
  test('a picture is named after what it is', () {
    expect(pictureFormat(_png).extension, 'png');
    expect(pictureFormat(Uint8List.fromList([0xFF, 0xD8])).extension, 'jpg');
    expect(safeFileName('AC/DC: "Live"', otherwise: 'cover'), 'AC_DC_ _Live_');
    expect(safeFileName('  ', otherwise: 'cover'), 'cover');
  });

  Future<void> open(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [sharedPreferencesProvider.overrideWithValue(preferences)],
        child: MaterialApp(
          theme: buildNocTheme(Brightness.light, NocAccent.values.first),
          home: const Center(
            child: CoverViewerTap(
              cover: 'nowhere.jpg',
              title: 'Harbour',
              artist: 'Mira',
              radius: 10,
              child: SizedBox.square(dimension: 200, key: ValueKey('cover')),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('cover')));
    await tester.pumpAndSettle();
    expect(find.byType(CoverViewer), findsOneWidget);
  }

  testWidgets('a cover opens full screen and goes back when dragged away', (
    tester,
  ) async {
    await open(tester);
    // Its place on the page is empty meanwhile.
    expect(
      tester
          .widget<Visibility>(
            find.ancestor(
              of: find.byKey(const ValueKey('cover'), skipOffstage: false),
              matching: find.byType(Visibility, skipOffstage: false),
            ),
          )
          .visible,
      isFalse,
    );
    // A short drag springs back.
    await tester.drag(find.byType(InteractiveViewer), const Offset(0, 60));
    await tester.pumpAndSettle();
    expect(find.byType(CoverViewer), findsOneWidget);

    await tester.drag(find.byType(InteractiveViewer), const Offset(0, 260));
    await tester.pumpAndSettle();
    expect(find.byType(CoverViewer), findsNothing);
    expect(find.byKey(const ValueKey('cover')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a double tap zooms, and a zoomed cover is panned', (
    tester,
  ) async {
    await open(tester);
    final viewer = find.byType(InteractiveViewer);
    double scale() => tester
        .widget<InteractiveViewer>(viewer)
        .transformationController!
        .value
        .getMaxScaleOnAxis();
    await tester.tap(viewer);
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tap(viewer);
    await tester.pumpAndSettle();
    expect(scale(), closeTo(2.5, 0.01));
    await tester.drag(viewer, const Offset(0, 260));
    await tester.pumpAndSettle();
    expect(find.byType(CoverViewer), findsOneWidget);
  });
}
