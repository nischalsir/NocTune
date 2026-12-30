// From Mornye (lib/services/playback_automation.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder. Changed for NocTune:
// only pausing at zero volume is kept.

import 'dart:async';

/// Pauses the music when the volume goes to zero and plays on when it is
/// raised, remembering who paused it: a change of the volume never undoes a
/// pause the listener asked for.
class MutePause {
  MutePause({
    required bool Function() isPlaying,
    required bool Function() canResume,
    required Future<void> Function() pause,
    required void Function() play,
  }) : _isPlaying = isPlaying,
       _canResume = canResume,
       _pause = pause,
       _play = play;

  final bool Function() _isPlaying;
  final bool Function() _canResume;
  final Future<void> Function() _pause;
  final void Function() _play;

  StreamSubscription<double>? _volumes;
  bool? _muted;
  bool _pausedByMute = false;
  bool _allowMutedPlayback = false;

  /// Follows [volumes] from now on, or nothing when it is null.
  void follow(Stream<double>? volumes) {
    unawaited(_volumes?.cancel());
    _muted = null;
    _pausedByMute = false;
    _allowMutedPlayback = false;
    _volumes = volumes?.listen(volumeChanged, onError: (_) {});
  }

  /// Playing was asked for. Asked a second time, silent playback is accepted
  /// until the volume is raised.
  void manualPlaybackRequested() {
    if (_pausedByMute && _muted == true) _allowMutedPlayback = true;
    _pausedByMute = false;
  }

  /// A pause that was asked for stays.
  void cancel() => _pausedByMute = false;

  void volumeChanged(double volume) {
    if (!volume.isFinite) return;
    _muted = volume <= 0;
    if (!_muted!) _allowMutedPlayback = false;
    _apply();
  }

  void playbackStarted() => _apply();

  void _apply() {
    if (_volumes == null) return;
    if (_muted == true && !_allowMutedPlayback) {
      if (_isPlaying()) {
        _pausedByMute = true;
        unawaited(_pause());
      }
    } else if (_muted == false && _pausedByMute) {
      _pausedByMute = false;
      if (!_isPlaying() && _canResume()) _play();
    }
  }
}
