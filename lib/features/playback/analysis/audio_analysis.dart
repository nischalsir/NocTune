import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../../app/providers.dart';
import '../../../core/tr.dart';
import '../../../data/models/track.dart';
import 'hires_report.dart';
import 'spectral_cutoff.dart';
import 'spectrogram_colors.dart';

/// The levels of one channel. A level is null for silence.
typedef ChannelLevels = ({double? peakDb, double? rmsDb, int peakCount});

/// What reading a whole song found: its levels, and its spectrograms.
class AudioAnalysis {
  const AudioAnalysis({
    required this.mime,
    required this.sampleRate,
    required this.bitDepth,
    required this.frames,
    required this.peakDb,
    required this.rmsDb,
    required this.lufs,
    required this.truePeakDb,
    required this.channels,
    required this.rows,
    required this.columns,
    required this.planes,
    required this.cutoffHz,
  });

  factory AudioAnalysis._from(Map<String, Object?> map, {double? cutoffHz}) =>
      AudioAnalysis(
        mime: map['mime'] as String? ?? '',
        sampleRate: map['sampleRate']! as int,
        bitDepth: map['bits'] as int? ?? 0,
        frames: map['frames']! as int,
        peakDb: _level(map['peakDb']),
        rmsDb: _level(map['rmsDb']),
        lufs: _level(map['lufs']),
        truePeakDb: _level(map['truePeakDb']),
        channels: [
          for (final channel in map['channelStats']! as List)
            (
              peakDb: _level((channel as Map)['peakDb']),
              rmsDb: _level(channel['rmsDb']),
              peakCount: channel['peakCount'] as int,
            ),
        ],
        rows: map['rows']! as int,
        columns: map['columns']! as int,
        planes: (map['planes']! as List).cast<Uint8List>(),
        cutoffHz: cutoffHz ?? _level(map['cutoffHz']),
      );

  final String mime;
  final int sampleRate;

  /// Zero for lossy audio, which stores none, and for floating point.
  final int bitDepth;

  /// The number of samples of each channel.
  final int frames;
  final double? peakDb;
  final double? rmsDb;
  final double? lufs;
  final double? truePeakDb;
  final List<ChannelLevels> channels;

  /// The size of each of [planes]: from the lowest pitch up, a byte for each
  /// moment from 0 at -120 dB to 255 at full scale.
  final int rows;
  final int columns;

  /// All channels together, then each on its own where there are several.
  final List<Uint8List> planes;

  /// Where the music ends, or null when that didn't show.
  final double? cutoffHz;

  double get nyquist => sampleRate / 2;
  double get seconds => frames / sampleRate;

  /// How far the loudest sample is above the average level.
  double? get dynamicRange => switch ((peakDb, rmsDb)) {
    (final peak?, final rms?) => peak - rms,
    _ => null,
  };

  /// Samples at full scale. One that merely is the loudest doesn't count.
  int get clipped => [
    for (final channel in channels)
      if ((channel.peakDb ?? -100) >= -0.1) channel.peakCount,
  ].fold(0, (sum, count) => sum + count);

  static double? _level(Object? value) =>
      value is num && value.isFinite ? value.toDouble() : null;

  Map<String, Object?> _facts() => {
    'mime': mime,
    'sampleRate': sampleRate,
    'bits': bitDepth,
    'frames': frames,
    'peakDb': peakDb,
    'rmsDb': rmsDb,
    'lufs': lufs,
    'truePeakDb': truePeakDb,
    'channelStats': [
      for (final channel in channels)
        {
          'peakDb': channel.peakDb,
          'rmsDb': channel.rmsDb,
          'peakCount': channel.peakCount,
        },
    ],
    'rows': rows,
    'columns': columns,
    'planes': planes.length,
    'cutoffHz': cutoffHz,
  };
}

/// How loud a song is, with the power of each 400 ms of it, from which the
/// loudness of an album is worked out.
class SongLoudness {
  const SongLoudness({
    required this.lufs,
    required this.peak,
    required this.blocks,
  });

  final double lufs, peak;
  final Float64List blocks;
}

/// The song's codec is one NocTune can't decode to samples.
class UnsupportedAudioException implements Exception {
  const UnsupportedAudioException(this.codec);
  final String codec;

  @override
  String toString() => 'NocTune cannot read this kind of audio: $codec';
}

/// Reading the song failed.
class AudioAnalysisException implements Exception {
  const AudioAnalysisException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Work on a song that can be given up. [result] then never completes.
class AnalysisRequest<T> {
  AnalysisRequest(this.result, this.cancel);
  final Future<T> result;
  final VoidCallback cancel;
}

final audioAnalysisServiceProvider = Provider<AudioAnalysisService>(
  (ref) => AudioAnalysisService(
    p.join(
      p.dirname(ref.watch(appPathsProvider).coverDir),
      'audio_analysis_cache',
    ),
  ),
);

/// Reads whole songs on the phone for the audio info sheet. Playback goes on
/// meanwhile, and nothing leaves the phone.
class AudioAnalysisService {
  AudioAnalysisService(this.cacheDir);

  /// Where finished analyses are kept, one file for each song.
  final String cacheDir;

  static const _channel = MethodChannel('noctune/audio_analysis');
  static const _maxCacheBytes = 32 * 1024 * 1024;
  static int _lastId = 0;

  /// Only a song on this phone: one from the internet would have to be
  /// fetched whole first.
  static bool supports(Track track) =>
      defaultTargetPlatform == TargetPlatform.android &&
      track.id != 0 &&
      !track.uri.startsWith('http');

  File _cacheFile(Track track, [String kind = 'bin']) => File(
    p.join(
      cacheDir,
      // A file that was replaced has another size, so its analysis is not
      // taken for the new one's.
      '${sha1.convert(utf8.encode('${track.uri}|${track.sizeBytes}'))}.$kind',
    ),
  );

  /// The analysis kept from an earlier look, or null.
  Future<AudioAnalysis?> cached(Track track) async {
    final file = _cacheFile(track);
    try {
      if (!await file.exists()) return null;
      final analysis = await compute(_decode, await file.readAsBytes());
      // The least recently seen goes first when there is no more room.
      await file.setLastModified(DateTime.now());
      return analysis;
    } catch (_) {
      return null; // An unreadable file is only a missing one.
    }
  }

  AnalysisRequest<AudioAnalysis> measure(Track track) {
    final request = _invoke(track, 'measure');
    return AnalysisRequest(
      request.result.then((map) async {
        final analysis = await compute(_finish, map);
        unawaited(_keep(_cacheFile(track), () => compute(_encode, analysis)));
        return analysis;
      }),
      request.cancel,
    );
  }

  /// Checks a lossless file for damage and for signs of a poorer source.
  AnalysisRequest<HiResCheckResult> inspect(Track track) {
    final request = _invoke(track, 'inspect');
    return AnalysisRequest(
      request.result.then((map) {
        unawaited(
          _keep(_cacheFile(track, 'report'), () async {
            // Not JSON, which has no word for the level of silence.
            final bytes = const StandardMessageCodec().encodeMessage(map)!;
            return bytes.buffer.asUint8List(0, bytes.lengthInBytes);
          }),
        );
        return HiResCheckResult.fromJson(map);
      }),
      request.cancel,
    );
  }

  /// What [inspect] found on an earlier look, or null.
  Future<HiResCheckResult?> cachedReport(Track track) async {
    try {
      final bytes = await _cacheFile(track, 'report').readAsBytes();
      final kept = const StandardMessageCodec().decodeMessage(
        ByteData.sublistView(bytes),
      );
      return HiResCheckResult.fromJson((kept as Map).cast());
    } on Object {
      return null; // An unreadable file is only a missing one.
    }
  }

  /// How loud the song is in LUFS; null for silence and for one that can't
  /// be read.
  Future<double?> loudness(Track track) async {
    try {
      final found = await _invoke(track, 'loudness').result;
      return AudioAnalysis._level(found['lufs']);
    } on Exception {
      return null;
    }
  }

  /// How loud the song is, for its tags; null for silence.
  Future<SongLoudness?> measureLoudness(Track track) async {
    final found = await _invoke(track, 'loudness').result;
    final lufs = AudioAnalysis._level(found['lufs']);
    if (found['whole'] != true) {
      throw AudioAnalysisException(tr('The song could not be read whole.'));
    }
    return lufs == null
        ? null
        : SongLoudness(
            lufs: lufs,
            peak: (found['peak']! as num).toDouble(),
            blocks: found['blocks']! as Float64List,
          );
  }

  /// Writes the song's audio to a new file at [to]. [bitrate] is in bits a
  /// second, and only counts for AAC.
  AnalysisRequest<void> convert(
    Track track, {
    required String to,
    required String format,
    required int bitrate,
    int maxBits = 0,
    int maxRate = 0,
    String dither = 'none',
  }) => _invoke(track, 'convert', {
    'maxBits': maxBits,
    'maxRate': maxRate,
    'dither': dither,
    'to': to,
    'format': format,
    'bitrate': bitrate,
  });

  /// The file's ReplayGain tags by their lower-case names.
  Future<Map<String, Object?>> gainTags(Track track) async {
    try {
      return await _invoke(track, 'gainTags').result;
    } on Exception {
      return const {};
    }
  }

  /// [seconds] of the song at [uri] from [offset] seconds on, as 16-bit mono
  /// at 11025 Hz; null where it can't be read. A [whole] song is read beside
  /// shorter parts of others.
  Future<Uint8List?> window(
    String uri,
    double offset,
    double seconds, {
    int rate = 11025,
    bool whole = false,
  }) async {
    try {
      return await _channel.invokeMethod<Uint8List>('window', {
        'id': ++_lastId,
        'uri': uri,
        'offsetMs': (offset * 1000).round(),
        'seconds': seconds,
        'rate': rate,
        'whole': whole,
      });
    } on Exception {
      return null;
    }
  }

  /// Whether the phone charges now.
  Future<bool> charging() async {
    try {
      return await _channel.invokeMethod<bool>('charging') ?? false;
    } on Exception {
      return false;
    }
  }

  /// Draws one of the planes of [analysis].
  Future<ui.Image> picture(AudioAnalysis analysis, int plane) async {
    final (:rows, :columns) = analysis.rows > 0
        ? (rows: analysis.rows, columns: analysis.columns)
        : throw StateError('no spectrogram');
    final pixels = await compute(_paint, (analysis.planes[plane], columns));
    final done = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      pixels,
      columns,
      rows,
      ui.PixelFormat.rgba8888,
      done.complete,
    );
    return done.future;
  }

  /// How much the kept analyses take, in bytes.
  Future<({int files, int bytes})> cacheSize() async {
    final files = await _files();
    var total = 0;
    for (final file in files) {
      total += (await file.stat()).size;
    }
    return (
      files: files.where((file) => file.path.endsWith('.bin')).length,
      bytes: total,
    );
  }

  Future<void> clearCache() async {
    for (final file in await _files()) {
      await file.delete();
    }
  }

  AnalysisRequest<Map<String, Object?>> _invoke(
    Track track,
    String method, [
    Map<String, Object?> more = const {},
  ]) {
    final id = ++_lastId;
    final done = Completer<Map<String, Object?>>();
    unawaited(
      _channel
          .invokeMapMethod<String, Object?>(method, {
            'id': id,
            'uri': track.uri,
            'durationMs': track.duration.inMilliseconds,
            ...more,
          })
          .then(
            (map) => done.complete(map ?? const {}),
            onError: (Object error) {
              if (error is! PlatformException) {
                done.completeError(AudioAnalysisException('$error'));
              } else if (error.code == 'unsupported') {
                done.completeError(
                  UnsupportedAudioException(error.message ?? ''),
                );
              } else if (error.code != 'cancelled') {
                done.completeError(AudioAnalysisException(error.message ?? ''));
              }
            },
          ),
    );
    return AnalysisRequest(
      done.future,
      () => unawaited(
        _channel.invokeMethod<void>('cancel', {'id': id}).catchError((_) {}),
      ),
    );
  }

  Future<List<File>> _files() async {
    final folder = Directory(cacheDir);
    if (!await folder.exists()) return const [];
    return [
      await for (final entry in folder.list())
        if (entry is File) entry,
    ];
  }

  Future<void> _keep(File file, Future<List<int>> Function() read) async {
    try {
      await Directory(cacheDir).create(recursive: true);
      // Written beside it first, so a kept file is always a whole one.
      final part = File('${file.path}.part');
      await part.writeAsBytes(await read());
      await part.rename(file.path);
      final kept = [
        for (final file in await _files()) (file, await file.stat()),
      ]..sort((a, b) => b.$2.modified.compareTo(a.$2.modified));
      var total = 0;
      for (final (file, stat) in kept) {
        total += stat.size;
        if (total > _maxCacheBytes) await file.delete();
      }
    } on FileSystemException {
      // No room: the next look measures it again.
    }
  }

  static AudioAnalysis _finish(Map<String, Object?> map) {
    final analysis = AudioAnalysis._from(map);
    // The estimate wants the highest pitch first.
    final (:rows, :columns) = (rows: analysis.rows, columns: analysis.columns);
    final flipped = Uint8List(rows * columns);
    for (var y = 0; y < rows; y++) {
      flipped.setRange(
        y * columns,
        (y + 1) * columns,
        analysis.planes.first,
        (rows - 1 - y) * columns,
      );
    }
    return AudioAnalysis._from(
      map,
      cutoffHz: estimateEffectiveSpectralCutoffHz(
        intensity: flipped,
        width: columns,
        height: rows,
        maxFrequencyHz: analysis.nyquist,
      ),
    );
  }

  static List<int> _encode(AudioAnalysis analysis) {
    final facts = utf8.encode(jsonEncode(analysis._facts()));
    final bytes = BytesBuilder()
      ..add((ByteData(4)..setUint32(0, facts.length)).buffer.asUint8List())
      ..add(facts);
    analysis.planes.forEach(bytes.add);
    return gzip.encode(bytes.takeBytes());
  }

  static AudioAnalysis _decode(Uint8List packed) {
    final bytes = Uint8List.fromList(gzip.decode(packed));
    final start = 4 + ByteData.sublistView(bytes).getUint32(0);
    final facts = jsonDecode(
      utf8.decode(bytes.sublist(4, start)),
    ) as Map<String, Object?>;
    final size = (facts['rows']! as int) * (facts['columns']! as int);
    return AudioAnalysis._from({
      ...facts,
      'planes': [
        for (var i = 0; i < (facts['planes']! as int); i++)
          bytes.sublist(start + i * size, start + (i + 1) * size),
      ],
    });
  }

  /// Colours a plane, with the highest pitch at the top.
  static Uint8List _paint((Uint8List, int) work) {
    final (plane, columns) = work;
    final colors = spectrogramPalette();
    final rows = plane.length ~/ columns;
    final pixels = Uint32List(plane.length);
    for (var y = 0; y < rows; y++) {
      final from = (rows - 1 - y) * columns;
      for (var x = 0; x < columns; x++) {
        pixels[y * columns + x] = colors[plane[from + x]];
      }
    }
    return pixels.buffer.asUint8List();
  }
}
