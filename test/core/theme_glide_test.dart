import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/core/theme/noc_palette.dart';
import 'package:noctune/core/theme/noc_theme.dart';
import 'package:noctune/core/theme/theme_glide.dart';

void main() {
  ThemeData themed(Color accent) =>
      appNocTheme(Brightness.dark, NocAccent.values.first, coverAccent: accent);

  test(
    'the theme is the same object until something it is made of changes',
    () {
      final red = themed(Colors.red);
      expect(identical(themed(Colors.red), red), isTrue);
      expect(identical(themed(Colors.blue), red), isFalse);
    },
  );

  testWidgets('a new accent glides in a few steps, and hidden pages wait', (
    tester,
  ) async {
    var shown = 0, hidden = 0;
    late Color accent, hiddenAccent;
    final page = Column(
      children: [
        Builder(
          builder: (context) {
            shown++;
            accent = Theme.of(context).colorScheme.primary;
            return const SizedBox();
          },
        ),
        TickerMode(
          enabled: false,
          child: RestingTheme(
            child: Builder(
              builder: (context) {
                hidden++;
                hiddenAccent = Theme.of(context).colorScheme.primary;
                return const SizedBox();
              },
            ),
          ),
        ),
      ],
    );
    Widget app(Color color) => MaterialApp(
      theme: themed(color),
      themeAnimationStyle: AnimationStyle.noAnimation,
      builder: (_, child) => ThemeGlide(child: child!),
      home: page,
    );
    await tester.pumpWidget(app(Colors.red));
    final red = accent;
    expect((shown, hidden), (1, 1));

    await tester.pumpWidget(app(Colors.blue));
    for (var i = 0; i < 27; i++) {
      await tester.pump(const Duration(milliseconds: 8));
    }
    expect(accent, isNot(red), reason: 'on its way');
    expect(accent, isNot(themed(Colors.blue).colorScheme.primary));
    expect(hiddenAccent, red);
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 8));
    }
    expect(accent, themed(Colors.blue).colorScheme.primary);
    expect(shown, lessThanOrEqualTo(1 + ThemeGlide.steps));
    expect(hidden, 1);

    await tester.pump(ThemeGlide.duration);
    expect(hiddenAccent, accent);
    expect(hidden, 2);
  });
}
