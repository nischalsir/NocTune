import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/features/extensions/extension_models.dart';
import 'package:noctune/features/search/feed/explore.dart';
import 'package:noctune/features/search/feed/feed_wall.dart';

void main() {
  Future<List<Rect>> covers(WidgetTester tester) async => [
    for (final element
        in find
            .descendant(
              of: find.byType(Flow),
              matching: find.byWidgetPredicate(
                (widget) =>
                    widget is RepaintBoundary &&
                    widget.child is! RepaintBoundary,
              ),
            )
            .evaluate())
      if (element.renderObject case final RenderBox box when box.hasSize)
        if (box.localToGlobal(Offset.zero) case final at
            when box.size == const Size.square(116))
          at & box.size,
  ];

  Future<void> pump(WidgetTester tester, {bool still = false}) async {
    tester.view
      ..physicalSize = const Size(390, 844)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: still),
          child: child!,
        ),
        home: Scaffold(
          body: CustomScrollView(
            slivers: [
              FeedWall(
                title: 'Recommended for You',
                edge: 16,
                pieces: [
                  for (var i = 0; i < 8; i++)
                    WallPiece(
                      item: ExploreItem(
                        ExtensionTrackResult(
                          id: '$i',
                          title: 'Song $i',
                          artist: '',
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 34));
  }

  Map<double, double> rows(List<Rect> covers) {
    final rows = <double, double>{};
    for (final cover in covers) {
      if (cover.left > 100 && cover.left < 250) {
        rows.putIfAbsent(cover.top, () => cover.left);
      }
    }
    return rows;
  }

  testWidgets('the rows of covers drift right, left and right', (tester) async {
    await pump(tester);
    final before = rows(await covers(tester));
    for (var frame = 0; frame < 30; frame++) {
      await tester.pump(const Duration(milliseconds: 34));
    }
    final after = await covers(tester);

    final tops = before.keys.where((top) => top > -116).toList()..sort();
    expect(tops.length, greaterThanOrEqualTo(3));
    for (final (row, top) in tops.take(3).indexed) {
      final moved = [
        for (final cover in after)
          if (cover.top == top) cover.left - before[top]!,
      ].reduce((a, b) => a.abs() < b.abs() ? a : b);
      expect(moved, row.isEven ? greaterThan(5) : lessThan(-5));
    }
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a row never runs out of covers', (tester) async {
    await pump(tester);
    const gap = 8.0;
    // Once all the way round, and a little more.
    for (var frame = 0; frame < 80; frame++) {
      await tester.pump(const Duration(milliseconds: 500));
      final rows = <double, List<double>>{};
      for (final cover in await covers(tester)) {
        // Those out of sight are not painted, and stand at the corner.
        if (cover.topLeft != Offset.zero) {
          (rows[cover.top] ??= []).add(cover.left);
        }
      }
      for (final row in rows.values) {
        row.sort();
        expect(row.first, lessThanOrEqualTo(gap));
        expect(row.last + 116, greaterThanOrEqualTo(390 - gap));
        for (var i = 1; i < row.length; i++) {
          expect(row[i] - row[i - 1], moreOrLessEquals(116 + gap));
        }
      }
    }
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('they stand still without animations', (tester) async {
    await pump(tester, still: true);
    final before = await covers(tester);
    await tester.pump(const Duration(seconds: 2));
    expect(await covers(tester), before);
  });
}
