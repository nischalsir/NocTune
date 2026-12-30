import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/third_party/mornye/onboarding/onboarding_flow.dart';
import 'package:noctune/third_party/mornye/onboarding/onboarding_look.dart';
import 'package:noctune/third_party/mornye/onboarding/onboarding_step.dart';

class _Setup implements OnboardingSetup {
  final pages = <OnboardingPage>[];

  @override
  List<SetupTicket> get tickets => const [];
  @override
  bool isAllowed(SetupTicket ticket) => true;
  @override
  Future<void> allow(SetupTicket ticket) async {}
  @override
  String? get folder => 'NocTune';
  @override
  bool get folderIsOwnChoice => false;
  @override
  Future<void> chooseFolder() async {}
  @override
  Future<void> useDefaultFolder() async {}
  @override
  String get locale => 'system';
  @override
  void chooseLocale(String code) {}
  @override
  bool get backupRestored => false;
  @override
  bool get restoringBackup => false;
  @override
  Future<void> restoreBackup() async {}
  @override
  void rememberPage(OnboardingPage page) => pages.add(page);
}

void main() {
  final kept = <(Color?, ThemeMode)>[];
  setUp(kept.clear);

  OnboardingLook look({Color seed = const Color(0xFFBA1A1A)}) => OnboardingLook(
    seed: seed,
    followsWallpaper: true,
    mode: ThemeMode.system,
    wallpaper: null,
    platform: Brightness.dark,
    keep: (color, mode) => kept.add((color?.seed, mode)),
  );

  Future<void> open(
    WidgetTester tester,
    OnboardingLook? look,
    OnboardingPage first, {
    VoidCallback? onDone,
  }) async {
    tester.view
      ..physicalSize = const Size(412, 892)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: OnboardingFlow(
          setup: _Setup(),
          scheme: const ColorScheme.dark(),
          look: look,
          firstPage: first,
          onDone: onDone ?? () {},
        ),
      ),
    );
    for (var i = 0; i < 120; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  testWidgets('a colour floods the page and is kept', (tester) async {
    final colors = look();
    await open(tester, colors, OnboardingPage.look);
    expect(colors.index, 0);

    await tester.tap(find.bySemanticsLabel('Select accent color 8F74FF'));
    await tester.pump();
    expect(colors.isFlooding, isTrue);
    for (var i = 0; i < 180; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(colors.isFlooding, isFalse);
    expect(kept, [(const Color(0xFF6750A4), ThemeMode.system)]);

    await tester.tap(find.bySemanticsLabel('Light'));
    for (var i = 0; i < 180; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(colors.scheme.brightness, Brightness.light);
    expect(kept.last, (const Color(0xFF6750A4), ThemeMode.light));
  });

  testWidgets('leaving untouched keeps what was set', (tester) async {
    var done = false;
    await open(
      tester,
      look(seed: const Color(0xFF123456)),
      OnboardingPage.ready,
      onDone: () => done = true,
    );
    await tester.tap(find.bySemanticsLabel('Open NocTune'));
    await tester.pump();
    expect(done, isTrue);
    expect(kept, isEmpty);
    for (var i = 0; i < 120; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
  });

  testWidgets('the glass look has no page for colours', (tester) async {
    await open(tester, null, OnboardingPage.library);
    await tester.tap(find.bySemanticsLabel('Next'));
    for (var i = 0; i < 180; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(find.bySemanticsLabel('Open NocTune'), findsOneWidget);
  });
}
