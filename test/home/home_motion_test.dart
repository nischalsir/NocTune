import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/core/theme/noc_palette.dart';
import 'package:noctune/core/theme/noc_theme.dart';
import 'package:noctune/third_party/mornye/glass_press.dart';
import 'package:noctune/third_party/mornye/zoom_route.dart';

void main() {
  const card = Rect.fromLTWH(40, 200, 200, 260);

  Widget app({bool still = false}) => MaterialApp(
    theme: buildNocTheme(Brightness.dark, NocAccent.red),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: still),
      child: child!,
    ),
    home: Stack(
      children: [
        Positioned.fromRect(
          rect: card,
          child: Builder(
            builder: (context) => GestureDetector(
              onTap: () => pushFromCard<void>(
                context,
                cardRadius: 12,
                builder: (_) =>
                    const Material(key: ValueKey('page'), child: Text('Page')),
              ),
              child: const ColoredBox(color: Colors.red),
            ),
          ),
        ),
      ],
    ),
  );

  Rect page(WidgetTester tester) =>
      tester.getRect(find.byKey(const ValueKey('page')));

  testWidgets('a page grows out of its card and shrinks back onto it', (
    tester,
  ) async {
    await tester.pumpWidget(app());
    await tester.tapAt(card.center);
    await tester.pump();
    await tester.pump();
    final screen = Offset.zero & tester.view.physicalSize / 3;
    expect(page(tester).left, closeTo(card.left, 1));
    expect(page(tester).top, closeTo(card.top, 1));
    expect(page(tester).width, closeTo(card.width, 1));

    var width = page(tester).width;
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(page(tester).width, greaterThan(width));
      width = page(tester).width;
    }
    await tester.pumpAndSettle();
    expect(page(tester), screen);

    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    expect(page(tester).width, lessThan(screen.width));
    await tester.pumpAndSettle();
    expect(find.text('Page'), findsNothing);
  });

  testWidgets('a swipe from the edge closes the page, a short one does not', (
    tester,
  ) async {
    await tester.pumpWidget(app());
    await tester.tapAt(card.center);
    await tester.pumpAndSettle();

    await tester.timedDragFrom(
      const Offset(5, 300),
      const Offset(150, 0),
      const Duration(seconds: 1),
    );
    await tester.pumpAndSettle();
    expect(find.text('Page'), findsOneWidget);

    await tester.timedDragFrom(
      const Offset(5, 300),
      const Offset(600, 0),
      const Duration(seconds: 1),
    );
    await tester.pumpAndSettle();
    expect(find.text('Page'), findsNothing);
  });

  testWidgets('with reduced motion the page is there at once', (tester) async {
    await tester.pumpWidget(app(still: true));
    await tester.tapAt(card.center);
    await tester.pump();
    await tester.pump();
    await tester.pump();
    expect(page(tester).size, tester.view.physicalSize / 3);
  });

  testWidgets('a glass button swells under the finger and settles again', (
    tester,
  ) async {
    var taps = 0;
    await tester.pumpWidget(
      Center(
        child: MornyeGlassPress(
          radius: 22,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => taps++,
            child: const SizedBox.square(key: ValueKey('b'), dimension: 44),
          ),
        ),
      ),
    );
    double width() => tester.getRect(find.byKey(const ValueKey('b'))).width;

    final finger = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('b'))),
    );
    await tester.pumpAndSettle();
    expect(width(), greaterThan(47));
    await finger.up();
    await tester.pumpAndSettle();
    expect(width(), 44);
    expect(taps, 1);
    expect(tester.hasRunningAnimations, isFalse);
  });
}
