import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/data/models/track.dart';
import 'package:noctune/data/repositories/library_repository.dart';
import 'package:noctune/features/settings/pages/statistics_page.dart';
import 'package:noctune/features/settings/statistics/listening_bars.dart';
import 'package:noctune/features/settings/statistics/listening_chart.dart';
import 'package:noctune/third_party/mornye/rewind/rewind_card.dart';
import 'package:noctune/third_party/mornye/rewind/rewind_history.dart';
import 'package:noctune/third_party/mornye/rewind/rewind_story.dart';

import 'harness.dart';

Track _track(int id, String title, String artist) => Track(
  id: id,
  uri: '/music/$id.flac',
  fileName: '$id.flac',
  folder: '/music',
  title: title,
  artist: artist,
  album: 'Album of $artist',
  duration: const Duration(minutes: 3),
  dateAdded: DateTime(2026),
  dateModified: DateTime(2026),
);

final _library = [
  _track(1, 'One', 'Ada'),
  _track(2, 'Two', 'Ben'),
  _track(3, 'Three', 'Cleo'),
];

class _Repository extends FakeRepository {
  @override
  Future<List<Track>> tracks({
    TrackSort sort = TrackSort.title,
    bool ascending = true,
  }) async => _library;

  @override
  Future<Map<int, Duration>> listenedPerPlay() async => const {};
}

class _Handler extends FakeHandler {
  @override
  // ignore: overridden_fields
  final playbackState = BaseAudioHandler().playbackState;

  @override
  Future<void> pause() async {}
}

class _Harness extends SettingsHarness {
  _Harness() : super(kept: const {'theme_style': 'material'});

  @override
  // ignore: overridden_fields
  final _Repository repository = _Repository();
  @override
  // ignore: overridden_fields
  final _Handler handler = _Handler();
}

const _minute = 60000;

ListeningDayRow _day(String day, String title, int minutes) => ListeningDayRow(
  day,
  ListeningTrack(key: title.hashCode, title: title, artist: 'Ada', album: ''),
  minutes * _minute,
  1,
);

void main() {
  group('the chart', () {
    final today = DateTime(2026, 5, 20);
    final rows = [
      _day('2026-04-02', 'Old', 30),
      _day('2026-05-03', 'One', 5),
      _day('2026-05-03', 'Two', 9),
      _day('2026-05-19', 'One', 4),
      _day('2026-05-20', 'One', 6),
    ];

    test('has a bar and a most played song for every day', () {
      final chart = listeningChartOf(rows, ListeningWindow.week(today), today);
      expect(chart.summary.milliseconds, 10 * _minute);
      expect(
        {for (final bar in chart.mostPlayed.entries) bar.key: bar.value.title},
        {5: 'One', 6: 'One'},
      );
      expect(chart.firstDay, DateTime(2026, 4, 2));
      // Nothing was heard in the week before, which the record does cover.
      expect(chart.beforeMilliseconds, 0);
    });

    test('compares a month that goes on with as much of the last one', () {
      final chart = listeningChartOf(
        rows,
        ListeningWindow.month(2026, 5),
        today,
      );
      expect(chart.mostPlayed[2]!.title, 'Two');
      // The record begins within the month before.
      expect(chart.beforeMilliseconds, isNull);
      final year = listeningChartOf(rows, ListeningWindow.year(2026), today);
      expect(year.mostPlayed.keys, [3, 4]);
      expect(year.summary.milliseconds, 54 * _minute);
    });

    test('is empty without a record', () {
      final chart = listeningChartOf([], ListeningWindow.week(today), today);
      expect(chart.firstDay, isNull);
      expect(chart.hasRewind, isFalse);
    });
  });

  group('the page', () {
    late SettingsHarness app;
    setUp(() {
      app = _Harness();
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      for (final channel in const [
        'com.ryanheise.just_audio.methods',
        'com.ryanheise.audio_session',
        'com.ryanheise.android_audio_manager',
      ]) {
        messenger.setMockMethodCallHandler(
          MethodChannel(channel),
          (call) async => throw PlatformException(code: 'none'),
        );
      }
    });

    Future<void> frames(WidgetTester tester, [int count = 40]) async {
      for (var i = 0; i < count; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    Future<void> open(WidgetTester tester) async {
      await app.pump(
        tester,
        const StatisticsPage(),
        tracks: _library,
        settle: false,
      );
      await frames(tester);
    }

    void listen({int days = 6}) {
      final now = DateTime.now();
      app.repository.plays = [
        for (var day = 0; day < days; day++)
          for (var i = 0; i < 5; i++)
            (
              trackId: 1 + (i * i + day) % 3,
              at: DateTime(now.year, now.month, now.day - day, 0, i),
            ),
      ];
    }

    testWidgets('waits for the first bar, and says when recording is off', (
      tester,
    ) async {
      await open(tester);
      expect(find.text('Nothing played yet'), findsOneWidget);
      expect(find.byType(ListeningBars), findsNothing);
      expect(find.text('Clear listening history'), findsNothing);
      await tester.tap(find.text('Record listening'));
      await frames(tester);
      expect(find.text('Recording is off'), findsOneWidget);
      expect(app.preferences.getBool('record_listening'), isFalse);
      await tester.tap(find.text('Turn on recording'));
      await frames(tester);
      expect(app.preferences.getBool('record_listening'), isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a day tapped shows its own time, and closes again', (
      tester,
    ) async {
      listen();
      await open(tester);
      expect(find.text('Last 7 days'), findsOneWidget);
      final bars = tester.getRect(find.byType(ListeningBars));
      await tester.tapAt(
        Offset(bars.left + bars.width * .93, bars.bottom - 60),
      );
      await frames(tester);
      expect(find.text('Last 7 days'), findsNothing);
      expect(find.textContaining('Mostly'), findsOneWidget);
      await tester.tap(find.byTooltip('Show the whole period'));
      await frames(tester);
      expect(find.text('Last 7 days'), findsOneWidget);

      await tester.tap(find.text('${DateTime.now().year}'));
      await frames(tester);
      expect(find.text('This year'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a top song plays, and clearing asks first', (tester) async {
      listen();
      await open(tester);
      await tester.dragFrom(const Offset(200, 700), const Offset(0, -560));
      await frames(tester);
      await tester.ensureVisible(find.text('Two').last);
      await frames(tester);
      await tester.tap(find.text('Two').last);
      await frames(tester, 5);
      expect(app.handler.played![app.handler.playedIndex ?? 0].title, 'Two');

      await tester.dragFrom(const Offset(200, 700), const Offset(0, -600));
      await frames(tester);
      await tester.ensureVisible(find.text('Clear listening history'));
      await frames(tester);
      await tester.tap(find.text('Clear listening history'));
      await frames(tester, 15);
      await tester.tap(find.text('Clear history'));
      await frames(tester, 15);
      expect(app.repository.historyCleared, 1);
      await frames(tester, 100);
      expect(tester.takeException(), isNull);
    });

    testWidgets('its Rewind tells the story to its last page', (tester) async {
      listen(days: 8);
      await open(tester);
      await tester.dragFrom(const Offset(200, 700), const Offset(0, -300));
      await frames(tester);
      await tester.tap(find.byType(RewindCard).first);
      await frames(tester);
      expect(find.byType(ListeningRewindScreen), findsOneWidget);
      for (var i = 0; i < 14; i++) {
        if (find.byTooltip('Play').evaluate().isNotEmpty) break;
        await tester.tapAt(const Offset(330, 500));
        await frames(tester, 20);
      }
      expect(find.text('Share'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('Close'));
      await frames(tester, 60);
      expect(find.byType(ListeningRewindScreen), findsNothing);
    });

    testWidgets('fits a wide, large-lettered window', (tester) async {
      listen();
      tester.view.physicalSize = const Size(844, 390);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await open(tester);
      expect(tester.takeException(), isNull);
    });
  });
}
