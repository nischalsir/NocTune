import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'extension_models.dart';

/// The finished downloads, kept on the device between launches.
class DownloadHistory {
  const DownloadHistory(this._prefs);

  static const _key = 'extension_download_history';
  static const limit = 500;

  final SharedPreferences _prefs;

  /// Newest first.
  List<ExtensionDownloadItem> read() {
    try {
      return decode(
        jsonDecode(_prefs.getString(_key) ?? '[]') as List<Object?>,
      );
    } on Object {
      // Not worth more than starting over.
      return const [];
    }
  }

  static List<ExtensionDownloadItem> decode(List<Object?> entries) => [
    for (final entry in entries)
      if (entry case {
        'track': final Map<String, Object?> track,
        'path': final String path,
        'at': final int at,
      })
        ExtensionDownloadItem(
          track: ExtensionTrackResult.fromMap(track),
          status: ExtensionDownloadStatus.completed,
          updatedAt: DateTime.fromMillisecondsSinceEpoch(at),
          filePath: path,
          quality: switch (entry['quality']) {
            final String quality => quality,
            _ => '',
          },
        ),
  ];

  void write(Iterable<ExtensionDownloadItem> queue) {
    final done = encode(queue);
    if (done.isEmpty) {
      _prefs.remove(_key);
    } else {
      _prefs.setString(_key, jsonEncode(done));
    }
  }

  static List<Map<String, Object?>> encode(
    Iterable<ExtensionDownloadItem> queue,
  ) => [
    for (final item in queue)
      if (item.status == ExtensionDownloadStatus.completed)
        if (item.filePath case final path?)
          {
            'track': _track(item.track),
            'path': path,
            'at': item.updatedAt.millisecondsSinceEpoch,
            if (item.quality.isNotEmpty) 'quality': item.quality,
          },
  ].take(limit).toList();

  static Map<String, Object?> _track(ExtensionTrackResult track) => {
    'id': track.id,
    'title': track.title,
    'artist': track.artist,
    'album': track.album,
    'duration_ms': track.duration.inMilliseconds,
    'cover_url': track.coverUrl,
    'isrc': track.isrc,
    'provider_id': track.providerId,
    'provider_name': track.providerName,
    'audio_quality': track.audioQuality,
    'item_type': track.itemType,
    'release_date': track.releaseDate,
  };
}

/// Whether the file at [path] is surely gone: missing while the storage it
/// was on is there. A memory card that is out takes nothing with it.
Future<bool> isFileGone(String path) async {
  if (path.isEmpty || path.contains('://')) return false;
  if (await File(path).exists()) return false;
  return Directory(storageRootOf(path)).exists();
}

/// `/storage/1234-ABCD` for a file on that card.
@visibleForTesting
String storageRootOf(String path) {
  final separator = path.contains(r'\') ? r'\' : '/';
  return path.split(separator).take(3).join(separator);
}
