// From Mornye (rust_backend/crates/providers/src/recognition.rs,
// lib/services/music_recognition.dart, lib/services/
// music_recognition_library.dart and lib/models/recognized_song.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder. Changed for NocTune:
// written in Dart, and the service is told neither the phone's language and
// country nor its time zone.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import '../../core/tr.dart';
import 'music_signature.dart';

/// Recorded audio is 16 kHz mono, 16 bits a sample.
const recognitionBytesPerSecond = signatureSampleRate * 2;

/// A song the service knew. Only what is shown of it is kept.
class RecognizedSong {
  const RecognizedSong({
    this.key = '',
    required this.title,
    required this.artist,
    this.album,
    this.coverUrl,
    this.release,
    this.genre,
    this.label,
    this.isrc,
    this.webUrl,
    required this.recognizedAt,
  });

  /// A stored entry, or null when it is not one.
  static RecognizedSong? fromJson(Object? value) {
    if (value is! Map) return null;
    final title = _text(value, ['title']);
    final artist = _text(value, ['artist']);
    final at = DateTime.tryParse('${value['recognizedAt']}');
    if (title == null || artist == null || at == null) return null;
    return RecognizedSong(
      key: _text(value, ['key']) ?? '',
      title: title,
      artist: artist,
      album: _text(value, ['album']),
      coverUrl: _link(value, ['coverUrl']),
      release: _text(value, ['release']),
      genre: _text(value, ['genre']),
      label: _text(value, ['label']),
      isrc: _text(value, ['isrc']),
      webUrl: _link(value, ['webUrl']),
      recognizedAt: at,
    );
  }

  /// The service's own name for it, empty when it gave none.
  final String key;
  final String title;
  final String artist;
  final String? album;
  final String? coverUrl;

  /// A year or date as the service wrote it.
  final String? release;
  final String? genre;
  final String? label;
  final String? isrc;
  final String? webUrl;
  final DateTime recognizedAt;

  Map<String, Object?> toJson() => {
    'key': key,
    'title': title,
    'artist': artist,
    'album': ?album,
    'coverUrl': ?coverUrl,
    'release': ?release,
    'genre': ?genre,
    'label': ?label,
    'isrc': ?isrc,
    'webUrl': ?webUrl,
    'recognizedAt': recognizedAt.toUtc().toIso8601String(),
  };

  /// The same for every time this song is recognized.
  String get historyKey => key.isNotEmpty
      ? 'key:$key'
      : 'song:${title.toLowerCase()}|${artist.toLowerCase()}|${isrc ?? ''}';

  /// What to search for when the library doesn't have it.
  String get searchQuery => '$title $artist';

  /// The title without its guests and notes, which the service writes into it
  /// ("Song (feat. B)") and a library often leaves out.
  String get plainTitle =>
      title.replaceAll(_bracketed, '').replaceFirst(_featuring, '').trim();
}

final _bracketed = RegExp(r'\s*[\(\[][^\)\]]*[\)\]]');
final _featuring = RegExp(
  r'\s+(?:feat\.?|ft\.?|featuring|with)\s+.*$',
  caseSensitive: false,
);

/// What came of asking for a song.
sealed class RecognitionAnswer {
  const RecognitionAnswer();
}

class SongFound extends RecognitionAnswer {
  const SongFound(this.song);

  final RecognizedSong song;
}

/// The service heard nothing it knows.
class SongUnknown extends RecognitionAnswer {
  const SongUnknown();
}

/// Too short, too quiet or too even to be worth asking about.
class SongInaudible extends RecognitionAnswer {
  const SongInaudible();
}

enum RecognitionFailure { network, rateLimited, unavailable }

class RecognitionFailed extends RecognitionAnswer {
  const RecognitionFailed(this.failure);

  final RecognitionFailure failure;
}

/// Names the song in recorded audio. Replaced in tests.
typedef SongRecognizer = Future<RecognitionAnswer> Function(Uint8List pcm);

const _minSeconds = 3;

/// Quieter than this, the microphone heard a room rather than music.
const _quietDbfs = -60.0;

/// Fewer peaks than this can't be matched.
const _minPeaks = 24;

/// The fingerprint of [pcm] and its length, or null when it would not match.
({String uri, int milliseconds})? _prepare(Uint8List pcm) {
  // A copy, as samples have to start at an even address.
  final samples = Uint8List.fromList(pcm).buffer
      .asInt16List(0, pcm.length ~/ 2);
  if (samples.length < _minSeconds * signatureSampleRate) return null;
  if (_dbfs(samples) < _quietDbfs) return null;
  final signature = signatureOf(samples);
  if (signature.peakCount < _minPeaks) return null;
  return (
    uri: signature.dataUri,
    milliseconds: signature.length.inMilliseconds,
  );
}

double _dbfs(Int16List samples) {
  if (samples.isEmpty) return double.negativeInfinity;
  var power = 0.0;
  for (final sample in samples) {
    power += sample * sample;
  }
  return 10 * math.log(power / samples.length / (32768 * 32768)) / math.ln10;
}

/// How loud [pcm] is, from 0 at -60 dBFS or less to 1 at full scale.
double pcmLevel(Uint8List pcm) {
  final samples = Uint8List.fromList(pcm).buffer
      .asInt16List(0, pcm.length ~/ 2);
  return ((_dbfs(samples) + 60) / 60).clamp(0.0, 1.0);
}

/// Asks Shazam's service, which is made for its own app and may stop
/// answering at any time. Only a fingerprint of the sound is sent.
///
/// One that is busy or fails at once is asked a second time.
Future<RecognitionAnswer> recognizeSong(Uint8List pcm) async {
  final prepared = await Isolate.run(() => _prepare(pcm));
  if (prepared == null) return const SongInaudible();
  for (var again = false; ; again = true) {
    final watch = Stopwatch()..start();
    RecognitionAnswer answer;
    var wait = const Duration(seconds: 1);
    var retry = false;
    try {
      final (:status, :body) = await _post(
        prepared.uri,
        prepared.milliseconds,
      ).timeout(const Duration(seconds: 20));
      answer = parseRecognition(status, body);
      retry = status == HttpStatus.tooManyRequests || status >= 500;
      if (status == HttpStatus.tooManyRequests) wait *= 2;
    } on TimeoutException {
      return const RecognitionFailed(RecognitionFailure.network);
    } on IOException {
      answer = const RecognitionFailed(RecognitionFailure.network);
      retry = watch.elapsed < const Duration(seconds: 5);
    }
    if (again || !retry) return answer;
    await Future<void>.delayed(wait);
  }
}

Future<({int status, List<int> body})> _post(String uri, int length) async {
  final now = DateTime.now().millisecondsSinceEpoch;
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
  try {
    final request = await client.postUrl(
      Uri.parse(
        'https://amp.shazam.com/discovery/v5/en/US/android/-/tag/'
        '${_uuid()}/${_uuid()}?sync=true&webv3=true&sampling=true&connected='
        '&shazamapiversion=v3&sharehub=true&video=v3',
      ),
    );
    request.headers
      ..contentType = ContentType.json
      ..set(HttpHeaders.contentLanguageHeader, 'en-US');
    request.write(
      jsonEncode({
        'signature': {'samplems': length, 'timestamp': now, 'uri': uri},
        'timestamp': now,
        'timezone': tr('UTC'),
      }),
    );
    final response = await request.close();
    final body = <int>[];
    await response.forEach(body.addAll);
    return (status: response.statusCode, body: body);
  } finally {
    client.close(force: true);
  }
}

/// A random name for one request.
String _uuid() {
  final random = math.Random.secure();
  final bytes = [for (var i = 0; i < 16; i++) random.nextInt(256)];
  bytes[6] = bytes[6] & 0x0f | 0x40;
  bytes[8] = bytes[8] & 0x3f | 0x80;
  final hex = [for (final byte in bytes) byte.toRadixString(16).padLeft(2, '0')]
      .join()
      .toUpperCase();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}

/// Reads what the service answered. No song in it means it knew none.
RecognitionAnswer parseRecognition(
  int status,
  List<int> body, {
  DateTime? now,
}) {
  if (status == HttpStatus.notFound) return const SongUnknown();
  if (status == HttpStatus.tooManyRequests) {
    return const RecognitionFailed(RecognitionFailure.rateLimited);
  }
  const unavailable = RecognitionFailed(RecognitionFailure.unavailable);
  if (status < 200 || status >= 300) return unavailable;
  final Object? data;
  try {
    data = jsonDecode(utf8.decode(body, allowMalformed: true));
  } on FormatException {
    return unavailable;
  }
  final track = data is Map ? data['track'] : null;
  if (track is! Map) return const SongUnknown();
  final title = _text(track, ['title']);
  final artist = _text(track, ['subtitle']);
  if (title == null || artist == null) return const SongUnknown();
  String? detail(String name) {
    for (final section in _list(track['sections'])) {
      if (section is! Map || section['type'] != 'SONG') continue;
      for (final entry in _list(section['metadata'])) {
        if (_text(entry, ['title'])?.toLowerCase() == name) {
          return _text(entry, ['text']);
        }
      }
    }
    return null;
  }

  return SongFound(
    RecognizedSong(
      key: _text(track, ['key']) ?? '',
      title: title,
      artist: artist,
      album: detail('album'),
      coverUrl:
          _link(track, ['images', 'coverarthq']) ??
          _link(track, ['images', 'coverart']),
      release: detail('released') ?? _text(track, ['releasedate']),
      genre: _text(track, ['genres', 'primary']),
      label: detail('label'),
      isrc: _text(track, ['isrc'])?.toUpperCase(),
      webUrl: _link(track, ['url']) ?? _link(track, ['share', 'href']),
      recognizedAt: now ?? DateTime.now(),
    ),
  );
}

List<Object?> _list(Object? value) => value is List ? value : const [];

String? _text(Object? value, List<String> path) {
  for (final key in path) {
    value = value is Map ? value[key] : null;
  }
  final text = value is String ? value.trim() : '';
  return text.isEmpty ? null : text;
}

String? _link(Object? value, List<String> path) {
  final link = _text(value, path);
  final uri = link == null ? null : Uri.tryParse(link);
  return uri != null &&
          (uri.isScheme('https') || uri.isScheme('http')) &&
          uri.host.isNotEmpty
      ? link
      : null;
}
