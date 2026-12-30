import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/app/providers.dart';
import 'package:noctune/data/models/playlist.dart';
import 'package:noctune/data/models/track.dart';
import 'package:noctune/data/repositories/library_repository.dart';
import 'package:noctune/features/library/artist_portraits.dart';
import 'package:noctune/features/profile/material/profile_page.dart'
    as material;
import 'package:noctune/features/profile/material/profile_parts.dart';
import 'package:noctune/features/profile/material/profile_songs.dart';
import 'package:noctune/features/profile/profile_card.dart';
import 'package:noctune/features/profile/profile_overview_provider.dart';
import 'package:noctune/features/profile/user_profile.dart';
import 'package:noctune/features/rewind/rewind.dart';
import 'package:noctune/features/settings/places/settings_places_root.dart';
import 'package:noctune/features/settings/places/settings_profile_card.dart';
import 'package:noctune/features/settings/settings_controller.dart';
import 'package:noctune/features/settings/settings_page_frame.dart';
import 'package:noctune/third_party/mornye/autoplay_personalization.dart'
    show AutoplayFeedbackKind;
import 'package:noctune/third_party/mornye/autoplay_taste.dart'
    show AutoplayTastePlay;
import 'package:noctune/third_party/mornye/profile/profile_overview.dart';
import 'package:noctune/third_party/mornye/profile/profile_page.dart';
import 'package:noctune/third_party/mornye/profile/profile_share_screen.dart';
import 'package:noctune/third_party/mornye/profile/profile_words.dart';

import '../settings/harness.dart';

Track _track(
  int id,
  String artist,
  String genre,
  int year, {
  String codec = 'FLAC',
  int bits = 16,
}) => Track(
  id: id,
  uri: '/music/$id.flac',
  fileName: '$id.flac',
  folder: '/music',
  title: 'Song $id',
  artist: artist,
  album: 'Album of $artist',
  genre: genre,
  year: year,
  codec: codec,
  bitDepth: codec == 'FLAC' ? bits : null,
  sampleRate: 44100,
  duration: const Duration(minutes: 30),
  dateAdded: DateTime(2026),
  dateModified: DateTime(2026),
);

final _library = [
  _track(1, 'Ada', 'Rock; Indie', 1994),
  _track(2, 'Ben', 'Rock', 2024),
  _track(3, 'Cleo', 'Jazz', 2025),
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

/// A song a day for the last [days] days, the first in the library most.
List<({int trackId, DateTime at})> _plays(int days) {
  final today = DateTime.now();
  return [
    for (var back = 0; back < days; back++)
      (
        trackId: back.isEven ? 1 : 2 + back ~/ 2 % 2,
        at: DateTime(today.year, today.month, today.day - back, 12),
      ),
  ];
}

ProfileRhythm _rhythm({int evening = 0, int morning = 0, int skipped = 0}) {
  AutoplayTastePlay play(int hour, AutoplayFeedbackKind kind) =>
      AutoplayTastePlay(
        song: '',
        artist: '',
        at: DateTime(2026, 1, 1, hour),
        kind: kind,
        reward: 1,
      );
  return ProfileRhythm.of([
    for (var i = 0; i < evening; i++) play(18, AutoplayFeedbackKind.listened),
    for (var i = 0; i < morning; i++) play(8, AutoplayFeedbackKind.listened),
    for (var i = 0; i < skipped; i++) play(12, AutoplayFeedbackKind.skipped),
  ]);
}

void main() {
  ProfileOverview overview(List<({int trackId, DateTime at})> plays) =>
      readProfileOverview(
        listeningDayRows(log: plays, library: _library, perPlay: const {}),
        {for (final track in _library) track.id: track},
        DateTime.now(),
      );

  test('the history tells the listener’s days, genres and sound', () {
    final read = overview(_plays(40));
    expect(read.summary.plays, 40);
    expect(read.habits.currentStreak, 40);
    expect(read.habits.recent, hasLength(30));
    expect(read.habits.recent.every((time) => time == 1800000), isTrue);
    // A song counts under each genre of its tag.
    expect(read.genres.first.name, 'Rock');
    expect(
      {for (final genre in read.genres) genre.name},
      {'Rock', 'Indie', 'Jazz'},
    );
    expect(read.sound.share(ProfileQuality.lossless), 1);
    expect(read.sound.formats.single.name, 'FLAC');
    expect(
      [for (final decade in read.sound.decades) decade.decade],
      [1990, 2020],
    );
  });

  test('songs from the internet count too', () {
    final today = DateTime.now();
    final read = readProfileOverview(
      listeningDayRows(
        log: _plays(1),
        library: _library,
        perPlay: const {},
        online: [
          for (var i = 0; i < 3; i++)
            (
              song: 'source|a',
              title: 'Streamed',
              artist: 'Dee',
              album: null,
              cover: 'https://example.com/a.jpg',
              at: today,
              listened: const Duration(minutes: 20),
            ),
        ],
      ),
      {for (final track in _library) track.id: track},
      today,
    );
    final top = read.summary.tracks.first;
    expect(
      (top.track.title, top.plays, top.milliseconds),
      ('Streamed', 3, 3600000),
    );
    expect(read.allTime.topArtists.first.key, 'Dee');
    // What a stream sounds like isn't known here.
    expect(read.sound.share(ProfileQuality.lossless), 1);
  });

  test('a song by several artists is part of the listening once', () {
    final library = [
      _track(1, 'Ada, Ben, Cleo', 'Rock', 2024),
      _track(2, 'Dee', 'Rock', 2024),
    ];
    final today = DateTime.now();
    final read = readProfileOverview(
      listeningDayRows(
        log: [
          for (final (id, times) in [(1, 6), (2, 4)])
            for (var i = 0; i < times; i++) (trackId: id, at: today),
        ],
        library: library,
        perPlay: const {},
        online: const [],
      ),
      {for (final track in library) track.id: track},
      today,
    );
    expect(read.allTime.topArtists.length, 4);
    final loyal = profileTraits(
      read,
      rhythm: _rhythm(),
    ).where((fact) => fact.trait == ProfileTrait.loyal);
    expect(loyal.single.share, .6);
  });

  test('a lossless listener who plays in the evening is told so', () {
    final traits = profileTraits(
      overview(_plays(3)),
      rhythm: _rhythm(evening: 30, morning: 5),
    );
    expect({
      for (final fact in traits) fact.trait,
    }, containsAll([ProfileTrait.losslessPurist, ProfileTrait.sunset]));
    final line = profileTraitLine([
      for (final fact in traits)
        if (fact.trait == ProfileTrait.losslessPurist ||
            fact.trait == ProfileTrait.sunset)
          fact,
    ]);
    expect(line, 'Lossless purist · Sunset listener');
    // Too few sessions say nothing about the hours.
    expect(_rhythm(evening: 19).isEmpty, isTrue);
  });

  test('what a file is tells how it sounds', () {
    expect(
      profileQualityOf(format: 'FLAC', bitDepth: 24),
      ProfileQuality.hiRes,
    );
    expect(
      profileQualityOf(format: 'FLAC', bitDepth: 16, sampleRate: 96000),
      ProfileQuality.hiRes,
    );
    expect(profileQualityOf(format: 'mp3'), ProfileQuality.lossy);
    expect(profileQualityOf(format: null), isNull);
  });

  group('the page', () {
    late SettingsHarness app;
    final overrides = [
      profileRhythmProvider.overrideWith(
        (ref) => _rhythm(evening: 30, skipped: 10),
      ),
      trackGroupsProvider.overrideWith((ref, group) => const []),
      favoritesProvider.overrideWith((ref) => [_library.first]),
      playlistsProvider.overrideWith((ref) => const <Playlist>[]),
    ];
    setUp(() => app = _Harness());

    testWidgets('shows every part of the record', (tester) async {
      app.repository.plays = _plays(40);
      await app.pump(
        tester,
        const ProfilePage(),
        tracks: _library,
        overrides: overrides,
      );
      for (final heading in [
        'All time',
        'Last 30 days',
        'Last 12 months',
        'Listener type',
        'Music taste',
        'Decades',
        'Sound quality',
        'Listening habits',
        'Time of day',
        'Top artists',
        'Top albums',
        'Top songs',
        'Your collection',
        'Listening statistics',
        'Share profile',
      ]) {
        expect(find.text(heading), findsOneWidget, reason: heading);
      }
      expect(find.text('75%'), findsWidgets); // Not skipped.

      await tapText(tester, 'Song 1');
      expect(app.handler.played?.first.id, 1);
    });

    testWidgets('fits a small phone with very large text', (tester) async {
      app.repository.plays = _plays(40);
      await app.pump(
        tester,
        const MediaQuery(
          data: MediaQueryData(
            size: Size(320, 640),
            textScaler: TextScaler.linear(2),
          ),
          child: ProfilePage(),
        ),
        tracks: _library,
        overrides: overrides,
      );
      tester.view.physicalSize = const Size(320, 640);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('says why it is empty', (tester) async {
      await app.pump(tester, const ProfilePage(), overrides: overrides);
      expect(find.textContaining('Play music with'), findsOneWidget);
      app.container.read(settingsProvider.notifier).setRecordListening(false);
      await tester.pumpAndSettle();
      expect(find.textContaining('Record listening is off'), findsOneWidget);
      expect(find.text('Your collection'), findsOneWidget);
    });

    testWidgets('makes a card to share', (tester) async {
      app.repository.plays = _plays(40);
      await app.pump(
        tester,
        const ProfilePage(),
        tracks: _library,
        overrides: overrides,
      );
      await tapText(tester, 'Share profile');
      expect(find.byType(ProfileShareCard), findsOneWidget);
      expect(find.text('NocTune'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tapText(tester, 'Square');
      expect(tester.takeException(), isNull);
      expect(
        ProfileCardStyle.load(app.preferences).shape,
        ProfileCardStyle.shapes[1],
      );
    });

    testWidgets('the row in Settings names the listener’s kind', (
      tester,
    ) async {
      app.repository.plays = _plays(3);
      await app.pump(
        tester,
        const Scaffold(body: ProfileCard()),
        overrides: overrides,
      );
      expect(find.textContaining('Lossless purist'), findsOneWidget);
    });
  });

  group('in the Material look', () {
    late SettingsHarness app;
    final overrides = [
      profileRhythmProvider.overrideWith((ref) => _rhythm(evening: 30)),
      recentlyAddedProvider.overrideWith((ref) => _library),
      playlistsProvider.overrideWith((ref) => const <Playlist>[]),
      artistPortraitProvider.overrideWith((ref, artist) => null),
    ];
    setUp(() => app = _Harness(kept: const {'theme_style': 'material'}));

    Future<void> frames(WidgetTester tester, [int count = 40]) async {
      for (var i = 0; i < count; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    Future<void> open(WidgetTester tester) async {
      await app.pump(
        tester,
        const SettingsPageGround(child: SettingsPlacesRoot()),
        tracks: _library,
        overrides: overrides,
        settle: false,
      );
      await frames(tester);
      await tester.tap(find.byType(SettingsProfileCard));
      await frames(tester);
    }

    testWidgets('the photo opens a ring that tells the listener’s day', (
      tester,
    ) async {
      app.repository.plays = _plays(40);
      await open(tester);
      expect(find.text('Sunset listener'), findsOneWidget);
      await tester.tap(find.byTooltip('Sound'));
      await frames(tester);
      expect(find.text('Lossless purist'), findsOneWidget);
      expect(find.text('All time'), findsOneWidget);

      final page = find
          .descendant(
            of: find.byType(ProfileParts),
            matching: find.byType(ProfileSongs),
          )
          .first;
      await tester.dragFrom(const Offset(200, 700), const Offset(0, -560));
      await frames(tester);
      expect(page, findsOneWidget);
      await tester.ensureVisible(find.text('Song 1'));
      await frames(tester);
      await tester.tap(find.text('Song 1'));
      expect(app.handler.played?.first.id, 1);
      expect(tester.takeException(), isNull);

      await tester.tap(find.byTooltip('Back').last);
      await frames(tester);
      expect(find.byType(material.ProfilePage), findsNothing);
      expect(find.byType(SettingsProfileCard), findsOneWidget);
    });

    testWidgets('an artist opens under Settings', (tester) async {
      app.repository.plays = _plays(40);
      await open(tester);
      final asked = <GroupRequest?>[];
      app.container.listen(openGroupProvider, (_, next) => asked.add(next));
      await tester.dragFrom(const Offset(200, 700), const Offset(0, -560));
      await frames(tester);
      await tester.tap(find.byTooltip('Ada'));
      await frames(tester);
      expect(asked.single?.name, 'Ada');
      expect(find.byType(material.ProfilePage), findsNothing);
    });

    testWidgets('a name and a shape are chosen where they stand', (
      tester,
    ) async {
      await open(tester);
      expect(find.text('Nice to meet you'), findsOneWidget);
      await tester.tap(find.byTooltip('Edit profile'));
      await frames(tester);
      await tester.enterText(find.byType(TextField), 'Asha');
      await tester.tap(find.bySemanticsLabel('Shape 3'));
      await frames(tester);

      // Leaving asks first.
      await tester.binding.handlePopRoute();
      await frames(tester);
      expect(find.text('Discard Changes?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await frames(tester);

      await tester.runAsync(() async {
        await tester.tap(find.byTooltip('Save'));
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await frames(tester);
      final profile = app.container.read(userProfileProvider);
      expect(profile.name, 'Asha');
      expect(profile.shape, isNotNull);
      expect(find.byTooltip('Edit profile'), findsOneWidget);
    });

    testWidgets('recording can be turned on again', (tester) async {
      await open(tester);
      app.container.read(settingsProvider.notifier).setRecordListening(false);
      await frames(tester);
      await tester.tap(find.text('Turn on recording'));
      await frames(tester);
      expect(app.container.read(settingsProvider).recordListening, isTrue);
    });

    testWidgets('fits a phone on its side with large text', (tester) async {
      app.repository.plays = _plays(40);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await open(tester);
      for (final size in [const Size(320, 568), const Size(844, 390)]) {
        tester.view.physicalSize = size;
        await frames(tester);
        expect(tester.takeException(), isNull, reason: '$size');
        await tester.tap(find.byTooltip('Edit profile'));
        await frames(tester);
        expect(tester.takeException(), isNull, reason: '$size, editing');
        await tester.tap(find.byTooltip('Cancel'));
        await frames(tester);
      }
    });
  });
}

class _Harness extends SettingsHarness {
  _Harness({super.kept});

  @override
  final FakeRepository repository = _Repository();
}
