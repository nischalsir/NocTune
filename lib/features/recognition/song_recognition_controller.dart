// Mornye's song recognition (lib/providers/music_recognition_provider.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune's microphone
// channel and settings, without the shape Mornye draws from the beat.

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../app/providers.dart';
import '../../third_party/mornye/song_recognition.dart';

/// The phone's microphone. Open only while [listen] is listened to.
class SongMicrophone {
  const SongMicrophone();

  static const _channel = EventChannel('noctune/microphone');

  /// Asks for access, showing the system's question if it still can.
  Future<PermissionStatus> request() => Permission.microphone.request();

  Future<void> openSettings() => openAppSettings();

  /// 16 kHz mono sound, 16 bits a sample.
  Stream<Uint8List> listen() =>
      _channel.receiveBroadcastStream().map((chunk) => chunk as Uint8List);
}

/// Both replaced in tests.
final songMicrophoneProvider = Provider<SongMicrophone>(
  (ref) => const SongMicrophone(),
);
final songRecognizerProvider = Provider<SongRecognizer>((ref) => recognizeSong);

/// The songs recognized before, newest first, each once.
class RecognizedSongs extends Notifier<List<RecognizedSong>> {
  static const _key = 'recognized_songs';
  static const limit = 100;

  @override
  List<RecognizedSong> build() {
    final saved = ref.watch(sharedPreferencesProvider).getString(_key);
    try {
      return [
        for (final entry in jsonDecode(saved ?? '[]') as List<Object?>)
          ?RecognizedSong.fromJson(entry),
      ];
    } on Object {
      return const [];
    }
  }

  void add(RecognizedSong song) => _save(
    [
      song,
      for (final earlier in state)
        if (earlier.historyKey != song.historyKey) earlier,
    ].take(limit).toList(),
  );

  void clear() => _save(const []);

  void _save(List<RecognizedSong> songs) {
    state = songs;
    ref.read(sharedPreferencesProvider).setString(_key, jsonEncode(songs));
  }
}

final recognizedSongsProvider =
    NotifierProvider<RecognizedSongs, List<RecognizedSong>>(
      RecognizedSongs.new,
    );

enum RecognitionPhase {
  idle,
  listening,

  /// The microphone is off and the last answer is on its way.
  searching,
  found,
  noMatch,

  /// Nothing worth asking about was heard.
  quiet,
  noMicrophone,
  denied,
  failed,
}

@immutable
class SongRecognitionState {
  const SongRecognitionState({
    this.phase = RecognitionPhase.idle,
    this.song,
    this.failure,
    this.blocked = false,
    this.progress = 0,
    this.level = 0,
  });

  final RecognitionPhase phase;
  final RecognizedSong? song;

  /// Why the service didn't answer, when it [RecognitionPhase.failed].
  final RecognitionFailure? failure;

  /// Access was refused for good, and only the system's settings give it.
  final bool blocked;

  /// How much of the longest listen is over, 0 to 1.
  final double progress;

  /// How loud it is, 0 to 1.
  final double level;

  bool get busy =>
      phase == RecognitionPhase.listening ||
      phase == RecognitionPhase.searching;
}

/// Listens for up to twelve seconds and asks the service after four, eight
/// and twelve of them, each time with all that was heard, until it knows the
/// song. Cancelling or leaving the page turns the microphone off at once.
class SongRecognitionController extends Notifier<SongRecognitionState> {
  static const _checkpoints = [4, 8, 12];
  static const _longest = 12 * recognitionBytesPerSecond;

  /// For a microphone that hands over sound slowly, or none.
  static const _patience = Duration(seconds: 15);

  /// Goes up whenever a listen ends, so what still comes from it is ignored.
  int _session = 0;
  StreamSubscription<Uint8List>? _sound;
  Timer? _timeout;
  final _heard = BytesBuilder();
  int _sent = 0;
  bool _asking = false;
  bool _unknown = false;

  @override
  SongRecognitionState build() {
    ref.onDispose(() {
      _session++;
      _close();
    });
    return const SongRecognitionState();
  }

  bool get _open => _sound != null;

  Future<void> start() async {
    if (state.busy) return;
    final session = ++_session;
    _heard.clear();
    _sent = 0;
    _asking = false;
    _unknown = false;
    state = const SongRecognitionState(phase: RecognitionPhase.listening);
    final microphone = ref.read(songMicrophoneProvider);
    final access = await microphone.request();
    if (session != _session) return;
    if (!access.isGranted) {
      _end(
        SongRecognitionState(
          phase: RecognitionPhase.denied,
          blocked: access.isPermanentlyDenied || access.isRestricted,
        ),
      );
      return;
    }
    _sound = microphone.listen().listen(
      (chunk) => _hear(session, chunk),
      onError: (Object _) => _stop(session),
      onDone: () => _stop(session),
    );
    _timeout = Timer(_patience, () => _stop(session));
  }

  /// Stops listening and shows nothing for it.
  void cancel() => _end(const SongRecognitionState());

  /// Shows a song recognized before.
  void show(RecognizedSong song) {
    if (state.busy) return;
    state = SongRecognitionState(phase: RecognitionPhase.found, song: song);
  }

  void _hear(int session, Uint8List chunk) {
    if (session != _session || !_open) return;
    final room = _longest - _heard.length;
    _heard.add(chunk.length > room ? chunk.sublist(0, room) : chunk);
    state = SongRecognitionState(
      phase: RecognitionPhase.listening,
      progress: _heard.length / _longest,
      level: pcmLevel(chunk),
    );
    if (_heard.length >= _longest) {
      _stop(session);
    } else {
      _askIfDue(session);
    }
  }

  /// Turns the microphone off and works with what there is.
  void _stop(int session) {
    if (session != _session || !_open) return;
    _close();
    if (_heard.isEmpty) {
      _end(const SongRecognitionState(phase: RecognitionPhase.noMicrophone));
    } else if (_asking) {
      state = const SongRecognitionState(phase: RecognitionPhase.searching);
    } else {
      _askIfDue(session);
    }
  }

  /// Asks when the next checkpoint is reached, or with the rest once the
  /// microphone is off. With nothing more to ask, it wasn't recognized.
  void _askIfDue(int session) {
    if (_asking) return;
    if (_open) {
      final due = _checkpoints
          .map((seconds) => seconds * recognitionBytesPerSecond)
          .where((bytes) => bytes > _sent)
          .firstOrNull;
      if (due == null || _heard.length < due) return;
    } else if (_heard.length <= _sent) {
      _end(
        SongRecognitionState(
          phase: _unknown ? RecognitionPhase.noMatch : RecognitionPhase.quiet,
        ),
      );
      return;
    }
    unawaited(_ask(session));
  }

  Future<void> _ask(int session) async {
    _asking = true;
    _sent = _heard.length;
    if (!_open) {
      state = const SongRecognitionState(phase: RecognitionPhase.searching);
    }
    final answer = await ref.read(songRecognizerProvider)(_heard.toBytes());
    if (session != _session) return;
    _asking = false;
    switch (answer) {
      case SongFound(:final song):
        ref.read(recognizedSongsProvider.notifier).add(song);
        _end(SongRecognitionState(phase: RecognitionPhase.found, song: song));
      case RecognitionFailed(:final failure):
        _end(
          SongRecognitionState(
            phase: RecognitionPhase.failed,
            failure: failure,
          ),
        );
      case SongUnknown():
        _unknown = true;
        _askIfDue(session);
      case SongInaudible():
        _unknown = false;
        _askIfDue(session);
    }
  }

  void _end(SongRecognitionState result) {
    _session++;
    _close();
    _heard.clear();
    state = result;
  }

  void _close() {
    _timeout?.cancel();
    _timeout = null;
    unawaited(_sound?.cancel());
    _sound = null;
  }
}

final songRecognitionProvider =
    NotifierProvider.autoDispose<
      SongRecognitionController,
      SongRecognitionState
    >(SongRecognitionController.new);
