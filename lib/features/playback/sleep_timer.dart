// From Mornye (lib/services/sleep_fade.dart, the sleep timer in
// lib/services/music_player_service.dart), https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune:
// one class for songs, which tells the player when to pause and how loud to
// be, with no end of chapter.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

/// When a running sleep timer pauses the music: at [endsAt], or with neither
/// that nor [endOfSong], never.
@immutable
class SleepState {
  const SleepState.off() : endsAt = null, endOfSong = false;
  const SleepState.at(DateTime this.endsAt) : endOfSong = false;
  const SleepState.endOfSong() : endsAt = null, endOfSong = true;

  final DateTime? endsAt;
  final bool endOfSong;

  bool get active => endsAt != null || endOfSong;
}

/// Pauses the music after a time, which it spends the last minute falling
/// silent for, or where the song playing ends.
class SleepTimer {
  SleepTimer({
    required this.pause,
    required this.setGain,
    required this.setPauseAtEnd,
  });

  final Future<void> Function() pause;

  /// Sets how loud the music is, from 1 to 0, on top of everything else.
  final ValueChanged<double> setGain;

  /// Whether the player is to stop by itself where the song ends.
  final ValueChanged<bool> setPauseAtEnd;

  /// How long the music takes to fall silent.
  static const fade = Duration(minutes: 1);

  static const _step = Duration(milliseconds: 250);
  static const _riseStep = Duration(milliseconds: 50);
  static const _rise = Duration(seconds: 2);

  final _state = ValueNotifier(const SleepState.off());
  ValueListenable<SleepState> get state => _state;

  final _pausedMusic = ValueNotifier(false);

  /// Whether this timer is what paused the music, until it plays again.
  ValueListenable<bool> get pausedMusic => _pausedMusic;

  /// The music plays, whoever started it.
  void played() => _pausedMusic.value = false;

  Timer? _end;
  Timer? _wait;
  Timer? _ramp;
  double _gain = 1;

  void start(Duration length) {
    if (length <= Duration.zero) return;
    _end?.cancel();
    if (_state.value.endOfSong) setPauseAtEnd(false);
    _state.value = SleepState.at(DateTime.now().add(length));
    _follow(length);
    _end = Timer(length, () async {
      _state.value = const SleepState.off();
      _pausedMusic.value = true;
      try {
        await pause();
      } finally {
        // Unless another timer was set meanwhile.
        if (!_state.value.active) _reset();
      }
    });
  }

  /// Pauses once the song playing ends, whichever that is after skips.
  void startEndOfSong() {
    cancel();
    _state.value = const SleepState.endOfSong();
    setPauseAtEnd(true);
  }

  /// The song [startEndOfSong] waited for has ended.
  void songEnded() {
    if (!_state.value.endOfSong) return;
    _state.value = const SleepState.off();
    _pausedMusic.value = true;
    setPauseAtEnd(false);
  }

  void cancel() {
    _end?.cancel();
    if (_state.value.endOfSong) setPauseAtEnd(false);
    _state.value = const SleepState.off();
    _release();
  }

  /// The gain with [share] of the fade left, from 1 to 0. Squared, so it
  /// falls evenly to the ear and is near silence at the end.
  static double gainFor(double share) {
    final left = share.clamp(0.0, 1.0);
    return left * left;
  }

  /// Fades out so that silence comes in [left]: over [fade], or over all of
  /// a shorter time.
  void _follow(Duration left) {
    _stop();
    if (left <= fade) {
      _fall(left);
      return;
    }
    _release();
    _wait = Timer(left - fade, () => _fall(fade));
  }

  /// Back to full volume over a moment, for a timer moved or turned off
  /// while the music was already soft.
  void _release() {
    _stop();
    final from = _gain;
    if (from >= 1) return;
    _ramp = Timer.periodic(_riseStep, (timer) {
      final share =
          timer.tick * _riseStep.inMicroseconds / _rise.inMicroseconds;
      if (share >= 1) timer.cancel();
      _set(share >= 1 ? 1 : from + (1 - from) * share);
    });
  }

  /// Full volume at once, for playback that has stopped.
  void _reset() {
    _stop();
    _set(1);
  }

  void _fall(Duration over) {
    _stop();
    final from = _gain;
    final total = math.max(1, over.inMicroseconds);
    _ramp = Timer.periodic(_step, (timer) {
      final share = 1 - timer.tick * _step.inMicroseconds / total;
      _set(from * gainFor(share));
      if (share <= 0) timer.cancel();
    });
  }

  void _set(double gain) {
    if (gain == _gain) return;
    _gain = gain;
    setGain(gain);
  }

  void _stop() {
    _wait?.cancel();
    _wait = null;
    _ramp?.cancel();
    _ramp = null;
  }
}
