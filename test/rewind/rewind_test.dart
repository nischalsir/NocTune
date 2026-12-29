import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/data/models/track.dart';
import 'package:noctune/data/repositories/library_repository.dart';
import 'package:noctune/features/rewind/rewind.dart';
import 'package:noctune/features/settings/pages/statistics_page.dart';
import 'package:noctune/third_party/mornye/rewind/rewind_card.dart';
import 'package:noctune/third_party/mornye/rewind/rewind_history.dart';
import 'package:noctune/third_party/mornye/rewind/rewind_story.dart';
import 'package:noctune/third_party/mornye/rewind/rewind_words.dart';

import '../settings/harness.dart';

Track _track(int id, String title, String artist, {int minutes = 3}) => Track(
  id: id,
  uri: '/music/$id.flac',
  fileName: '$id.flac',
  folder: '/music',
  title: title,
  artist: artist,
  album: 'Album of $artist',
  duration: Duration(minutes: minutes),
  dateAdded: DateTime(2026),
  dateModified: DateTime(2026),
);

final _library = [
  _track(1, 'One', 'Ada'),
  _track(2, 'Two', 'Ben'),
  _track(3, 'Three', 'Cleo'),
  _track(4, 'Four', 'Ada'),
];

class _Repository extends FakeRepository {
  final saved = <String, List<int>>{};

  @override
  Future<List<Track>> tracks({
    TrackSort sort = TrackSort.title,
    bool ascending = true,
  }) async => _library;

  @override
  Future<Map<int, Duration>> listenedPerPlay() async => const {};

  @override
  Future<int> createPlaylist(String name) async {
    saved[name] = [];
    return saved.length;
  }

  @override
  Future<void> addTracksToPlaylist(int playlistId, List<int> trackIds) async =>
      saved.values.elementAt(playlistId - 1).addAll(trackIds);
}

class _Handler extends FakeHandler {
  @override
  // ignore: overridden_fields
  final playbackState = BaseAudioHandler().playbackState;

  @override
  Future<void> pause() async {}

  @override
  Future<void> setShuffleMode(AudioServiceShuffleMode mode) async {}
}

class _Harness extends SettingsHarness {
  @override
  // ignore: overridden_fields
  final _Repository repository = _Repository();
  @override
  // ignore: overridden_fields
  final _Handler handler = _Handler();
}

void main() {
  test('plays become days of listening, each for its usual time', () {
    final morning = DateTime(2026, 5, 4, 8);
    final rows = listeningDayRows(
      log: [
        (trackId: 2, at: DateTime(2026, 5, 5)),
        (trackId: 1, at: morning),
        (trackId: 1, at: morning.add(const Duration(hours: 9))),
        (trackId: 3, at: morning),
        (trackId: 4, at: morning),
        // A song that is no longer in the library.
        (trackId: 99, at: morning),
      ],
      library: _library,
      perPlay: const {
        1: Duration(minutes: 2),
        // Longer than the song, and shorter than any play that counts.
        3: Duration(minutes: 9),
        4: Duration(seconds: 2),
      },
    );
    expect(
      [for (final row in rows) (row.day, row.track.key, row.plays)],
      [
        ('2026-05-04', 1, 2),
        ('2026-05-04', 3, 1),
        ('2026-05-04', 4, 1),
        ('2026-05-05', 2, 1),
      ],
    );
    const minute = 60000;
    expect(
      [for (final row in rows) row.milliseconds],
      [4 * minute, 3 * minute, 3 * minute, 3 * minute],
    );
  });

  test('the year is offered in December, a month every four weeks', () {
    expect(
      ListeningRewindSpotlight.at(DateTime(2026, 12, 28)),
      ListeningRewindSpotlight.yearly,
    );
    expect(
      ListeningRewindSpotlight.at(DateTime(2024)),
      ListeningRewindSpotlight.monthly,
    );
    expect(ListeningRewindSpotlight.at(DateTime(2024, 1, 8)), isNull);
  });

  group('on screen', () {
    late _Harness app;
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

    void listen() {
      final now = DateTime.now();
      app.repository.plays = [
        for (var day = 0; day < 6; day++)
          for (var i = 0; i < 5; i++)
            (
              trackId: 1 + (i * i + day) % 4,
              at: DateTime(now.year, now.month, now.day - day, 0, i),
            ),
      ];
    }

    Future<void> wait(WidgetTester tester, int milliseconds) async {
      for (var i = 0; i < milliseconds; i += 50) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    // The story moves for as long as it is open, so it never settles.
    Future<void> openStory(WidgetTester tester, {double text = 1}) async {
      listen();
      await app.pump(
        tester,
        MediaQuery(
          data: MediaQueryData(
            size: const Size(390, 844),
            textScaler: TextScaler.linear(text),
            disableAnimations: true,
          ),
          child: const ListeningRewindScreen(
            period: ListeningRewindPeriod.weeks,
          ),
        ),
      );
    }

    testWidgets('statistics offer no Rewind without listening', (tester) async {
      await app.pump(tester, const StatisticsPage());
      expect(find.byType(RewindCard), findsNothing);
      expect(find.text('Rewind'), findsNothing);
    });

    testWidgets('a card opens the story, which closes again', (tester) async {
      listen();
      await app.pump(
        tester,
        const Scaffold(
          body: SingleChildScrollView(child: ListeningRewindStrip()),
        ),
      );
      expect(find.byType(RewindCard), findsWidgets);
      await tester.tap(find.byType(RewindCard).first);
      await wait(tester, 1500);
      expect(find.byType(ListeningRewindScreen), findsOneWidget);
      await tester.tap(find.byTooltip('Close'));
      await wait(tester, 1500);
      expect(find.byType(ListeningRewindScreen), findsNothing);
      expect(tester.takeException(), isNull);
      // What the story still waits for when it is closed.
      await wait(tester, 1000);
    });

    for (final text in [1.0, 2.0]) {
      testWidgets('the last page plays and saves the songs at ${text}x', (
        tester,
      ) async {
        await openStory(tester, text: text);
        for (var i = 0; i < 14; i++) {
          if (find.byTooltip('Play').evaluate().isNotEmpty) break;
          await tester.tapAt(const Offset(330, 500));
          await wait(tester, 400);
          expect(tester.takeException(), isNull);
        }
        await tester.tap(find.byTooltip('Play'));
        await wait(tester, 200);
        expect(app.handler.played, hasLength(4));

        await tester.tap(find.byTooltip('Save as playlist'));
        await wait(tester, 600);
        await tester.tap(find.text('Create'));
        await wait(tester, 600);
        expect(app.repository.saved.keys.single, startsWith('Rewind · '));
        expect(app.repository.saved.values.single, hasLength(4));

        // The message about the playlist lies over the button.
        await wait(tester, 5000);
        await tester.tap(find.text('Share'));
        await wait(tester, 800);
        expect(find.text(rewindTexts.listeningRewindShareCard), findsOneWidget);
        expect(
          find.text(rewindTexts.listeningRewindShareSlide),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('clearing the history takes the Rewind away', (tester) async {
      listen();
      await app.pump(tester, const Scaffold(body: ListeningRewindStrip()));
      expect(find.byType(RewindCard), findsWidgets);
      app.repository.plays = [];
      app.container.invalidate(listeningDaysProvider);
      await wait(tester, 1000);
      expect(find.byType(RewindCard), findsNothing);
    });
  });
}
