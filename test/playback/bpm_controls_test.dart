import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/app/providers.dart';
import 'package:noctune/core/theme/noc_palette.dart';
import 'package:noctune/core/theme/noc_theme.dart';
import 'package:noctune/features/playback/bpm_controls.dart';
import 'package:noctune/features/playback/playback_mapping.dart';
import 'package:noctune/features/playback/song_bpm.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('parts are taken past the intro, and a short song from its start', () {
    expect(bpmPartOffsets(null), [30, 75, 120]);
    expect(bpmPartOffsets(const Duration(seconds: 200)), [40, 90, 150]);
    expect(bpmPartOffsets(const Duration(seconds: 10)), [0]);
  });

  group('the song tempo', () {
    late SharedPreferences preferences;
    double? speed;

    Future<void> pump(WidgetTester tester, {int? measured = 120}) async {
      speed = null;
      SharedPreferences.setMockInitialValues({});
      preferences = await SharedPreferences.getInstance();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(preferences),
            currentMediaItemProvider.overrideWith(
              (ref) => Stream.value(
                const MediaItem(
                  id: 'file:///a.flac',
                  title: 'A',
                  extras: {kTrackIdExtra: 1},
                ),
              ),
            ),
            measuredBpmProvider.overrideWith((ref) => measured),
          ],
          child: MaterialApp(
            theme: buildNocTheme(Brightness.dark, NocAccent.values.first),
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) => BpmControls(
                  speed: speed ?? 1,
                  onSpeed: (value) => setState(() => speed = value),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
    }

    testWidgets('typed or stepped sets the speed', (tester) async {
      await pump(tester);
      expect(find.text('This song is 120 BPM'), findsOneWidget);
      await tester.tap(find.byTooltip('1 BPM faster'));
      await tester.pump();
      expect(speed, closeTo(121 / 120, 1e-9));
      await tester.enterText(find.byType(EditableText), '90');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(speed, 0.75);
    });

    testWidgets('stops at what the speed allows and says so', (tester) async {
      await pump(tester);
      await tester.enterText(find.byType(EditableText), '999');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(find.textContaining('This song can play from'), findsOneWidget);
    });

    testWidgets('is halved or doubled where it was measured wrong', (
      tester,
    ) async {
      await pump(tester);
      await tester.tap(find.text('÷2'));
      await tester.pump();
      expect(find.text('This song is 60 BPM'), findsOneWidget);
      expect(speed, isNull);
      expect(preferences.getString('song_bpms'), '{"file:///a.flac":60}');
    });

    testWidgets('is tapped where none was found', (tester) async {
      await pump(tester, measured: null);
      expect(find.textContaining('No steady beat'), findsOneWidget);
      var now = Duration.zero;
      debugBeatTapClock = () => now += const Duration(milliseconds: 500);
      addTearDown(() => debugBeatTapClock = null);
      for (var i = 0; i < 4; i++) {
        await tester.tap(find.text(i == 0 ? 'Tap the beat' : 'Keep tapping'));
        await tester.pump();
      }
      expect(find.text('This song is 120 BPM'), findsOneWidget);
    });
  });
}
