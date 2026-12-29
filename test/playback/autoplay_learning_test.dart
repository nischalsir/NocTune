import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/data/models/track.dart';
import 'package:noctune/data/repositories/library_repository.dart';
import 'package:noctune/features/playback/autoplay_learning.dart';
import 'package:noctune/features/playback/noc_audio_handler.dart';
import 'package:noctune/features/playback/playback_mapping.dart';
import 'package:noctune/features/playback/playback_options.dart';
import 'package:noctune/features/settings/pages/autoplay_rows.dart';
import 'package:noctune/third_party/mornye/autoplay_personalization.dart';
import 'package:noctune/third_party/mornye/autoplay_ranker.dart';
import 'package:noctune/third_party/mornye/autoplay_taste.dart';
import 'package:noctune/third_party/mornye/song_analysis.dart';
import 'package:noctune/third_party/mornye/song_analysis_store.dart';
import 'package:noctune/third_party/mornye/song_feature_extractor.dart';
import 'package:noctune/third_party/mornye/song_features.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Uint8List _signal(double Function(double time) value, {int seconds = 24}) {
  final data = ByteData(2 * songFeatureRate * seconds);
  for (var i = 0; i < songFeatureRate * seconds; i++) {
    data.setInt16(
      2 * i,
      (value(i / songFeatureRate) * 32767).round(),
      Endian.little,
    );
  }
  return data.buffer.asUint8List();
}

Uint8List _sine(double frequency, double amplitude, {int seconds = 24}) =>
    _signal((t) => amplitude * sin(2 * pi * frequency * t), seconds: seconds);

Uint8List _chord(List<int> notes) => _signal(
  (t) => notes.fold(0, (sum, note) {
    return sum + 0.2 * sin(2 * pi * 440 * pow(2, (note - 69) / 12) * t);
  }),
);

Float32List _describe(Uint8List window) => describeSong([window, window])!;

Track _track(int id) => Track(
  id: id,
  uri: '/music/$id.flac',
  fileName: '$id.flac',
  folder: '/music',
  title: 'Song $id',
  artist: 'Artist $id',
  duration: const Duration(minutes: 3),
  dateAdded: DateTime(2026),
  dateModified: DateTime(2026),
);

class _Repository extends Fake implements LibraryRepository {
  @override
  void Function(int trackId, {required bool loved})? onChosen;

  @override
  Future<Track?> trackById(int id) async => _track(id);
}

class _Handler extends BaseAudioHandler implements NocAudioHandler {
  @override
  final ValueNotifier<PlaybackOptions> options = ValueNotifier(
    const PlaybackOptions(),
  );

  @override
  void Function(ListenerMove move)? onListenerMove;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

void main() {
  sqfliteFfiInit();

  Future<SongAnalysisStore> store() async {
    final db = await SongAnalysisStore.openWithFactory(
      databaseFactoryFfiNoIsolate,
      inMemoryDatabasePath,
    );
    addTearDown(db.close);
    return SongAnalysisStore(open: () async => db);
  }

  group('the sound of a song', () {
    test('a click track gives its tempo and its onsets', () {
      final random = Random(7);
      final clicks = _describe(
        _signal((t) {
          final noise = random.nextDouble() * 2 - 1;
          return t < 0.1 ? 0 : 0.8 * exp(-((t - 0.1) % 0.5) * 60) * noise;
        }),
      );
      expect(clicks, hasLength(SongFeatures.length));
      expect(clicks[SongFeatures.tempo], closeTo(120, 1.5));
      expect(clicks[SongFeatures.tempoConfidence], greaterThan(0.5));
      expect(clicks[SongFeatures.onsetRate], closeTo(2, 0.4));
    });

    test('a tone and noise differ in brightness and flatness', () {
      final random = Random(3);
      final tone = _describe(_sine(1000, 0.5));
      final hiss = _describe(
        _signal((_) => 0.5 * (random.nextDouble() * 2 - 1)),
      );
      expect(tone[SongFeatures.centroid], closeTo(1000, 100));
      expect(hiss[SongFeatures.centroid], greaterThan(4000));
      expect(
        hiss[SongFeatures.rolloff],
        greaterThan(tone[SongFeatures.rolloff] + 4000),
      );
      expect(tone[SongFeatures.flatness], lessThan(0.05));
      expect(hiss[SongFeatures.flatness], greaterThan(0.3));
      expect(tone[SongFeatures.bands + 1], greaterThan(0.95));
      expect(hiss[SongFeatures.bands + 2], greaterThan(0.5));
      expect(tone[SongFeatures.onsetRate], lessThan(0.2));
      expect(tone[SongFeatures.loudness], closeTo(-9.03, 0.5));
    });

    test('chords give their keys', () {
      final major = _describe(_chord([60, 64, 67]));
      expect(major[SongFeatures.key], 0);
      expect(major[SongFeatures.mode], 1);
      expect(major[SongFeatures.keyStrength], greaterThan(0.5));
      final minor = _describe(_chord([57, 60, 64]));
      expect(minor[SongFeatures.key], 9);
      expect(minor[SongFeatures.mode], 0);
    });

    test('silence and a moment describe nothing', () {
      expect(describeSong([_sine(440, 0)]), isNull);
      expect(describeSong([_sine(440, 0.5, seconds: 1)]), isNull);
    });
  });

  group('song analysis', () {
    test('skips the start, and takes one part of a short song', () {
      expect(SongAnalysis.windowOffsets(const Duration(seconds: 200)), [
        60,
        120,
      ]);
      expect(SongAnalysis.windowOffsets(const Duration(seconds: 40)), [8]);
      expect(SongAnalysis.windowOffsets(null), [30, 90]);
    });

    test('goes through the library only while charging, once', () async {
      var charging = false;
      final read = <String>[];
      final waits = <Completer<void>>[];
      final kept = await store();
      final analysis = SongAnalysis(
        librarySongs: () async => const [
          (source: 'file:///a.flac', duration: Duration(minutes: 3)),
          (source: 'file:///gone.flac', duration: Duration(minutes: 3)),
          (source: 'file:///quiet.flac', duration: Duration(minutes: 3)),
        ],
        read: (source, offset, seconds) async {
          read.add(source);
          return _sine(440, source.contains('quiet') ? 0 : 0.5, seconds: 5);
        },
        isCharging: () async => charging,
        mixing: () => false,
        store: kept,
        stamp: (source) async =>
            source.contains('gone') ? null : (size: 1, modified: 1),
        wait: (_) => (waits..add(Completer())).last.future,
      );
      // Lets every wait so far pass, and what follows it happen.
      Future<void> pass() async {
        for (final wait in [...waits]) {
          if (!wait.isCompleted) wait.complete();
        }
        await Future<void>.delayed(const Duration(milliseconds: 400));
      }

      analysis.configure(on: true, onlyWhileCharging: true);
      await pass();
      expect(read, isEmpty);

      charging = true;
      for (var i = 0; i < 6; i++) {
        await pass();
      }
      expect(read, [
        'file:///a.flac',
        'file:///a.flac',
        'file:///quiet.flac',
        'file:///quiet.flac',
      ]);
      final progress = analysis.progress.value!;
      expect((progress.analyzed, progress.skipped, progress.total), (1, 2, 3));
      expect(
        analysisSummary(progress),
        '1 of 3 songs analysed; 2 skipped (missing, unreadable or silent)',
      );
      expect((await kept.features({'file:///a.flac'})).keys, [
        'file:///a.flac',
      ]);

      // Nothing is read a second time.
      read.clear();
      await pass();
      await pass();
      expect(read, isEmpty);
      analysis.configure(on: false, onlyWhileCharging: true);
    });

    test('the playing song is analysed on battery too', () async {
      final read = <String>[];
      final analysis = SongAnalysis(
        librarySongs: () async => const [],
        read: (source, offset, seconds) async {
          read.add(source);
          return _sine(440, 0.5, seconds: 5);
        },
        isCharging: () async => false,
        mixing: () => false,
        store: await store(),
        stamp: (_) async => (size: 1, modified: 1),
        wait: (delay) => delay == const Duration(seconds: 20)
            ? Future.value()
            : Completer<void>().future,
      )..configure(on: true, onlyWhileCharging: true);
      analysis.nowPlaying('file:///a.flac', const Duration(minutes: 3));
      await Future<void>.delayed(const Duration(milliseconds: 400));
      expect(read, ['file:///a.flac', 'file:///a.flac']);
    });
  });

  group('learning', () {
    late _Handler handler;
    late _Repository repository;
    late AutoplayLearning learning;
    late List<AutoplayFeedback> heard;
    late File model;
    var recording = true;
    var clock = Duration.zero;

    setUp(() async {
      recording = true;
      clock = Duration.zero;
      final directory = await Directory.systemTemp.createTemp('learning-');
      addTearDown(() => directory.delete(recursive: true));
      model = File('${directory.path}/model.json');
      final tasteDb = await AutoplayTaste.openWithFactory(
        databaseFactoryFfiNoIsolate,
        inMemoryDatabasePath,
      );
      final rankerDb = await AutoplayRanker.openWithFactory(
        databaseFactoryFfiNoIsolate,
        '${directory.path}/ranker.db',
      );
      addTearDown(tasteDb.close);
      addTearDown(rankerDb.close);
      handler = _Handler();
      repository = _Repository();
      learning = AutoplayLearning(
        handler: handler,
        repository: repository,
        model: model,
        analysis: SongAnalysis(
          librarySongs: () async => const [],
          read: (_, _, _) async => null,
          isCharging: () async => false,
          mixing: () => false,
          store: await store(),
        ),
        recording: () => recording,
        elapsed: () => clock,
        taste: AutoplayTaste(open: () async => tasteDb),
        ranker: AutoplayRanker(open: () async => rankerDb),
      );
      heard = [];
      learning.personalization.feedback.listen(heard.add);
    });

    Future<void> play(int id) async {
      handler.mediaItem.add(mediaItemFromTrack(_track(id)));
      handler.playbackState.add(PlaybackState(playing: true));
      await pumpEventQueue();
    }

    test('a skipped song counts against itself', () async {
      await play(1);
      clock += const Duration(seconds: 8);
      handler.onListenerMove!(ListenerMove.skip);
      await play(2);
      expect(heard, hasLength(1));
      expect(heard.single.track.source, 'file:///music/1.flac');
      expect(heard.single.reward, lessThan(0.5));
    });

    test('going back to a song, and loving one, count for it', () async {
      await play(1);
      handler.onListenerMove!(ListenerMove.previous);
      await play(2);
      clock += const Duration(seconds: 40);
      await play(4);
      repository.onChosen!(3, loved: true);
      await pumpEventQueue();
      expect(
        heard.map((feedback) => (feedback.kind, feedback.track.title)),
        containsAll([
          (AutoplayFeedbackKind.replayed, 'Song 2'),
          (AutoplayFeedbackKind.loved, 'Song 3'),
        ]),
      );
    });

    test('nothing is learned while listening is not recorded', () async {
      recording = false;
      await play(1);
      clock += const Duration(seconds: 8);
      handler.onListenerMove!(ListenerMove.skip);
      await play(2);
      repository.onChosen!(3, loved: true);
      await pumpEventQueue();
      expect(heard, isEmpty);
    });

    test('what becomes of a pick teaches the ranking', () async {
      await learning.pick(
        session: [songOfTrack(_track(1))],
        candidates: [songOfTrack(_track(2))],
        plays: const {},
        dismissed: const {},
        random: Random(1),
        limit: 1,
      );
      await play(2);
      clock += const Duration(minutes: 3);
      await play(3);
      await learning.ranker.train();
      expect(learning.ranker.evaluation.value!.outcomes, 1);
    });

    test('what is loved is picked before a stranger, until reset', () async {
      for (var i = 0; i < 30; i++) {
        repository.onChosen!(3, loved: true);
        await pumpEventQueue();
      }
      Future<int> wins() async {
        var wins = 0;
        for (var seed = 0; seed < 20; seed++) {
          final picks = await learning.pick(
            session: [songOfTrack(_track(1))],
            candidates: [songOfTrack(_track(2)), songOfTrack(_track(3))],
            plays: const {},
            dismissed: const {},
            random: Random(seed),
            limit: 1,
          );
          if (picks.single.title == 'Song 3') wins++;
        }
        return wins;
      }

      expect(await wins(), greaterThan(15));
      await learning.personalization.flush();
      expect(model.existsSync(), isTrue);
      await learning.reset();
      expect(learning.personalization.observations, 0);
      expect(await wins(), lessThan(16));
    });
  });

  test('the settings say how far the ranking is', () {
    expect(learningSummary(null), isNull);
    expect(
      learningSummary(const AutoplayRankEvaluation(outcomes: 7)),
      'Ranking adapts to you after 40 autoplay songs (7 so far)',
    );
    expect(
      learningSummary(
        const AutoplayRankEvaluation(
          outcomes: 90,
          tested: 20,
          starting: 0.6,
          learned: 0.72,
        ),
      ),
      'Adapted to you: 72% accurate on your latest songs (standard 60%)',
    );
  });
}
