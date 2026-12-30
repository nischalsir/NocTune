import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/core/theme/noc_palette.dart';
import 'package:noctune/core/theme/noc_theme.dart';
import 'package:noctune/third_party/mornye/material/card_page_route.dart';
import 'package:noctune/third_party/mornye/material/material_look_theme.dart';
import 'package:noctune/third_party/mornye/material/phone_page_transition.dart';
import 'package:noctune/third_party/mornye/material/tab_transition.dart';
import 'package:noctune/third_party/mornye/zoom_route.dart';

final _material = MaterialLookTheme.build(
  Brightness.dark,
  wallpaper: null,
  seed: Colors.teal,
  pureBlack: false,
  softLight: false,
  fontFamily: null,
);

Widget _app(Widget home, {ThemeData? theme, bool still = false}) => MaterialApp(
  theme: theme ?? _material,
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(disableAnimations: still),
    child: child!,
  ),
  home: home,
);

void main() {
  group('the tabs', () {
    Future<void> show(
      WidgetTester tester,
      int index, {
      bool animated = true,
      int count = 3,
      bool still = false,
    }) => tester.pumpWidget(
      _app(
        MaterialTabs(
          index: index,
          count: count,
          animated: animated,
          builder: (shown) => Text('Tab $shown'),
        ),
        still: still,
      ),
    );

    testWidgets('fade out before the next one comes in', (tester) async {
      await show(tester, 0);
      await show(tester, 1);
      await tester.pump(const Duration(milliseconds: 40));
      expect(find.text('Tab 0'), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 60));
      await tester.pump();
      expect(find.text('Tab 1'), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.text('Tab 1'), findsOneWidget);
    });

    testWidgets('take the last one asked for', (tester) async {
      await show(tester, 0);
      await show(tester, 1);
      await tester.pump(const Duration(milliseconds: 40));
      await show(tester, 2);
      await tester.pumpAndSettle();
      expect(find.text('Tab 2'), findsOneWidget);
    });

    testWidgets('stay when the shown one is asked for again', (tester) async {
      await show(tester, 0);
      await show(tester, 1);
      await tester.pump(const Duration(milliseconds: 40));
      await show(tester, 0);
      await tester.pumpAndSettle();
      expect(find.text('Tab 0'), findsOneWidget);
    });

    testWidgets('change at once without motion, or with one tab less', (
      tester,
    ) async {
      await show(tester, 0);
      await show(tester, 1, still: true);
      expect(find.text('Tab 1'), findsOneWidget);
      await show(tester, 2, animated: false);
      expect(find.text('Tab 2'), findsOneWidget);
      await show(tester, 1, count: 2);
      expect(find.text('Tab 1'), findsOneWidget);
    });
  });

  group('a page from a card', () {
    Future<void> open(WidgetTester tester, {ThemeData? theme}) async {
      await tester.pumpWidget(
        _app(
          Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: Builder(
                builder: (card) => GestureDetector(
                  onTap: () => pushFromCard<void>(
                    card,
                    cardRadius: 20,
                    builder: (_) => const Scaffold(body: Text('Page')),
                  ),
                  child: const SizedBox.square(
                    dimension: 120,
                    child: Text('Card'),
                  ),
                ),
              ),
            ),
          ),
          theme: theme,
        ),
      );
      await tester.tap(find.text('Card'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 17));
    }

    ModalRoute<Object?> route(WidgetTester tester) =>
        ModalRoute.of(tester.element(find.text('Page')))!;

    testWidgets('grows out of its outline and goes back onto it', (
      tester,
    ) async {
      await open(tester);
      expect(route(tester), isA<MaterialCardPageRoute<void>>());
      expect(MaterialPhonePageTransitionsBuilder.moves(route(tester)), isTrue);
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byType(Scaffold).last), const Size(800, 600));

      Navigator.of(tester.element(find.text('Page'))).pop();
      await tester.pumpAndSettle();
      expect(find.text('Page'), findsNothing);
      expect(find.text('Card').hitTestable(), findsOneWidget);
    });

    testWidgets('zooms as a whole in the glass look', (tester) async {
      await open(tester, theme: buildNocTheme(Brightness.dark, NocAccent.red));
      expect(route(tester), isA<MornyeZoomPageRoute<void>>());
      await tester.pumpAndSettle();
    });
  });
}
