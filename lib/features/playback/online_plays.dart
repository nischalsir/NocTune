import 'dart:convert';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../data/models/track.dart';
import '../extensions/extension_models.dart';
import 'playback_mapping.dart';

/// Whether [track] is played from the internet. Its folder then names its
/// source and its id there, as `source|id`.
bool isOnlineTrack(Track track) => track.id == 0 && track.folder.contains('|');

/// [track], played online before, as the song its source knows.
ExtensionTrackResult onlineSongOf(Track track) {
  final split = track.folder.indexOf('|');
  final source = track.folder.substring(0, split);
  return ExtensionTrackResult.fromMap({
    'id': track.folder.substring(split + 1),
    'title': track.title,
    'artist': track.artist ?? '',
    'album': track.album ?? '',
    'duration_ms': track.duration.inMilliseconds,
    'cover_url': track.artPath ?? '',
    'provider_id': source,
    'provider_name': source,
  });
}

/// The songs last played online, latest first and each once. The library's
/// play log only has room for songs that are in the library.
class OnlinePlays extends ValueNotifier<List<Track>> {
  OnlinePlays(this._preferences) : super(_read(_preferences));

  static const _key = 'online_plays';
  static const limit = 100;

  final SharedPreferences _preferences;

  /// Puts [item] first, unless it is not from the internet.
  void add(MediaItem item, DateTime playedAt) {
    final played = mediaItemToTrack(item);
    if (!isOnlineTrack(played)) return;
    final cover = played.artPath ?? '';
    _save([
      _track(
        folder: played.folder,
        title: played.title,
        artist: played.artist,
        album: played.album,
        duration: played.duration,
        cover: cover.startsWith('http') ? cover : null,
        playedAt: playedAt,
      ),
      for (final earlier in value)
        if (earlier.folder != played.folder) earlier,
    ]);
  }

  void clear() => _save(const []);

  void _save(List<Track> plays) {
    value = plays.take(limit).toList();
    _preferences.setString(
      _key,
      jsonEncode([
        for (final track in value)
          {
            'song': track.folder,
            'title': track.title,
            'artist': track.artist,
            'album': track.album,
            'durationMs': track.duration.inMilliseconds,
            'cover': track.artPath,
            'playedAt': track.lastPlayedAt!.millisecondsSinceEpoch,
          },
      ]),
    );
  }

  static List<Track> _read(SharedPreferences preferences) {
    try {
      return [
        for (final entry
            in jsonDecode(preferences.getString(_key) ?? '[]') as List<Object?>)
          if (entry case {
            'song': final String song,
            'title': final String title,
            'durationMs': final int duration,
            'playedAt': final int playedAt,
          })
            _track(
              folder: song,
              title: title,
              artist: entry['artist'] as String?,
              album: entry['album'] as String?,
              duration: Duration(milliseconds: duration),
              cover: entry['cover'] as String?,
              playedAt: DateTime.fromMillisecondsSinceEpoch(playedAt),
            ),
      ];
    } on Object {
      return const [];
    }
  }

  // A stream's address does not last, so it is looked up again when the song
  // is played; what stays the same is the song's place at its source.
  static Track _track({
    required String folder,
    required String title,
    required String? artist,
    required String? album,
    required Duration duration,
    required String? cover,
    required DateTime playedAt,
  }) => Track(
    uri: folder,
    fileName: title,
    folder: folder,
    title: title,
    artist: artist,
    album: album,
    duration: duration,
    artPath: cover,
    dateAdded: playedAt,
    dateModified: playedAt,
    lastPlayedAt: playedAt,
  );
}

/// [library] and [online] in one list, latest first. A song played both ways
/// is shown as the library's.
List<Track> mergePlays(List<Track> library, List<Track> online) {
  String name(Track track) =>
      '${track.title}\n${track.artist ?? ''}'.toLowerCase();
  final owned = {for (final track in library) name(track)};
  final never = DateTime.fromMillisecondsSinceEpoch(0);
  return [
    ...library,
    for (final track in online)
      if (!owned.contains(name(track))) track,
  ]..sort(
    (a, b) => (b.lastPlayedAt ?? never).compareTo(a.lastPlayedAt ?? never),
  );
}
