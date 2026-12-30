// From Mornye (lib/services/lyrics_output.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder. Changed for NocTune:
// it asks NocTune's own channel for the route.

// ignore_for_file: experimental_member_use

import 'dart:async';
import 'dart:io' show Platform;

import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;

import '../../../features/playback/analysis/audio_route_info.dart';
import 'lyric_log.dart';

final _log = LyricLog('LyricsOutput');

/// The audio output music plays on, as lyrics timing remembers it: its kind
/// ([AudioRouteDevice.type]) and its name.
@immutable
class LyricsOutput {
  const LyricsOutput(this.type, [this.name = '']);

  final String type;
  final String name;

  /// The key its own lyrics timing is kept under.
  String get key => lyricsOutputKey(type, name);

  /// The phone's own speaker or earpiece, which goes by kind alone.
  bool get builtIn => _builtInKinds.contains(_kind(type));

  @override
  bool operator ==(Object other) =>
      other is LyricsOutput && other.type == type && other.name == name;

  @override
  int get hashCode => Object.hash(type, name);

  @override
  String toString() => 'LyricsOutput($type, $name)';
}

const _builtInKinds = {'speaker', 'earpiece'};

/// One kind for outputs that Android or iOS may report either way.
String _kind(String type) => switch (type) {
  'usb_headset' => 'usb',
  'wired_headset' => 'wired_headphones',
  'bluetooth_le' => 'bluetooth',
  final other => other,
};

/// The key an output's lyrics timing is kept under: its kind and its name,
/// trimmed and lowercased. The phone's own outputs go by kind alone, since
/// Android names them after the phone and iOS in the system language.
String lyricsOutputKey(String type, String name) {
  final kind = _kind(type);
  if (_builtInKinds.contains(kind)) return kind;
  return '$kind:${name.trim().toLowerCase()}';
}

/// Follows the audio output music plays on, on Android and iOS, so lyrics
/// timing can use that output's own. Elsewhere [current] stays null.
class LyricsOutputWatcher {
  LyricsOutputWatcher({
    bool? supported,
    Future<AudioRouteInfo?> Function()? readRoute,
    Stream<Set<AudioDevice>> Function()? devices,
    this.settle = const Duration(seconds: 1),
  }) : _supported = supported ?? (Platform.isAndroid || Platform.isIOS),
       _readRoute = readRoute ?? readAudioRouteInfo,
       _devicesStream = devices ?? _sessionDevices;

  static final instance = LyricsOutputWatcher();

  /// The connected devices now and after each change.
  static Stream<Set<AudioDevice>> _sessionDevices() async* {
    yield* (await AudioSession.instance).devicesStream;
  }

  final bool _supported;
  final Future<AudioRouteInfo?> Function() _readRoute;
  final Stream<Set<AudioDevice>> Function() _devicesStream;

  /// How long after a device comes or goes the output is read again, since
  /// the route may follow it a moment later.
  final Duration settle;

  /// The output music plays on now; null until known.
  final ValueNotifier<LyricsOutput?> current = ValueNotifier(null);

  bool _started = false;
  StreamSubscription<Set<AudioDevice>>? _devices;
  AppLifecycleListener? _lifecycle;
  Timer? _settling;
  Set<AudioDevice> _connected = const {};
  int _reads = 0;

  /// Starts following the output, once.
  void start() {
    if (_started || !_supported) return;
    _started = true;
    _lifecycle = AppLifecycleListener(onResume: () => unawaited(refresh()));
    // It also sends the devices present now.
    _devices = _devicesStream().listen(
      _devicesChanged,
      onError: (Object error) =>
          _log.w('Cannot follow the audio output: $error'),
    );
  }

  void _devicesChanged(Set<AudioDevice> devices) {
    _connected = devices;
    unawaited(refresh());
    _settling?.cancel();
    _settling = Timer(settle, () => unawaited(refresh()));
  }

  /// Reads the output again: the route's own answer where the platform
  /// gives one, else the likeliest connected device.
  Future<void> refresh() async {
    if (!_started) return;
    final read = ++_reads;
    final device = (await _readRoute())?.device;
    if (read != _reads || !_started) return;
    final guess = device == null ? likelyMediaOutput(_connected) : null;
    final output = device != null
        ? LyricsOutput(device.type, device.name)
        : guess != null
        ? LyricsOutput(guess.type, guess.name)
        : null;
    if (output != null) current.value = output;
  }

  @visibleForTesting
  void stop() {
    _started = false;
    _settling?.cancel();
    _settling = null;
    _lifecycle?.dispose();
    _lifecycle = null;
    unawaited(_devices?.cancel());
    _devices = null;
  }
}

/// audio_session's output types in the native audio route's words
/// (`AudioRouteDevice.type`), in the order Android's audio policy picks a
/// media output: a hearing aid, then Bluetooth, then a wire, then the
/// speaker.
const _mediaOutputTypes = {
  AudioDeviceType.hearingAid: 'hearing_aid',
  AudioDeviceType.bluetoothA2dp: 'bluetooth',
  AudioDeviceType.bluetoothLe: 'bluetooth_le',
  AudioDeviceType.carAudio: 'car',
  AudioDeviceType.airPlay: 'airplay',
  AudioDeviceType.wiredHeadphones: 'wired_headphones',
  AudioDeviceType.wiredHeadset: 'wired_headset',
  AudioDeviceType.lineAnalog: 'line',
  AudioDeviceType.lineDigital: 'line',
  AudioDeviceType.auxLine: 'line',
  AudioDeviceType.usbAudio: 'usb',
  AudioDeviceType.hdmi: 'hdmi',
  AudioDeviceType.hdmiArc: 'hdmi',
  AudioDeviceType.dock: 'dock',
  AudioDeviceType.builtInSpeaker: 'speaker',
};

/// The output music most likely plays on among the connected [devices], in
/// the native route's words, for Android before 13, which lists them
/// without saying which one is used. Null without any known output.
({String type, String name})? likelyMediaOutput(Iterable<AudioDevice> devices) {
  final ranks = _mediaOutputTypes.keys.toList();
  AudioDevice? best;
  var bestRank = ranks.length;
  for (final device in devices) {
    if (!device.isOutput) continue;
    final rank = ranks.indexOf(device.type);
    if (rank < 0 || rank >= bestRank) continue;
    bestRank = rank;
    best = device;
  }
  if (best == null) return null;
  return (type: _mediaOutputTypes[best.type]!, name: best.name.trim());
}
