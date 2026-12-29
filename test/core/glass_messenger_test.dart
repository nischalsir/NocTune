import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/app/providers.dart';
import 'package:noctune/core/theme/noc_palette.dart';
import 'package:noctune/core/theme/noc_theme.dart';
import 'package:noctune/third_party/mornye/glass_messenger.dart';
import 'package:noctune/third_party/spotiflac/mornye_chrome.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('every message is on glass, one at a time', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    late BuildContext page;
    var undone = 0;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [sharedPreferencesProvider.overrideWithValue(preferences)],
        child: MaterialApp(
          theme: buildNocTheme(Brightness.dark, NocAccent.red),
          builder: (_, child) => GlassMessenger(child: child!),
          home: Scaffold(
            body: Builder(
              builder: (context) {
                page = context;
                return const SizedBox.expand();
              },
            ),
          ),
        ),
      ),
    );
    void show(String text, {SnackBarAction? action}) =>
        ScaffoldMessenger.of(page)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(text), action: action));

    show('First');
    await tester.pumpAndSettle();
    expect(
      find.ancestor(
        of: find.text('First'),
        matching: find.byType(MornyeGlassPanel),
      ),
      findsOneWidget,
    );

    show(
      'Second',
      action: SnackBarAction(label: 'Undo', onPressed: () => undone++),
    );
    await tester.pumpAndSettle();
    expect(find.text('First'), findsNothing);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(undone, 1);
    expect(find.text('Second'), findsNothing);

    show('Third');
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.text('Third'), findsNothing);

    show('Fourth');
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('Fourth'), findsNothing);
  });
}
