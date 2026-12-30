// From Mornye (lib/providers/playing_pick_provider.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune: its own
// player.

import 'package:audio_service/audio_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../data/models/track.dart';

/// Which of Home's Top Picks this device plays from, or null once another
/// queue took its place.
final playingPickProvider = NotifierProvider<PlayingPick, String?>(
  PlayingPick.new,
);

class PlayingPick extends Notifier<String?> {
  String? _starting;
  int? _queue;

  int get _currentQueue => ref.read(audioHandlerProvider).queueGeneration;

  @override
  String? build() {
    _queue = _currentQueue;
    ref.listen(queueProvider, (_, _) => _onQueue());
    return null;
  }

  void _onQueue() {
    final queue = _currentQueue;
    if (queue == _queue) return;
    _queue = queue;
    state = _starting;
  }

  /// Runs [play], which starts pick [id]. The pick counts as playing from the
  /// press on, so it does not leave Home while its songs load, and gives its
  /// place back when nothing started. Answers whether it started.
  Future<bool> follow(String id, Future<void> Function() play) async {
    final before = state;
    final queue = _currentQueue;
    _starting = id;
    state = id;
    try {
      await play();
      return ref.mounted && _currentQueue != queue;
    } finally {
      if (ref.mounted && _starting == id) {
        if (_currentQueue == queue) {
          state = before;
        } else {
          _onQueue();
        }
        _starting = null;
      }
    }
  }
}

/// What the player does with one song.
typedef SongOnAir = ({bool current, bool playing, bool loading});

/// What the player does with the song at an address, for a tile that shows it.
final songOnAirProvider = Provider.autoDispose.family<SongOnAir, String>((
  ref,
  address,
) {
  final current = ref.watch(
    currentMediaItemProvider.select((item) => item.value?.id == address),
  );
  if (!current) return (current: false, playing: false, loading: false);
  return ref.watch(
    playbackStateProvider.select(
      (state) => (
        current: true,
        playing: state.value?.playing ?? false,
        loading: switch (state.value?.processingState) {
          AudioProcessingState.loading ||
          AudioProcessingState.buffering => true,
          _ => false,
        },
      ),
    ),
  );
});

String addressOf(Track track) => track.playbackUri.toString();
