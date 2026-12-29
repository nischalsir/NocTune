// The gain of a song is worked out as in Mornye
// (lib/services/playback_normalization.dart), https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune:
// a song without gain tags is measured, once, and what was found is kept.

import 'dart:io';

typedef _Gains = ({double? track, double? album});

/// Knows how much louder or quieter each song is to be played, so that they
/// all sound about as loud. It only reads the music files.
class VolumeLeveller {
  VolumeLeveller({
    required this.store,
    required this.readTags,
    required this.measure,
  });

  /// Where measured songs are kept: one a line, its loudness and its place.
  final File store;

  /// The ReplayGain tags of the song at a place, by lower-case name.
  final Future<Map<String, Object?>> Function(String uri) readTags;

  /// The loudness of the song at a place in LUFS; null when it has none.
  final Future<double?> Function(String uri) measure;

  /// The loudness ReplayGain 2.0 tags bring songs to.
  static const referenceLoudness = -18.0;

  /// The most a quiet song is turned up.
  static const maxBoostDb = 12.0;

  static final _gainNumber = RegExp(r'-?\d+(\.\d+)?');

  final _gains = <String, _Gains>{};
  final _failed = <String>{};
  Future<void>? _loading;
  Future<void>? _measuring;

  Future<void> _load() async {
    try {
      for (final line in await store.readAsLines()) {
        final tab = line.indexOf('\t');
        final lufs = tab < 0 ? null : double.tryParse(line.substring(0, tab));
        if (lufs == null) continue;
        _gains[line.substring(tab + 1)] = (
          track: referenceLoudness - lufs,
          album: null,
        );
      }
    } on FileSystemException {
      // Nothing has been measured yet.
    }
  }

  static bool _onThisPhone(String uri) => !uri.startsWith('http');

  /// How many decibels to add to the song at [uri], as far as that is known
  /// now; zero for one that isn't.
  double gainFor(
    String uri, {
    required bool byAlbum,
    required double preampDb,
    required bool boost,
  }) {
    final gains = _gains[uri];
    final gain = byAlbum
        ? gains?.album ?? gains?.track
        : gains?.track ?? gains?.album;
    if (gain == null) return 0;
    return (gain + preampDb).clamp(-60.0, boost ? maxBoostDb : 0.0).toDouble();
  }

  /// Reads the tags of the song at [uri], unless it is known.
  Future<void> look(String uri) async {
    await (_loading ??= _load());
    if (!_onThisPhone(uri) || _gains.containsKey(uri)) return;
    final tags = await readTags(uri);
    final gains = (
      track: _gain(tags['replaygain_track_gain']),
      album: _gain(tags['replaygain_album_gain']),
    );
    if (gains.track != null || gains.album != null) _gains[uri] = gains;
  }

  /// Looks at the song at [uri] afresh, once its gain tags have changed.
  Future<void> lookAgain(String uri) async {
    await (_loading ??= _load());
    _gains.remove(uri);
    _failed.remove(uri);
    try {
      final lines = await store.readAsLines();
      final kept = [
        for (final line in lines)
          if (!line.endsWith('\t$uri')) line,
      ];
      if (kept.length < lines.length) {
        await store.writeAsString([for (final line in kept) '$line\n'].join());
      }
    } on FileSystemException {
      // Nothing had been measured.
    }
    await look(uri);
  }

  /// Measures the song at [uri] when its tags don't say how loud it is. One
  /// is measured at a time, and only while it is still [wanted] by then.
  Future<void> measureIfNeeded(
    String uri, {
    required bool Function() wanted,
  }) async {
    while (_measuring != null) {
      await _measuring;
    }
    if (!wanted() ||
        !_onThisPhone(uri) ||
        _gains.containsKey(uri) ||
        _failed.contains(uri)) {
      return;
    }
    // Not again before the next launch if it can't be.
    _failed.add(uri);
    final work = _measure(uri);
    _measuring = work;
    await work;
    _measuring = null;
  }

  Future<void> _measure(String uri) async {
    final lufs = await measure(uri);
    if (lufs == null) return;
    _gains[uri] = (track: referenceLoudness - lufs, album: null);
    try {
      await store.writeAsString(
        '${lufs.toStringAsFixed(2)}\t$uri\n',
        mode: FileMode.append,
      );
    } on FileSystemException {
      // It is measured again next time.
    }
  }

  static double? _gain(Object? value) {
    final match = _gainNumber.firstMatch(value?.toString() ?? '');
    return match == null ? null : double.tryParse(match.group(0)!);
  }
}
