// From Mornye (lib/services/song_analysis.dart and song_feature_analyzer.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder. Changed for NocTune:
// songs are `file://` addresses, their parts come straight from the decoder,
// and there are no network Libraries.

import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';

import 'autoplay_rank.dart';
import 'autoplay_signal.dart';
import 'autoplay_sound_signal.dart';
import 'song_analysis_store.dart';
import 'song_feature_extractor.dart';

/// A Library song's address.
typedef SongAnalysisLibrarySong = ({String source, Duration? duration});

/// Decodes [seconds] of a song from [offset] on, as mono 16-bit samples at
/// [songFeatureRate]. Null where that is not possible.
typedef SongWindowReader = Future<Uint8List?> Function(
  String source,
  double offset,
  double seconds,
);

class SongAnalysisProgress {
  const SongAnalysisProgress({
    required this.analyzed,
    required this.total,
    this.skipped = 0,
  });

  final int analyzed, total, skipped;

  int get completed => analyzed + skipped;
}

enum _Outcome { analyzed, failed, missing, unavailable, skipped }

/// Analyzes how each local Library song sounds, once, in the background, so
/// Autoplay can pick songs that sound like the session. One song at a time,
/// with rests several times longer than the work, and never while a song has
/// just started or AutoMix is mixing. The song playing is analyzed soon after
/// it starts, on battery too. Everything stays on the device.
class SongAnalysis {
  SongAnalysis({
    required this._librarySongs,
    required this._read,
    required this._isCharging,
    required this._mixing,
    SongAnalysisStore? store,
    this._stamp = _stampOf,
    this._wait = _delay,
  }) : _store = store ?? SongAnalysisStore();

  final SongAnalysisStore _store;
  final SongWindowReader _read;
  final Future<List<SongAnalysisLibrarySong>> Function() _librarySongs;
  final Future<SongFileStamp?> Function(String) _stamp;
  final Future<bool> Function() _isCharging;
  final bool Function() _mixing;
  final Future<void> Function(Duration) _wait;

  static const windowSeconds = 24.0;
  static const _startDelay = Duration(seconds: 90);
  static const _resumeDelay = Duration(seconds: 10);
  static const _currentDelay = Duration(seconds: 20);
  static const _busyRecheck = Duration(seconds: 15);
  static const _chargingRecheck = Duration(minutes: 5);
  static const _retryLater = Duration(hours: 1);
  static const _nextPass = Duration(minutes: 30);
  static const _minimumRest = Duration(seconds: 2);
  static const _restFactor = 4;

  /// How many Library songs are analyzed, once known.
  final progress = ValueNotifier<SongAnalysisProgress?>(null);
  final _libraryOutcomes = <String, _Outcome>{};

  bool _on = false, _onlyWhileCharging = true;
  String? _currentSource;
  final _sinceChange = Stopwatch();
  int _sweepGeneration = 0, _currentGeneration = 0;
  Future<void> _tail = Future<void>.value();

  static Future<void> _delay(Duration delay) => Future<void>.delayed(delay);

  static Future<SongFileStamp?> _stampOf(String source) async {
    final stat = await File.fromUri(Uri.parse(source)).stat();
    if (stat.type != FileSystemEntityType.file) return null;
    return (size: stat.size, modified: stat.modified.millisecondsSinceEpoch);
  }

  bool get _busy =>
      _mixing() ||
      (_sinceChange.isRunning && _sinceChange.elapsed < _currentDelay);

  /// Where the windows start, in seconds, to skip intros. Unknown durations
  /// start past most intros; a short song gets one window from its middle.
  static List<double> windowOffsets(Duration? duration) {
    final seconds = (duration?.inMilliseconds ?? 0) / 1000;
    if (seconds <= 0) return const [30, 90];
    if (seconds < 2 * windowSeconds + 6) {
      return [max(0, (seconds - windowSeconds) / 2)];
    }
    return [
      for (final share in const [0.3, 0.6])
        min(seconds * share, seconds - windowSeconds),
    ];
  }

  /// Runs [action] after the analysis before it, so one runs at a time.
  Future<T> _exclusive<T>(Future<T> Function() action) {
    final result = _tail.then((_) => action());
    _tail = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  /// Turns the sweep of the Library [on] or off, on battery too unless
  /// [onlyWhileCharging].
  void configure({required bool on, required bool onlyWhileCharging}) {
    if (on == _on && onlyWhileCharging == _onlyWhileCharging) return;
    final starting = _currentSource == null && !_on;
    _on = on;
    _onlyWhileCharging = onlyWhileCharging;
    if (on) {
      _schedule(starting ? _startDelay : _resumeDelay);
    } else {
      _sweepGeneration++;
      _currentGeneration++;
    }
  }

  /// The song at [source] plays now; null for one that isn't on this phone.
  void nowPlaying(String? source, Duration? duration) {
    if (source == _currentSource) return;
    _currentSource = source;
    _sinceChange
      ..reset()
      ..start();
    final generation = ++_currentGeneration;
    if (source == null || !_on) return;
    bool current() => generation == _currentGeneration && _on;
    unawaited(
      _wait(_currentDelay).then((_) async {
        while (current() && _mixing()) {
          await _wait(_busyRecheck);
        }
        if (current()) await _analyze((source: source, duration: duration));
      }),
    );
  }

  void _schedule(Duration delay) {
    final generation = ++_sweepGeneration;
    unawaited(
      _wait(delay).then((_) {
        if (generation == _sweepGeneration) return _sweepLibrary(generation);
      }),
    );
  }

  Future<void> _sweepLibrary(int generation) async {
    bool current() => generation == _sweepGeneration && _on;
    Future<bool> allowed() async =>
        current() && (!_onlyWhileCharging || await _isCharging());
    if (!await allowed()) {
      if (current()) _schedule(_chargingRecheck);
      return;
    }
    final List<SongAnalysisLibrarySong> work;
    try {
      work = await _plan();
    } on Exception {
      if (current()) _schedule(_retryLater);
      return;
    }
    var unavailable = 0;
    for (final song in work) {
      if (!await allowed()) {
        if (current()) _schedule(_chargingRecheck);
        return;
      }
      while (current() && _busy) {
        await _wait(_busyRecheck);
      }
      if (!current()) return;
      final watch = Stopwatch()..start();
      final outcome = await _analyze(song);
      if (outcome == _Outcome.skipped) continue;
      if (outcome == _Outcome.unavailable) {
        if (++unavailable >= 3) {
          if (current()) _schedule(_retryLater);
          return;
        }
      } else {
        unavailable = 0;
      }
      await _wait(_minimumRest + watch.elapsed * _restFactor);
    }
    if (current()) _schedule(_nextPass);
  }

  /// The Library songs that still need analysis; publishes the progress.
  List<SongAnalysisLibrarySong> _survey(
    List<SongAnalysisLibrarySong> songs,
    Map<String, SongAnalysisRecord> records,
  ) {
    final work = <SongAnalysisLibrarySong>[];
    final outcomes = <String, _Outcome>{};
    for (final song in songs) {
      final record = records[song.source];
      final known = record?.version == SongAnalysisStore.version;
      outcomes[song.source] = known
          ? (record!.failed ? _Outcome.failed : _Outcome.analyzed)
          : _libraryOutcomes[song.source] == _Outcome.missing
          ? _Outcome.missing
          : _Outcome.unavailable;
      if (!known || record!.failed) work.add(song);
    }
    _libraryOutcomes
      ..clear()
      ..addAll(outcomes);
    _publishProgress();
    return work;
  }

  void _publishProgress() {
    int count(Set<_Outcome> wanted) =>
        _libraryOutcomes.values.where(wanted.contains).length;
    progress.value = SongAnalysisProgress(
      analyzed: count({_Outcome.analyzed}),
      skipped: count({_Outcome.failed, _Outcome.missing}),
      total: _libraryOutcomes.length,
    );
  }

  _Outcome _recordOutcome(String source, _Outcome outcome) {
    if (_libraryOutcomes.containsKey(source) &&
        _libraryOutcomes[source] != outcome) {
      _libraryOutcomes[source] = outcome;
      _publishProgress();
    }
    return outcome;
  }

  /// Library songs that still need analysis. Rows of files the Library no
  /// longer has are removed on the way.
  Future<List<SongAnalysisLibrarySong>> _plan() => _exclusive(() async {
    final songs = await _librarySongs();
    final records = await _store.records();
    final sources = {for (final song in songs) song.source};
    await _store.remove([
      for (final source in records.keys)
        if (!sources.contains(source) && source != _currentSource) source,
    ]);
    return _survey(songs, records);
  });

  /// Analyzes [song] unless this version analyzed or failed on the file as
  /// it is. Sweeps check only songs without a current analysis, so a
  /// changed file is analyzed again when it plays.
  Future<_Outcome> _analyze(SongAnalysisLibrarySong song) =>
      _exclusive(() async {
        if (!_on) return _Outcome.skipped;
        try {
          final source = song.source;
          final stamp = await _stamp(source);
          if (stamp == null) {
            // The file is gone.
            await _store.remove([source]);
            return _recordOutcome(source, _Outcome.missing);
          }
          final record = (await _store.records([source]))[source];
          if (record != null &&
              record.version == SongAnalysisStore.version &&
              record.stamp == stamp) {
            _recordOutcome(
              source,
              record.failed ? _Outcome.failed : _Outcome.analyzed,
            );
            return _Outcome.skipped;
          }
          final windows = <Uint8List>[];
          for (final offset in windowOffsets(song.duration)) {
            final window = await _read(source, offset, windowSeconds);
            if (!_on) return _Outcome.unavailable;
            // A later window may only have started past the end.
            if (window == null) break;
            if (window.length >= songFeatureRate * 2) windows.add(window);
          }
          final features = windows.isEmpty
              ? null
              : await compute(describeSong, windows, debugLabel: 'song-sound');
          if (!_on) return _Outcome.unavailable;
          await _store.save(source, stamp, features);
          return _recordOutcome(
            source,
            features == null ? _Outcome.failed : _Outcome.analyzed,
          );
        } on Exception {
          return _Outcome.unavailable;
        }
      });

  /// Counts the analyzed Library songs now.
  Future<void> refreshProgress() => _exclusive(() async {
    try {
      _survey(await _librarySongs(), await _store.records());
    } on Exception {
      // The count stays as it was.
    }
  });

  /// Forgets every analysis. While analysis is on, the Library is analyzed
  /// again from the start.
  Future<void> clear() async {
    _sweepGeneration++;
    await _exclusive(() async {
      await _store.clear();
      _libraryOutcomes.updateAll((_, _) => _Outcome.unavailable);
      if (progress.value != null) _publishProgress();
    });
    if (_on) _schedule(_resumeDelay);
  }

  /// How the songs of an Autoplay refill sound, or null while analysis is
  /// off or knows too little.
  Future<AutoplaySignal?> loadSignal({
    required Iterable<MixSong> session,
    required Iterable<MixSong> candidates,
  }) async {
    if (!_on) return null;
    try {
      final features = await _store.features({
        for (final song in session) song.source,
        for (final song in candidates) song.source,
      });
      return features.length < 2 ? null : SoundAutoplaySignal(features);
    } on Exception {
      return null;
    }
  }
}
