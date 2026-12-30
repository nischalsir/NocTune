import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/core/theme/app_look.dart';
import 'package:noctune/core/theme/noc_palette.dart';
import 'package:noctune/core/theme/noc_theme.dart';
import 'package:noctune/core/widgets/noc_dialog.dart';
import 'package:noctune/core/widgets/pill_button.dart';
import 'package:noctune/app/providers.dart';
import 'package:noctune/third_party/mornye/context_menu.dart';
import 'package:noctune/third_party/mornye/glass_messenger.dart';
import 'package:noctune/third_party/mornye/material/look_icon.dart';
import 'package:noctune/third_party/mornye/material/material_look_theme.dart';
import 'package:noctune/third_party/mornye/slider.dart';
import 'package:noctune/third_party/mornye/switch.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _material = MaterialLookTheme.build(
  Brightness.dark,
  wallpaper: null,
  seed: const Color(0xFFBA1A1A),
  pureBlack: false,
  softLight: false,
  fontFamily: null,
);
final _glass = appNocTheme(Brightness.dark, NocAccent.red);

void main() {
  late BuildContext page;

  Future<void> pump(WidgetTester tester, ThemeData theme, Widget child) async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [sharedPreferencesProvider.overrideWithValue(preferences)],
        child: MaterialApp(
          theme: theme,
          builder: (_, child) => GlassMessenger(child: child!),
          home: Scaffold(
            body: Builder(
              builder: (context) {
                page = context;
                return Center(child: child);
              },
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('a menu is a sheet, and gives back what was picked', (
    tester,
  ) async {
    await pump(tester, _material, const SizedBox());
    final picked = showMornyeContextMenu<String>(
      context: page,
      builder: (context) => MornyeContextMenu(
        quickActions: [
          MornyeMenuAction(
            icon: CupertinoIcons.share,
            label: 'Share',
            onPressed: () => Navigator.pop(context, 'share'),
          ),
        ],
        groups: [
          [
            MornyeMenuAction(
              icon: CupertinoIcons.trash,
              label: 'Delete',
              destructive: true,
              onPressed: () => Navigator.pop(context, 'delete'),
            ),
          ],
        ],
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(find.text('Share'), findsOneWidget);
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(await picked, 'delete');
    expect(find.byType(BottomSheet), findsNothing);
  });

  test('a container Android turned round is turned back', () {
    // As Android 17 gives them for a dark page.
    const light = Color(0xFFF7CA8D);
    const brown = Color(0xFF604211);
    const red = Color(0xFF76453E);
    const pink = Color(0xFFFFDBD6);
    final scheme = MaterialLookTheme.wallpaperScheme(Brightness.dark, const {
      'primary': Color(0xFFFFB4A9),
      'primary_container': red,
      'on_primary_container': pink,
      'tertiary_container': light,
      'on_tertiary_container': brown,
    });
    expect(scheme.tertiaryContainer, brown);
    expect(scheme.onTertiaryContainer, light);
    expect(scheme.primaryContainer, red);
    expect(scheme.onPrimaryContainer, pink);
  });

  testWidgets('dialogs and messages open and close', (tester) async {
    await pump(tester, _material, const SizedBox());
    final answer = showNocDialog<bool>(
      page,
      builder: (context) => NocDialogCard(
        title: 'Delete?',
        actions: [
          PillButton(
            label: 'Yes',
            filled: true,
            onTap: () => Navigator.pop(context, true),
          ),
        ],
        children: const [Text('It is gone for good.')],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Yes'));
    await tester.pumpAndSettle();
    expect(await answer, isTrue);
    expect(find.text('Delete?'), findsNothing);

    ScaffoldMessenger.of(page)
      ..showSnackBar(const SnackBar(content: Text('First')))
      ..showSnackBar(const SnackBar(content: Text('Second')));
    await tester.pumpAndSettle();
    expect(find.text('First'), findsNothing);
    expect(find.text('Second'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('Second'), findsNothing);
  });

  testWidgets('each look has its own controls and icons', (tester) async {
    Widget controls() => Column(
      children: [
        const LookIcon(CupertinoIcons.heart_fill),
        MornyeSwitch(value: true, onChanged: (_) {}),
        MornyeSlider(value: .5, onChanged: (_) {}),
      ],
    );
    IconData? icon() => tester
        .widget<Icon>(
          find.descendant(
            of: find.byType(LookIcon),
            matching: find.byType(Icon),
          ),
        )
        .icon;

    await pump(tester, _glass, controls());
    expect(icon(), CupertinoIcons.heart_fill);
    expect(find.byType(Switch), findsNothing);

    await pump(tester, _material, controls());
    await tester.pumpAndSettle();
    expect(icon()?.fontFamily, 'Material Symbols Rounded');
    expect(find.byType(Switch), findsOneWidget);
    expect(find.byType(Slider), findsOneWidget);
  });

  test('only a new install opens in Material', () async {
    Future<String?> lookOf(Map<String, Object> kept) async {
      SharedPreferences.setMockInitialValues(kept);
      final preferences = await SharedPreferences.getInstance();
      await settleFirstLook(preferences);
      return preferences.getString('theme_style');
    }

    expect(await lookOf({}), 'material');
    expect(await lookOf({'welcome_seen': true}), 'glass');
    expect(await lookOf({'theme_style': 'material'}), 'material');
    expect(await lookOf({'theme_style': 'glass'}), 'glass');
  });

  test('pure black is black, and the seed changes the colours', () {
    ThemeData build(int seed, {bool pureBlack = false}) =>
        MaterialLookTheme.build(
          Brightness.dark,
          wallpaper: null,
          seed: Color(seed),
          pureBlack: pureBlack,
          softLight: false,
          fontFamily: null,
        );
    expect(
      build(0xFFBA1A1A, pureBlack: true).colorScheme.surface,
      Colors.black,
    );
    expect(build(0xFFBA1A1A).colorScheme.surface, isNot(Colors.black));
    expect(
      build(0xFFBA1A1A).colorScheme.primary,
      isNot(build(0xFF0061A4).colorScheme.primary),
    );
  });
}
