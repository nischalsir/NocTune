// From Mornye (lib/controllers/song_sound_check.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune:
// the readings of its own analysis.

import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import '../../../core/tr.dart';
import '../../../data/models/track.dart';
import '../../playback/analysis/audio_analysis.dart';
import '../../playback/analysis/hires_check_card.dart';
import '../../playback/analysis/hires_report.dart';

/// How loud a song is at each moment and each height of its sound, read from
/// its spectrogram: [columns] moments, [rows] bands from 0 Hz up.
class SoundMap {
  const SoundMap(this.columns, this.rows, this.levels);

  static const mapColumns = 160;
  static const mapRows = 50;

  final int columns;
  final int rows;

  /// 0 for silence to 1, row by row within each column.
  final Float32List levels;

  /// Below this part of the heard range a place counts as silent.
  static const _silent = 0.07;

  /// What the middle of a song's sound becomes, so that a loud and a quiet
  /// master both leave most of the picture faint and only its peaks bright.
  static const _middle = 0.11;

  /// The part of a song's sound below its brightest places.
  static const _bright = 0.94;

  static Future<SoundMap> of(AudioAnalysis analysis) =>
      compute(_read, (analysis.planes.first, analysis.rows, analysis.columns));

  static SoundMap _read((Uint8List, int, int) plane) {
    final (bytes, height, width) = plane;
    final sums = Float32List(mapColumns * mapRows);
    final counts = Float32List(mapColumns * mapRows);
    // Every other value is plenty for bands this wide.
    for (var y = 0; y < height; y += 2) {
      final row = y * mapRows ~/ height;
      for (var x = 0; x < width; x += 2) {
        final cell = x * mapColumns ~/ width * mapRows + row;
        sums[cell] += bytes[y * width + x] / 255;
        counts[cell]++;
      }
    }
    var loudest = 0.0;
    for (var i = 0; i < sums.length; i++) {
      if (counts[i] > 0) sums[i] /= counts[i];
      loudest = math.max(loudest, sums[i]);
    }
    // The analysis spans 120 dB; the lower part of it is not heard.
    final floor = math.max(0.0, loudest - 0.62);
    final span = math.max(0.05, loudest - floor);
    final heard = <double>[];
    for (var i = 0; i < sums.length; i++) {
      final level = ((sums[i] - floor) / span - _silent) / (1 - _silent);
      sums[i] = level.clamp(0.0, 1.0);
      if (sums[i] > 0) heard.add(sums[i]);
    }
    if (heard.isNotEmpty) {
      heard.sort();
      final bright = heard[(heard.length * _bright).floor()];
      final middle = (heard[heard.length ~/ 2] / bright).clamp(0.01, 0.99);
      final curve = (math.log(_middle) / math.log(middle)).clamp(1.0, 5.0);
      for (var i = 0; i < sums.length; i++) {
        sums[i] = math.pow(math.min(1, sums[i] / bright), curve).toDouble();
      }
    }
    return SoundMap(mapColumns, mapRows, sums);
  }

  /// The levels averaged into [across] moments of [up] bands each.
  Float32List levelsIn(int across, int up) {
    final result = Float32List(across * up);
    for (var column = 0; column < across; column++) {
      final left = column * columns ~/ across;
      final right = math.max(left + 1, (column + 1) * columns ~/ across);
      for (var row = 0; row < up; row++) {
        final low = row * rows ~/ up;
        final high = math.max(low + 1, (row + 1) * rows ~/ up);
        var sum = 0.0;
        for (var x = left; x < right; x++) {
          for (var y = low; y < high; y++) {
            sum += levels[x * rows + y];
          }
        }
        result[column * up + row] = sum / ((right - left) * (high - low));
      }
    }
    return result;
  }
}

/// Reads one song's sound: the numbers of its whole file, its spectrogram
/// and, for a lossless file, whether the file is what it claims. One tap runs
/// it all, and the result is kept for the next visit.
class SongSoundCheck extends ChangeNotifier {
  SongSoundCheck(this._service);

  final AudioAnalysisService _service;
  int _request = 0;
  bool _gone = false;
  Track? _track;
  AudioAnalysis? _data;
  SoundMap? _map;
  HiResCheckResult? _report;
  String? _error;
  String? _unsupportedCodec;
  VoidCallback? _cancel;
  bool _working = false;
  bool _watched = false;

  /// Whether an earlier check of the song still has to be looked for.
  bool _unread = false;

  AudioAnalysis? get data => _data;

  /// The drawing of the sound, which may come before the numbers.
  SoundMap? get map => _map;

  /// What the Hi-Res checker found in a lossless file.
  HiResCheckResult? get report => _report;
  String? get error => _error;
  bool get working => _working;

  /// The codec no analysis can read, if the song has one.
  String? get unsupportedCodec => _unsupportedCodec;

  /// Whether the last check ran on this visit, rather than being read back.
  bool get watched => _watched;

  bool get _authentic => HiResCheckCard.supports(_track!);

  /// Whether everything a check can find for this song is here.
  bool get isDone =>
      !_working && _data != null && (!_authentic || _report != null);

  /// Whether the song has a file that can be read.
  bool get canCheck => _track != null && _unsupportedCodec == null;

  /// Turns to [track], or to none while its file is gone. While the page is
  /// on its way in it is not yet [ready] for the result of an earlier check.
  void open(Track? track, {bool ready = true}) {
    final wanted = track != null && AudioAnalysisService.supports(track)
        ? track
        : null;
    if (wanted?.uri != _track?.uri || wanted?.sizeBytes != _track?.sizeBytes) {
      _request++;
      _cancel?.call();
      _track = wanted;
      _clear();
      _unread = canCheck;
      notifyListeners();
    }
    if (!_unread || !ready) return;
    _unread = false;
    if (!_working && _data == null) unawaited(_readBack(wanted!, _request));
  }

  void _clear() {
    _data = null;
    _map = null;
    _report = null;
    _error = null;
    _unsupportedCodec = null;
    _cancel = null;
    _working = false;
    _watched = false;
  }

  bool _isStale(int request) => _gone || request != _request;

  /// Shows an earlier check of the file, without reading the file again.
  Future<void> _readBack(Track track, int request) async {
    final data = await _service.cached(track);
    if (data == null || _isStale(request)) return;
    final map = await SoundMap.of(data);
    final report = await _service.cachedReport(track);
    if (_isStale(request) || _working) return;
    _data = data;
    _map = map;
    _report = report;
    notifyListeners();
  }

  /// Reads the whole file. Another tap while it runs does nothing.
  Future<void> check() async {
    final track = _track;
    if (track == null || _working || !canCheck) return;
    final request = ++_request;
    _clear();
    _working = true;
    _watched = true;
    notifyListeners();
    try {
      final measured = _service.measure(track);
      _cancel = measured.cancel;
      final data = await measured.result;
      final map = await SoundMap.of(data);
      if (_isStale(request)) return;
      // The drawing needs only half of the work, so it does not wait.
      _map = map;
      notifyListeners();
      HiResCheckResult? report;
      if (_authentic) {
        try {
          final inspected = _service.inspect(track);
          _cancel = inspected.cancel;
          report = await inspected.result;
        } on Exception {
          // The numbers stand on their own; a new check asks again.
        }
        if (_isStale(request)) return;
      }
      _data = data;
      _report = report;
      _cancel = null;
      _working = false;
      notifyListeners();
    } on UnsupportedAudioException catch (error) {
      if (_isStale(request)) return;
      _clear();
      _unsupportedCodec = error.codec;
      notifyListeners();
    } on Exception catch (error) {
      if (_isStale(request)) return;
      _clear();
      _error = error is AudioAnalysisException && error.message.isNotEmpty
          ? error.message
          : tr('This song could not be read');
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _gone = true;
    _request++;
    _cancel?.call();
    super.dispose();
  }
}
