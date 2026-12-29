import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/app/providers.dart';
import 'package:noctune/core/theme/noc_palette.dart';
import 'package:noctune/core/theme/noc_theme.dart';
import 'package:noctune/data/models/track.dart';
import 'package:noctune/features/lyrics/lyrics.dart';
import 'package:noctune/features/lyrics/lyrics_share_screen.dart';
import 'package:noctune/third_party/mornye/action_button.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _track = Track(
  id: 1,
  uri: '/music/a.flac',
  fileName: 'a.flac',
  folder: '/music',
  title: 'Harbour',
  artist: 'Mira',
  duration: const Duration(minutes: 3),
  dateAdded: DateTime(2026),
  dateModified: DateTime(2026),
);

void main() {
  final lyrics = Lyrics([
    for (final (index, text) in const [
      'One',
      '',
      'Two\nZwei',
      'Three',
      'Four',
      'Five',
      'Six',
    ].indexed)
      LyricLine(text, Duration(seconds: index)),
  ], synced: true);

  test('breaks have no row, and a translation has its own', () {
    expect(lyricsShareLines(lyrics).map((line) => line.text), [
      'One',
      'Two',
      'Zwei',
      'Three',
      'Four',
      'Five',
      'Six',
    ]);
    expect(lyricsShareRowOf(lyrics, -1), -1);
    expect(lyricsShareRowOf(lyrics, 1), -1);
    expect(lyricsShareRowOf(lyrics, 2), 1);
    expect(lyricsShareRowOf(lyrics, 3), 3);
  });

  testWidgets('a card quotes the lines chosen, up to five', (tester) async {
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [sharedPreferencesProvider.overrideWithValue(preferences)],
        child: MaterialApp(
          theme: buildNocTheme(Brightness.dark, NocAccent.values.first),
          home: LyricsShareScreen(
            track: _track,
            lines: lyricsShareLines(lyrics),
          ),
        ),
      ),
    );
    await tester.pump();
    Finder onCard(String text) => find.descendant(
      of: find.byType(LyricsShareCard),
      matching: find.text(text),
    );
    bool canShare() =>
        tester
            .widget<MornyeActionButton>(
              find.widgetWithText(MornyeActionButton, 'Share'),
            )
            .onPressed !=
        null;
    expect(canShare(), isFalse);
    expect(find.text('0/5'), findsOneWidget);

    Future<void> choose(String text) async {
      final row = find.text(text).last;
      await tester.ensureVisible(row);
      await tester.pump();
      await tester.tap(row);
      await tester.pump(const Duration(milliseconds: 500));
    }

    for (final text in ['One', 'Two', 'Three', 'Four', 'Five']) {
      await choose(text);
    }
    expect(find.text('5/5'), findsOneWidget);
    expect(onCard('Five'), findsOneWidget);
    expect(canShare(), isTrue);

    await choose('Six');
    expect(find.text('You can share up to 5 lines'), findsOneWidget);
    expect(onCard('Six'), findsNothing);

    await tester.tap(find.text('Style'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Square'));
    await tester.pumpAndSettle();
    final saved = LyricsCardStyle.load(preferences);
    expect(saved.shape, LyricsCardShape.square);
    expect(tester.takeException(), isNull);
  });
}
