// From Mornye (test/holiday_snow_test.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE and COPYING. Changed for NocTune:
// the looks, the settings and the season are NocTune's.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/app/providers.dart';
import 'package:noctune/core/theme/noc_palette.dart';
import 'package:noctune/core/theme/noc_theme.dart';
import 'package:noctune/core/widgets/light_effects.dart';
import 'package:noctune/third_party/mornye/material/holiday_snow.dart';
import 'package:noctune/third_party/mornye/material/material_look_theme.dart';
import 'package:noctune/third_party/mornye/seasonal_decoration.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _flakes = find.byWidgetPredicate(
  (widget) => widget is CustomPaint && widget.painter is SnowPainter,
);
final _bank = find.byKey(const ValueKey('snow-bank'));
final _clumps = find.byKey(const ValueKey('snow-clumps'));
const _shape = ValueKey('shape');

/// A list that fills the page, as a tab or a page opened over it shows.
class _Page extends StatefulWidget {
  const _Page({this.onTap});

  final VoidCallback? onTap;

  @override
  State<_Page> createState() => _PageState();
}

class _PageState extends State<_Page> {
  @override
  Widget build(BuildContext context) => Scaffold(
    body: ListView(
      children: [
        TextButton(onPressed: widget.onTap, child: const Text('Play')),
        for (var i = 0; i < 40; i++) SizedBox(height: 48, child: Text('$i')),
      ],
    ),
  );
}

/// A tab's own page under a floating shape, as the shell lays them out.
Widget _app({
  required bool falling,
  GlobalKey<NavigatorState>? pages,
  VoidCallback? onTap,
}) => MaterialApp(
  scrollBehavior: const SnowyScrollBehavior(),
  builder: (context, child) =>
      Snowfall(falling: falling, color: Colors.white, child: child!),
  home: Scaffold(
    body: Stack(
      fit: StackFit.expand,
      children: [
        Navigator(
          key: pages,
          onGenerateInitialRoutes: (_, _) => [
            MaterialPageRoute<void>(
              builder: (_) => SnowPage(child: _Page(onTap: onTap)),
            ),
          ],
        ),
        const Positioned(
          left: 12,
          right: 12,
          bottom: 16,
          child: SnowLedge(
            key: _shape,
            radius: 20,
            child: SizedBox(height: 64, child: ColoredBox(color: Colors.grey)),
          ),
        ),
      ],
    ),
  ),
);

final _material = MaterialLookTheme.build(
  Brightness.dark,
  wallpaper: null,
  seed: Colors.teal,
  pureBlack: false,
  softLight: false,
  fontFamily: null,
);

/// [HolidaySnow] on [today] with the switch [on].
Future<Widget> _holiday({
  DateTime? today,
  bool on = true,
  ThemeData? theme,
  bool reducedMotion = false,
}) async {
  SharedPreferences.setMockInitialValues({holidaySnowOption.key: on});
  final preferences = await SharedPreferences.getInstance();
  return ProviderScope(
    // A new app each time: a scope keeps the settings it started with.
    key: UniqueKey(),
    overrides: [
      seasonalTodayProvider.overrideWithValue(today ?? DateTime(2026, 12, 24)),
      sharedPreferencesProvider.overrideWithValue(preferences),
    ],
    child: MaterialApp(
      theme: theme ?? _material,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: reducedMotion),
        child: HolidaySnow(child: child!),
      ),
      home: const SizedBox.shrink(),
    ),
  );
}

bool _falls(WidgetTester tester) =>
    tester.widget<Snowfall>(find.byType(Snowfall)).falling;

void _phone(WidgetTester tester) {
  tester.view
    ..physicalSize = const Size(411, 860)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

/// Lets [seconds] pass in steps the snowfall takes whole.
Future<void> _run(WidgetTester tester, double seconds) async {
  for (var i = 0; i < (seconds * 10).round(); i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  testWidgets('a covered bank asks for no frames and melts once uncovered', (
    tester,
  ) async {
    _phone(tester);
    final pages = GlobalKey<NavigatorState>();
    await tester.pumpWidget(_app(falling: true, pages: pages));
    await _run(tester, 10);
    expect(_bank, paints..path());

    final root = tester.state<NavigatorState>(find.byType(Navigator).first);
    pages.currentState!.push(
      MaterialPageRoute<void>(builder: (_) => const _Page()),
    );
    root.push(
      PageRouteBuilder<void>(
        transitionDuration: Duration.zero,
        reverseTransitionDuration: Duration.zero,
        pageBuilder: (_, _, _) => const Scaffold(),
      ),
    );
    await _run(tester, 1);
    expect(tester.binding.hasScheduledFrame, isFalse);

    // Back on a page without snow what is left melts, untouched.
    root.pop();
    await tester.pump();
    expect(_bank, paints..path());
    expect(tester.binding.hasScheduledFrame, isTrue);
    await _run(tester, 10);
    expect(_bank, paintsNothing);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  test('the season runs from 15 December over New Year to 7 January', () {
    expect(winterHolidayOn(DateTime(2026, 12, 14)), isFalse);
    expect(winterHolidayOn(DateTime(2026, 12, 15)), isTrue);
    expect(winterHolidayOn(DateTime(2026, 12, 31, 23, 59)), isTrue);
    expect(winterHolidayOn(DateTime(2027)), isTrue);
    expect(winterHolidayOn(DateTime(2027, 1, 7, 23)), isTrue);
    expect(winterHolidayOn(DateTime(2027, 1, 8)), isFalse);
    expect(winterHolidayOn(DateTime(2027, 6, 20)), isFalse);
  });

  testWidgets('it snows in season with the switch on', (tester) async {
    await tester.pumpWidget(await _holiday());
    expect(_falls(tester), isTrue);

    await tester.pumpWidget(await _holiday(today: DateTime(2027, 1, 8)));
    expect(_falls(tester), isFalse);

    await tester.pumpWidget(await _holiday(on: false));
    expect(_falls(tester), isFalse);
  });

  testWidgets('it does not snow with reduced motion or in the Glass look', (
    tester,
  ) async {
    await tester.pumpWidget(await _holiday(reducedMotion: true));
    expect(_falls(tester), isFalse);

    await tester.pumpWidget(
      await _holiday(
        theme: buildNocTheme(Brightness.dark, NocAccent.values.first),
      ),
    );
    expect(_falls(tester), isFalse);
  });

  testWidgets('with lighter effects few flakes fall, and not for long', (
    tester,
  ) async {
    _phone(tester);
    await tester.pumpWidget(LightEffects(on: true, child: _app(falling: true)));
    await _run(tester, 1);
    final painter = tester.widget<CustomPaint>(_flakes).painter! as SnowPainter;
    expect(painter.flakeLimit, 16);
    await _run(tester, 5);
    expect(tester.binding.hasScheduledFrame, isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('out of season nothing is drawn and no frame is asked for', (
    tester,
  ) async {
    _phone(tester);
    await tester.pumpWidget(_app(falling: false));
    await tester.pump(const Duration(seconds: 1));

    expect(_flakes, findsNothing);
    expect(_bank, findsNothing);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('switching the snow on keeps the page as it was', (tester) async {
    _phone(tester);
    await tester.pumpWidget(_app(falling: false));
    final page = tester.state(find.byType(_Page));
    await tester.drag(find.byType(ListView), const Offset(0, -300));
    await tester.pump();
    final list = tester.state<ScrollableState>(find.byType(Scrollable));
    final scrolled = list.position.pixels;
    expect(scrolled, greaterThan(200));

    await tester.pumpWidget(_app(falling: true));
    await _run(tester, 1);

    expect(_flakes, findsOneWidget);
    expect(tester.state(find.byType(_Page)), same(page));
    expect(tester.state<ScrollableState>(find.byType(Scrollable)), same(list));
    expect(list.position.pixels, scrolled);
  });

  testWidgets('a tap reaches the page through the snow', (tester) async {
    _phone(tester);
    var taps = 0;
    await tester.pumpWidget(_app(falling: true, onTap: () => taps++));
    await _run(tester, 1);

    await tester.tap(find.text('Play'));

    expect(taps, 1);
  });

  testWidgets('a barely visible flake cannot leave a full bank at launch', (
    tester,
  ) async {
    _phone(tester);
    await tester.pumpWidget(_app(falling: true));
    // The first flakes reach this ledge during the initial fade.
    await _run(tester, 0.4);
    expect(_flakes, paints..circle());
    expect(_bank, paintsNothing);
    await _run(tester, 3);
    expect(_bank, paints..path());
  });

  testWidgets('snow lies on a shape, and a page opened over the tab has '
      'none: there it melts, and it returns with the tab', (tester) async {
    _phone(tester);
    final pages = GlobalKey<NavigatorState>();
    await tester.pumpWidget(_app(falling: true, pages: pages));
    expect(_bank, paintsNothing);

    await _run(tester, 10);
    expect(_flakes, findsOneWidget);
    expect(_bank, paints..path());

    pages.currentState!.push(
      MaterialPageRoute<void>(builder: (_) => const _Page()),
    );
    await _run(tester, 1);
    expect(_flakes, findsNothing);
    expect(_bank, paints..path(), reason: 'it melts little by little');

    await _run(tester, 10);
    expect(_bank, paintsNothing);
    expect(tester.binding.hasScheduledFrame, isFalse);

    pages.currentState!.pop();
    await _run(tester, 10);
    expect(_flakes, findsOneWidget);
    expect(_bank, paints..path());
  });

  testWidgets('a finger along the shape sweeps its snow off, and a pull up '
      'drops all of it', (tester) async {
    _phone(tester);
    await tester.pumpWidget(_app(falling: true));
    await _run(tester, 10);
    expect(_clumps, paintsNothing);

    final shape = tester.getRect(find.byKey(_shape));
    final finger = await tester.startGesture(
      shape.centerLeft + const Offset(40, 0),
    );
    for (var i = 0; i < 6; i++) {
      await finger.moveBy(const Offset(20, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(_clumps, paints..circle());
    expect(_bank, paints..path(), reason: 'the rest of the bank stays');
    await finger.up();
    await _run(tester, 2);
    expect(_clumps, paintsNothing);

    final pull = await tester.startGesture(shape.center);
    await pull.moveBy(const Offset(0, -30));
    expect(_bank, paintsNothing);
    await tester.pump(const Duration(milliseconds: 16));
    expect(_clumps, paints..circle());
    await pull.up();
  });

  testWidgets('left alone the snow stops and keeps what lies, and a touch '
      'starts it again', (tester) async {
    _phone(tester);
    await tester.pumpWidget(_app(falling: true));
    await _run(tester, Snowfall.settleAfter.inSeconds + 4);

    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(_bank, paints..path());

    await tester.tapAt(const Offset(200, 300));
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isTrue);
  });
}
