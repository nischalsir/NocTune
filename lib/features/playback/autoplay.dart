// From Mornye (lib/services/music_player_autoplay.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune:
// works on NocTune's queue and library, only after the library's own songs.

import 'dart:async';
import 'dart:math';

import 'package:audio_service/audio_service.dart';

import '../../data/models/track.dart';
import '../../data/repositories/library_repository.dart';
import '../../third_party/mornye/autoplay_rank.dart';
import 'autoplay_learning.dart';
import 'noc_audio_handler.dart';
import 'playback_mapping.dart';

/// Keeps songs from the library coming after the last one that was chosen,
/// so the music goes on when the queue ends.
class Autoplay {
  Autoplay({
    required this.repository,
    required this.handler,
    this.learning,
    Random? random,
    this.now = DateTime.now,
  }) : _random = random ?? Random() {
    handler.queue.listen((_) => _check());
    handler.mediaItem.listen((_) => _check());
    handler.playbackState
        .map((state) => (state.playing, state.repeatMode, state.shuffleMode))
        .distinct()
        .listen((_) => _check());
    handler.options.addListener(_check);
  }

  final LibraryRepository repository;
  final NocAudioHandler handler;

  /// What it knows beyond the tags of songs.
  final AutoplayLearning? learning;
  final DateTime Function() now;
  final Random _random;

  /// More are added once fewer than [_fewest] songs are to come, up to
  /// [_most].
  static const _fewest = 3;
  static const _most = 6;

  /// How long a song rests after it was played, while others are left.
  static const _rest = Duration(hours: 3);

  /// The latest songs offered, which a new queue doesn't start over with.
  final _offered = <int>[];
  static const _offeredKept = 60;

  Object? _attempt;

  void _check() => unawaited(fill());

  /// The songs still to come, or null while none are to be added.
  List<MediaItem>? _upcoming() {
    final state = handler.playbackState.value;
    if (!handler.options.value.autoplay ||
        !state.playing ||
        state.repeatMode != AudioServiceRepeatMode.none) {
      return null;
    }
    final items = handler.queue.value;
    final order = handler.playOrder;
    final at = order.indexOf(state.queueIndex ?? -1);
    // Only where every place is known: the player takes a moment to follow
    // a queue that has just changed.
    if (at < 0 || order.length != items.length) return null;
    // A song from the internet brings its own songs to follow it.
    if (items[order[at]].extras?[kTrackIdExtra] == null) return null;
    return [for (final index in order.skip(at + 1)) items[index]];
  }

  Future<void> fill() async {
    final upcoming = _upcoming();
    if (upcoming == null || upcoming.length >= _fewest) return;
    final queue = handler.queue.value;
    final current = handler.playbackState.value.queueIndex;
    final attempt = (queue, current);
    if (_attempt == attempt) return;
    _attempt = attempt;

    final library = await repository.tracks();
    // Skips and additions made meanwhile bring their own check.
    bool obsolete() =>
        _attempt != attempt ||
        !identical(handler.queue.value, queue) ||
        handler.playbackState.value.queueIndex != current ||
        _upcoming() == null;
    if (obsolete()) return;
    final order = handler.playOrder;
    final picks = await _pick(library, [
      for (final index in order) songOf(queue[index]),
    ], _most - upcoming.length);
    if (picks.isEmpty || obsolete()) return;
    _offered.addAll([for (final track in picks) track.id]);
    if (_offered.length > _offeredKept) {
      _offered.removeRange(0, _offered.length - _offeredKept);
    }
    await handler.addAutoplay(picks);
  }

  Future<List<Track>> _pick(
    List<Track> library,
    List<MixSong> session,
    int limit,
  ) async {
    final playedSince = now().subtract(_rest);
    final offered = _offered.toSet();
    final maxPlays = library.fold(0, (most, track) {
      return max(most, track.playCount);
    });
    final bySource = <String, Track>{};
    final plays = <String, double>{};
    for (final track in library) {
      final source = '${track.playbackUri}';
      bySource[source] = track;
      if (track.playCount > 0) {
        plays[source] = 2.5 * log(1 + track.playCount) / log(1 + maxPlays);
      }
    }
    Future<List<MixSong>> rank(Iterable<Track> tracks) async {
      final candidates = [for (final track in tracks) songOfTrack(track)];
      final variety = handler.options.value.autoplayRandomness;
      return await learning?.pick(
            session: session,
            candidates: candidates,
            plays: plays,
            dismissed: handler.dismissedAutoplay,
            random: _random,
            limit: limit,
            variety: variety,
          ) ??
          rankAutoplayTracks(
            session: session,
            candidates: candidates,
            dismissedSources: handler.dismissedAutoplay,
            random: _random,
            limit: limit,
            extra: (song) => plays[song.source] ?? 0,
            variety: variety,
          );
    }

    final rested = await rank(
      library.where(
        (track) =>
            !offered.contains(track.id) &&
            !(track.lastPlayedAt?.isAfter(playedSince) ?? false),
      ),
    );
    // A small library may all have been played lately.
    final picks = rested.isNotEmpty ? rested : await rank(library);
    return [for (final song in picks) bySource[song.source]!];
  }
}
