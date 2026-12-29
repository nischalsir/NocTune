// From Mornye (lib/services/playback_automation.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder. Changed for NocTune:
// only what headphones do is kept, and it watches the devices itself.

// Device types are experimental in audio_session.
// ignore_for_file: experimental_member_use

import 'dart:async';

import 'package:audio_session/audio_session.dart';

/// What connecting headphones does.
enum HeadphoneResume { off, reconnect, always }

/// How long a pause from a lost headphone or Bluetooth route stays resumable
/// when an output connects again. Long enough for a car or a charging case,
/// short enough that music does not start hours later.
const noisyPauseResumeWindow = Duration(minutes: 30);

/// Plays on when headphones connect, and remembers who paused playback.
class HeadphoneResumer {
  HeadphoneResumer({
    required bool Function() isPlaying,
    required bool Function() canResume,
    required Future<void> Function() pause,
    required void Function() play,
    DateTime Function()? now,
  }) : _isPlaying = isPlaying,
       _canResume = canResume,
       _pause = pause,
       _play = play,
       _now = now ?? DateTime.now;

  final bool Function() _isPlaying;
  final bool Function() _canResume;
  final Future<void> Function() _pause;
  final void Function() _play;
  final DateTime Function() _now;
  HeadphoneResume _mode = HeadphoneResume.off;
  Set<String>? _headphones;
  final _subscriptions = <StreamSubscription<void>>[];
  int _revision = 0;

  /// When playing music was paused because its output route went away.
  /// Kept in memory only, so a pause from before the app was killed is
  /// never resumed.
  DateTime? _noisyPauseAt;

  /// Does as [mode] says from now on, watching the outputs of [session].
  Future<void> configure(
    HeadphoneResume mode, {
    required AudioSession session,
  }) async {
    if (_mode == mode) return;
    final watched = _mode != HeadphoneResume.off;
    _mode = mode;
    _noisyPauseAt = null;
    final watches = mode != HeadphoneResume.off;
    if (watched == watches) return;
    final revision = ++_revision;
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    _subscriptions.clear();
    _headphones = null;
    if (!watches) return;
    // The outputs there are now are no connection.
    final devices = await session.getDevices();
    if (revision != _revision) return;
    devicesChanged(devices);
    _subscriptions.add(
      session.devicesChangedEventStream
          .asyncMap((_) => session.getDevices())
          .listen(devicesChanged),
    );
  }

  /// Any play, pause or change of song that was asked for supersedes a
  /// resumable route-loss pause.
  void cancel() => _noisyPauseAt = null;

  /// Playing music was paused because headphones or a Bluetooth output went
  /// away.
  void noisyPause() => _noisyPauseAt = _now();

  void devicesChanged(Set<AudioDevice> devices) {
    final headphones = {
      for (final device in devices)
        if (_isHeadphoneOutput(device)) device.id,
    };
    final previous = _headphones;
    _headphones = headphones;
    if (previous == null || _mode == HeadphoneResume.off) return;
    if (previous.isNotEmpty && headphones.isEmpty) {
      if (_mode == HeadphoneResume.always && _isPlaying()) {
        unawaited(_pause());
      }
      return;
    }
    if (headphones.difference(previous).isEmpty) return;
    final resumes = _mode == HeadphoneResume.always || _isRecent(_noisyPauseAt);
    _noisyPauseAt = null;
    if (resumes && !_isPlaying() && _canResume()) _play();
  }

  /// A clock that went back counts as too old.
  bool _isRecent(DateTime? pausedAt) {
    if (pausedAt == null) return false;
    final elapsed = _now().difference(pausedAt);
    return !elapsed.isNegative && elapsed <= noisyPauseResumeWindow;
  }

  static bool _isHeadphoneOutput(AudioDevice device) =>
      device.isOutput &&
      const {
        AudioDeviceType.wiredHeadset,
        AudioDeviceType.wiredHeadphones,
        AudioDeviceType.usbAudio,
        AudioDeviceType.bluetoothA2dp,
        AudioDeviceType.bluetoothLe,
        AudioDeviceType.hearingAid,
      }.contains(device.type);
}
