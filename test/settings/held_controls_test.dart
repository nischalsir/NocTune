import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/third_party/mornye/slider.dart';

import 'harness.dart';

void main() {
  // Without shaders there is no lens: the thumb itself swells.
  testWidgets('a held slider swells under the finger and settles again', (
    tester,
  ) async {
    final app = SettingsHarness();
    var value = .5;
    await app.pump(
      tester,
      Scaffold(
        body: StatefulBuilder(
          builder: (context, setState) => MornyeSlider(
            value: value,
            onChanged: (next) => setState(() => value = next),
          ),
        ),
      ),
    );
    double thumb() => tester
        .getSize(
          find.descendant(
            of: find.byType(MornyeSlider),
            matching: find.byWidgetPredicate(
              (widget) =>
                  widget is DecoratedBox &&
                  widget.decoration is BoxDecoration &&
                  (widget.decoration as BoxDecoration).color == Colors.white,
            ),
          ),
        )
        .width;
    expect(thumb(), MornyeSlider.thumbLength);
    final finger = await tester.startGesture(
      tester.getCenter(find.byType(MornyeSlider)),
    );
    await finger.moveBy(const Offset(30, 0));
    await finger.moveBy(const Offset(30, 0));
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 400));
    expect(thumb(), greaterThan(MornyeSlider.thumbLength * 1.1));
    await finger.up();
    await tester.pumpAndSettle();
    expect(thumb(), MornyeSlider.thumbLength);
  }, skip: ImageFilter.isShaderFilterSupported);
}
