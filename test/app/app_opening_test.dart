// After Mornye's test/app_opening_test.dart, https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune's opening.

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/third_party/mornye/app_icon/app_icon_variant.dart';
import 'package:noctune/third_party/mornye/material/app_sliver_header.dart';
import 'package:noctune/third_party/mornye/material/cover_kick.dart';
import 'package:noctune/third_party/mornye/material/material_look_theme.dart';
import 'package:noctune/third_party/mornye/opening/app_opening.dart';
import 'package:noctune/third_party/mornye/opening/opening_beat.dart';
import 'package:noctune/third_party/mornye/opening/opening_keep.dart';
import 'package:noctune/third_party/mornye/opening/opening_places.dart';

const _field = ValueKey('app-opening');
const _phone = Size(400, 800);
const _red = Color(0xFFFF0000);

/// The cover on either side of the icon in the middle.
const _beside = [Offset(92, 400), Offset(308, 400)];

/// Keeps the covers of the last start in memory.
class _Keep extends OpeningKeep {
  _Keep([this.pictures = const []]);

  final List<ui.Image> pictures;
  final saved = <int>[];

  @override
  Future<List<ui.Image>> load({int maxPictures = 12}) async => [
    for (final p in pictures.take(maxPictures)) p.clone(),
  ];

  @override
  Future<void> save(List<ui.Image> pictures) async {
    saved.add(pictures.length);
    for (final picture in pictures) {
      picture.dispose();
    }
  }
}

Future<ui.Image> _picture(WidgetTester tester) async {
  final image = await tester.runAsync(() async {
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawColor(_red, BlendMode.src);
    return recorder.endRecording().toImage(8, 8);
  });
  addTearDown(image!.dispose);
  return image;
}

/// A Home with [covers] squares and a button.
class _Home extends StatelessWidget {
  const _Home({this.covers = 0, this.image, this.onTap, this.hasMusic = true});

  final int covers;
  final ui.Image? image;
  final VoidCallback? onTap;
  final bool hasMusic;

  @override
  Widget build(BuildContext context) => OpeningSpot(
    hasMusic: hasMusic,
    child: Scaffold(
      body: Stack(
        children: [
          for (var i = 0; i < covers; i++)
            Positioned(
              left: 20 + i % 3 * 120,
              top: 120 + i ~/ 3 * 120,
              child: OpeningPicture(
                child: SizedBox.square(
                  dimension: 100,
                  child: RawImage(image: image, fit: BoxFit.cover),
                ),
              ),
            ),
          Positioned(
            left: 100,
            bottom: 40,
            child: FilledButton(onPressed: onTap, child: const Text('Tap')),
          ),
        ],
      ),
    ),
  );
}

Future<void> _open(
  WidgetTester tester,
  Widget home, {
  bool splash = true,
  bool quiet = false,
  bool still = false,
  bool material = false,
  OpeningKeep? keep,
  Future<void>? shown,
}) async {
  tester.view.physicalSize = _phone;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  keep ??= _Keep();
  await tester.pumpWidget(
    MaterialApp(
      theme: !material
          ? null
          : MaterialLookTheme.build(
              Brightness.light,
              wallpaper: null,
              seed: Colors.teal,
              pureBlack: false,
              softLight: false,
              fontFamily: null,
            ),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: still),
        child: AppOpening(
          shown: splash ? shown ?? Future.value() : null,
          onHome: true,
          quiet: quiet,
          page: Colors.white,
          keep: keep!,
          child: child!,
        ),
      ),
      home: home,
    ),
  );
}

/// Frames until the opening is gone, or -1 after five seconds.
Future<int> _frames(WidgetTester tester) async {
  for (var frame = 0; frame < 300; frame++) {
    if (find.byKey(_field).evaluate().isEmpty) return frame;
    await tester.pump(const Duration(milliseconds: 16));
  }
  return -1;
}

Future<void> _pass(WidgetTester tester, int milliseconds) async {
  for (var at = 0; at < milliseconds; at += 16) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

/// The colour of what the app shows at [at].
Future<Color> _colorAt(WidgetTester tester, Offset at) async {
  final layer = tester.binding.renderViews.first.debugLayer! as OffsetLayer;
  final data = await tester.runAsync(() async {
    final image = await layer.toImage(Offset.zero & _phone);
    final bytes = await image.toByteData();
    image.dispose();
    return bytes;
  });
  final start = (at.dy.toInt() * _phone.width.toInt() + at.dx.toInt()) * 4;
  return Color.fromARGB(
    data!.getUint8(start + 3),
    data.getUint8(start),
    data.getUint8(start + 1),
    data.getUint8(start + 2),
  );
}

/// The Material Home: its head with the app's mark, over covers.
class _MaterialHome extends StatelessWidget {
  const _MaterialHome({this.covers = 0, this.image});

  final int covers;
  final ui.Image? image;

  @override
  Widget build(BuildContext context) => OpeningSpot(
    child: Scaffold(
      body: CoverKickHost(
        child: CustomScrollView(
          slivers: [
            const AppSliverHeader.tabRoot(title: 'Good day', markTitle: 'Home'),
            SliverToBoxAdapter(
              child: Wrap(
                spacing: 20,
                runSpacing: 20,
                children: [
                  for (var i = 0; i < covers; i++)
                    KickedCover(
                      child: SizedBox.square(
                        dimension: 100,
                        child: RawImage(image: image, fit: BoxFit.cover),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('without a splash screen before it the app is there at once', (
    tester,
  ) async {
    await _open(tester, const _Home(), splash: false);
    expect(find.byKey(_field), findsNothing);
  });

  testWidgets('starts once the splash screen is off, or may be', (
    tester,
  ) async {
    const early = Offset(200, 330);
    for (final tells in [true, false]) {
      final shown = Completer<void>();
      await tester.pumpWidget(const SizedBox());
      await _open(tester, const _Home(hasMusic: false), shown: shown.future);
      await _pass(tester, 400);
      expect(await _colorAt(tester, early), AppIconVariant.brand.top);
      if (tells) shown.complete();
      await _pass(tester, tells ? 420 : 560);
      expect(await _colorAt(tester, early), isNot(AppIconVariant.brand.top));
      expect(await _frames(tester), isPositive);
    }
  });

  testWidgets('covers stand beside the icon and fly to the page', (
    tester,
  ) async {
    final image = await _picture(tester);
    final keep = _Keep();
    var taps = 0;
    await _open(
      tester,
      _Home(covers: 9, image: image, onTap: () => taps++),
      keep: keep,
    );
    await _pass(tester, 100);
    // Still loading: the field holds every finger back.
    await tester.tap(find.text('Tap'), warnIfMissed: false);
    expect(taps, 0);

    await _pass(tester, 330);
    expect(await _colorAt(tester, const Offset(20, 20)), AppIconVariant.brand.top);
    for (final at in _beside) {
      final color = await _colorAt(tester, at);
      expect(color.r, greaterThan(.8), reason: '$at');
      expect(color.g, lessThan(.1), reason: '$at');
    }

    // The page takes a finger before the opening is over.
    await _pass(tester, 560);
    expect(find.byKey(_field), findsOneWidget);
    await tester.tap(find.text('Tap'));
    expect(taps, 1);

    expect(await _frames(tester), greaterThan(0));
    expect(keep.saved, [6]);
    expect(image.debugDisposed, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the covers of the last start stand there until Home is', (
    tester,
  ) async {
    final image = await _picture(tester);
    await _open(
      tester,
      const _Home(covers: 9),
      keep: _Keep(List.filled(6, image)),
    );
    await _pass(tester, 700);
    for (final at in _beside) {
      expect((await _colorAt(tester, at)).r, greaterThan(.8), reason: '$at');
    }
    // Home never gets covers: at most 1.2 s, then the icon alone opens.
    expect((await _frames(tester)) * 16, lessThan(1700));
    expect(image.debugDisposed, isFalse);
  });

  testWidgets('the page grows out of the icon without covers', (tester) async {
    double pageWidth() => tester.getRect(find.byType(Navigator)).width;
    await _open(tester, const _Home(hasMusic: false));
    var width = 0.0;
    var least = double.infinity;
    for (var frame = 0; frame < 300; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      if (find.byKey(_field).evaluate().isEmpty) break;
      final next = pageWidth();
      if (next == _phone.width && least == double.infinity) continue;
      least = math.min(least, next);
      expect(next, greaterThanOrEqualTo(width), reason: 'never swings back');
      width = next;
    }
    expect(least, closeTo(144, 8));
    expect(find.byKey(_field), findsNothing);
    expect(pageWidth(), _phone.width);
    expect(tester.takeException(), isNull);
  });

  group('in the Material look', () {
    testWidgets('covers circle the mark and fly to the page', (tester) async {
      final image = await _picture(tester);
      final keep = _Keep();
      await _open(
        tester,
        _MaterialHome(covers: 9, image: image),
        keep: keep,
        material: true,
      );
      await _pass(tester, 430);
      expect(
        await _colorAt(tester, const Offset(20, 20)),
        AppIconVariant.brand.top,
      );
      // The first of the ring stands a little left of the top.
      final first = await _colorAt(tester, const Offset(155, 292));
      expect(first.r, greaterThan(.8));
      expect(first.g, lessThan(.1));

      expect(await _frames(tester), greaterThan(0));
      expect(keep.saved, [8]);
      expect(image.debugDisposed, isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a page without covers opens through a soft shape', (
      tester,
    ) async {
      await _open(tester, const _Home(hasMusic: false), material: true);
      await _pass(tester, 130 + 16 * 33);
      // The page shows in the middle while the field still has the corners.
      expect(
        await _colorAt(tester, const Offset(200, 480)),
        isNot(AppIconVariant.brand.top),
      );
      expect(
        await _colorAt(tester, const Offset(4, 4)),
        isNot(await _colorAt(tester, const Offset(200, 520))),
      );
      expect(await _frames(tester), greaterThan(0));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a change of look releases the page', (tester) async {
      await _open(tester, const _MaterialHome(covers: 9), material: true);
      await _pass(tester, 200);
      expect(find.byKey(_field), findsOneWidget);
      await _open(tester, const _MaterialHome(covers: 9));
      // The theme glides to the other look.
      await _pass(tester, 300);
      expect(find.byKey(_field), findsNothing);
      await tester.pump(const Duration(seconds: 4));
    });
  });

  testWidgets('a dialog that comes first does not hold it up', (tester) async {
    await _open(tester, const _Home(covers: 9));
    final home = tester.element(find.text('Tap'));
    unawaited(
      showDialog<void>(context: home, builder: (_) => const Text('News')),
    );
    expect(await _frames(tester) * 16, lessThan(1500));
    expect(tester.takeException(), isNull);
  });

  testWidgets('says when it is over, so a dialog can wait for it', (
    tester,
  ) async {
    await _open(tester, const _Home(covers: 9));
    var over = false;
    unawaited(AppOpening.ended.then((_) => over = true));
    await tester.pump(const Duration(milliseconds: 16));
    expect(over, isFalse);
    expect(await _frames(tester), isPositive);
    await tester.pump();
    expect(over, isTrue);

    // And at once where there is none.
    await tester.pumpWidget(const SizedBox());
    await _open(tester, const _Home(), splash: false);
    await expectLater(AppOpening.ended, completes);
  });

  testWidgets('covers that were late are kept for the next start', (
    tester,
  ) async {
    final image = await _picture(tester);
    final keep = _Keep();
    await _open(tester, const _Home(covers: 9), keep: keep);
    await _frames(tester);
    await _open(tester, _Home(covers: 9, image: image), keep: keep);
    await tester.pump(const Duration(seconds: 4));
    expect(keep.saved, [6]);
  });

  testWidgets('survives a page that goes while it opens', (tester) async {
    final image = await _picture(tester);
    await _open(tester, _Home(covers: 9, image: image));
    await _pass(tester, 500);
    await _open(tester, const Scaffold(body: Text('Library')));
    expect(await _frames(tester), greaterThan(0));
    expect(tester.takeException(), isNull);
  });

  for (final (name, quiet, still) in [
    ('the first run or a slow phone', true, false),
    ('reduced motion', false, true),
  ]) {
    testWidgets('$name only fades', (tester) async {
      await _open(tester, const _Home(covers: 9), quiet: quiet, still: still);
      expect(await _frames(tester) * 16, inInclusiveRange(300, 450));
    });
  }

  testWidgets('reduced motion during launch releases the page', (tester) async {
    await _open(tester, const _Home(covers: 9));
    await _pass(tester, 200);
    expect(find.byKey(_field), findsOneWidget);
    await _open(tester, const _Home(covers: 9), still: true);
    expect(find.byKey(_field), findsNothing);
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('covers are kept small, in order, and a torn file is none', (
    tester,
  ) async {
    final directory = Directory.systemTemp.createTempSync('opening');
    addTearDown(() => directory.deleteSync(recursive: true));
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => directory.path,
    );
    await tester.runAsync(() async {
      const keep = OpeningKeep();
      expect(await keep.load(), isEmpty);
      Future<ui.Image> plain(Color color) {
        final recorder = ui.PictureRecorder();
        Canvas(recorder).drawColor(color, BlendMode.src);
        return recorder.endRecording().toImage(640, 640);
      }

      await keep.save([
        for (final color in const [_red, Color(0xFF0000FF)]) await plain(color),
      ]);
      final kept = await keep.load();
      expect([for (final picture in kept) picture.width], [192, 192]);
      final last = (await kept.last.toByteData())!;
      expect([for (var i = 0; i < 3; i++) last.getUint8(i)], [0, 0, 255]);

      final file = File('${directory.path}/opening_covers');
      file.writeAsBytesSync(file.readAsBytesSync().sublist(0, 40));
      expect(await keep.load(), isEmpty);
    });
  });

  test("Android's first screen has the same field and plays the same beat", () {
    String read(String name) =>
        File('android/app/src/main/res/$name').readAsStringSync();
    expect(
      read('values/app_icon_colors.xml'),
      contains('app_icon_brand_top">#FF171B2B'),
    );
    expect(AppIconVariant.brand.top, const Color(0xFF171B2B));

    final mark = read('drawable/opening_mark.xml');
    final targets = read('drawable/opening_mark_playing.xml')
        .split('<target ')
        .skip(1);
    expect(targets, hasLength(3));
    for (final target in targets) {
      final name = RegExp('android:name="(.*?)"').firstMatch(target)![1]!;
      final keys = switch (name) {
        'left' => OpeningBeat.left,
        'right' => OpeningBeat.right,
        _ => OpeningBeat.middle,
      };
      final path = RegExp(
        'android:name="$name"\\s+android:pathData="M\\S+?,(\\S+) L\\S+?,(\\S+)"',
      ).firstMatch(mark)!;
      final length = double.parse(path[2]!) - double.parse(path[1]!);
      for (final values in target.split('<propertyValuesHolder ').skip(1)) {
        final end = values.contains('trimPathEnd');
        List<double> all(String key) => [
          for (final match in RegExp('android:$key="(.*?)"').allMatches(values))
            double.parse(match[1]!),
        ];
        final fractions = all('fraction');
        final trims = all('value');
        expect(fractions, hasLength(keys.length));
        // The bars are drawn ten units longer than they show at rest.
        for (final (index, (at, reach)) in keys.indexed) {
          final trim = (10 - reach) / length;
          expect(fractions[index], closeTo(at / OpeningBeat.length, 1e-4));
          expect(trims[index], closeTo(end ? 1 - trim : trim, 1e-4));
        }
      }
    }
  });
}
