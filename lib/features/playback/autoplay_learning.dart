// Parts from Mornye. See lib/third_party/mornye/LICENSE. Changed for NocTune:
// follows NocTune's player and library, and keeps the model in a file.

import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models/track.dart';
import '../../data/repositories/library_repository.dart';
import '../../third_party/mornye/autoplay_personalization.dart';
import '../../third_party/mornye/autoplay_rank.dart';
import '../../third_party/mornye/autoplay_ranker.dart';
import '../../third_party/mornye/autoplay_signal.dart';
import '../../third_party/mornye/autoplay_taste.dart';
import '../../third_party/mornye/song_analysis.dart';
import 'noc_audio_handler.dart';
import 'playback_mapping.dart';

/// Null where the app plays without it, as in tests.
final autoplayLearningProvider = Provider<AutoplayLearning?>((ref) => null);

/// What autoplay knows beyond the tags of songs: what the listener plays on
/// and what they skip, and how songs sound. All of it stays on this phone.
class AutoplayLearning {
  AutoplayLearning({
    required this.handler,
    required this.repository,
    required File model,
    required this.analysis,
    required this._recording,
    AutoplayTaste? taste,
    AutoplayRanker? ranker,
    Duration Function()? elapsed,
  }) : taste = taste ?? AutoplayTaste(),
       ranker = ranker ?? AutoplayRanker(),
       personalization = AutoplayPersonalization(
         elapsed: elapsed,
         load: () async =>
             await model.exists() ? await model.readAsString() : null,
         save: (encoded) async {
           final next = File('${model.path}.new');
           await next.writeAsString(encoded, flush: true);
           await next.rename(model.path);
         },
       ) {
    personalization.feedback.listen(this.taste.record);
    personalization.feedback.listen(this.ranker.record);
    handler.options.addListener(configure);
    handler.onListenerMove = _onMove;
    handler.mediaItem.listen(_onItem);
    handler.playbackState.listen(_onState);
    repository.onChosen = _onChosen;
    configure();
  }

  final NocAudioHandler handler;
  final LibraryRepository repository;
  final SongAnalysis analysis;
  final AutoplayPersonalization personalization;
  final AutoplayTaste taste;
  final AutoplayRanker ranker;

  /// Whether the listener lets the app remember what they play.
  final bool Function() _recording;

  String? _current;
  bool _playing = false;
  bool _goingBack = false;

  void configure() {
    final options = handler.options.value;
    personalization.setEnabled(options.autoplayLearning && _recording());
    analysis.configure(
      on:
          options.songAnalysis &&
          defaultTargetPlatform == TargetPlatform.android,
      onlyWhileCharging: options.songAnalysisOnlyWhileCharging,
    );
  }

  void _onMove(ListenerMove move) {
    if (move == ListenerMove.replay) return personalization.replayed();
    personalization.finish(skipped: true);
    _goingBack = move == ListenerMove.previous;
  }

  void _onItem(MediaItem? item) {
    if (item?.id == _current) {
      // Its length may only be known now.
      return _update(item);
    }
    _current = item?.id;
    final inLibrary = item?.extras?[kTrackIdExtra] != null;
    analysis.nowPlaying(inLibrary ? item!.id : null, item?.duration);
    // The listener may have stopped the recording since.
    configure();
    if (inLibrary) {
      personalization.begin(_learningTrack(songOf(item!), item.duration));
      if (_goingBack) personalization.replayed();
    } else {
      personalization.finish();
    }
    _goingBack = false;
    _update(item);
  }

  void _onState(PlaybackState state) {
    final paused = _playing && !state.playing;
    _playing = state.playing;
    _update(handler.mediaItem.value);
    if (paused) {
      unawaited(personalization.flush());
      unawaited(taste.flush());
      unawaited(ranker.flush());
    }
  }

  void _update(MediaItem? item) => personalization.updatePlayback(
    source: item?.id,
    playing: _playing,
    duration: item?.duration,
  );

  Future<void> _onChosen(int trackId, {required bool loved}) async {
    if (!personalization.enabled) return;
    final track = await repository.trackById(trackId);
    if (track == null) return;
    personalization.endorse(
      _learningTrack(songOfTrack(track), track.duration),
      loved ? AutoplayFeedbackKind.loved : AutoplayFeedbackKind.playlisted,
    );
  }

  /// Picks up to [limit] of [candidates] to follow [session]. Songs that are
  /// picked are remembered until the listener plays on or skips them.
  Future<List<MixSong>> pick({
    required List<MixSong> session,
    required List<MixSong> candidates,
    required Map<String, double> plays,
    required Set<String> dismissed,
    required Random random,
    required int limit,
    double variety = 0,
  }) async {
    final learns = personalization.enabled;
    final (sound, together) = await (
      // Only the latest songs set the session's sound.
      analysis.loadSignal(
        session: session.skip(max(0, session.length - 16)),
        candidates: candidates,
      ),
      learns
          ? taste.signal(session, candidates)
          : Future<AutoplaySignal?>.value(),
    ).wait;
    final picks = await compute(_rank, (
      session: session,
      candidates: candidates,
      plays: plays,
      dismissed: dismissed,
      limit: limit,
      seed: random.nextInt(1 << 31),
      model: personalization.rankingSnapshot,
      signals: [?sound, ?together],
      weights: learns ? ranker.weights : const <String, double>{},
      at: DateTime.now(),
      variety: variety,
    ), debugLabel: 'autoplay-ranking');
    if (learns) {
      for (final pick in picks) {
        ranker.remember(pick.song.source, pick.parts);
      }
    }
    return [for (final pick in picks) pick.song];
  }

  /// What was learned, for a backup.
  Future<Map<String, Object?>> backup() async => {
    'model': await personalization.backup(),
    'taste': await taste.backup(),
    'ranker': await ranker.backup(),
  };

  /// Puts what a [backup] learned in the place of what is here.
  Future<void> restore(Map<String, Object?> data) async {
    if (data['model'] case final String model) {
      await personalization.restore(model);
    }
    if (data['taste'] case final List<Object?> rows) await taste.restore(rows);
    if (data['ranker'] case final List<Object?> rows) {
      await ranker.restore(rows);
    }
  }

  /// Forgets what was learned from listening.
  Future<void> reset() async {
    await personalization.reset();
    await taste.reset();
    await ranker.reset();
  }
}

/// Metadata, a copy of the model, plain-data signals and weights only.
typedef _Ranking = ({
  List<MixSong> session,
  List<MixSong> candidates,
  Map<String, double> plays,
  Set<String> dismissed,
  int limit,
  int seed,
  AutoplayPreferenceModel? model,
  List<AutoplaySignal> signals,
  Map<String, double> weights,
  DateTime at,
  double variety,
});

List<AutoplayPick> _rank(_Ranking input) {
  final model = input.model;
  final previous = _learningTrack(input.session.last);
  final random = Random(input.seed);
  final exploration = model?.explore(Random(random.nextInt(1 << 31)));
  return rankAutoplayPicks(
    session: input.session,
    candidates: input.candidates,
    dismissedSources: input.dismissed,
    random: random,
    limit: input.limit,
    plays: (song) => input.plays[song.source] ?? 0,
    preference: model == null
        ? null
        : (song) => model.rankAdjustment(
            _learningTrack(song),
            previous: previous,
            at: input.at,
          ),
    exploration: exploration == null
        ? null
        : (song) => exploration.adjustment(_learningTrack(song)),
    signals: input.signals,
    weights: input.weights,
    variety: input.variety,
  );
}

MixSong songOf(MediaItem item) => MixSong(
  id: '',
  source: item.id,
  title: item.title,
  artist: item.artist ?? '',
  album: item.album ?? '',
  genre: item.genre,
);

MixSong songOfTrack(Track track) => MixSong(
  id: '${track.id}',
  source: '${track.playbackUri}',
  title: track.title,
  artist: track.artist ?? '',
  album: track.album ?? '',
  genre: track.genre,
);

AutoplayLearningTrack _learningTrack(MixSong song, [Duration? duration]) =>
    AutoplayLearningTrack(
      source: song.source,
      title: song.title,
      artist: song.artist,
      album: song.album,
      genre: song.genre ?? '',
      duration: duration,
    );
