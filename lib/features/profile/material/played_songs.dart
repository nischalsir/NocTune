// From Mornye (lib/widgets/played_songs_actions.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in lib/third_party/mornye. Changed for NocTune:
// with its library, player and songs from the internet.

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../data/models/track.dart';
import '../../../data/repositories/library_repository.dart';
import '../../../third_party/mornye/rewind/rewind_history.dart';
import '../../extensions/extension_models.dart';
import '../../home/taste_artists_shelf.dart' show playOnlineExtensionTrack;
import '../../library/playlist_dialogs.dart';

/// What a list of the listening record can do with [shown]: play it from a
/// song on, or save it as a playlist. Songs no longer in the library are
/// left out, and those from the internet play among themselves.
class PlayedSongsList {
  PlayedSongsList.watch(WidgetRef ref, this.shown)
    : _ref = ref,
      _library = ref.watch(allTracksProvider);

  final WidgetRef _ref;
  final List<ListeningTotal> shown;
  final AsyncValue<List<Track>> _library;

  late final List<Track> _songs = () {
    final byId = {
      for (final track in _library.value ?? const <Track>[]) track.id: track,
    };
    return [for (final total in shown) ?byId[total.track.key]];
  }();

  late final List<ExtensionTrackResult> _streamed = [
    for (final total in shown)
      if (total.track.online case final place?)
        ExtensionTrackResult.fromMap({
          'id': place.substring(place.indexOf('|') + 1),
          'title': total.track.title,
          'artist': total.track.artist,
          'album': total.track.album,
          'cover_url': total.track.artwork ?? '',
          'provider_id': place.split('|').first,
          'provider_name': place.split('|').first,
        }),
  ];

  /// False only once it is known that none of the songs can play, so the
  /// buttons do not push the list down when the answer comes.
  bool get offered => shown.isNotEmpty && (_library.isLoading || ready);

  bool get ready => _songs.isNotEmpty || _streamed.isNotEmpty;

  /// A playlist holds the library's songs only.
  bool get canSave => _songs.isNotEmpty;

  /// Plays the list from [track], or null when it cannot play.
  VoidCallback? playFrom(BuildContext context, ListeningTrack track) {
    if (track.online case final place?) {
      final song = _streamed.firstWhere(
        (song) => '${song.providerId}|${song.id}' == place,
      );
      return () =>
          playOnlineExtensionTrack(context, _ref, song, queue: _streamed);
    }
    final index = _songs.indexWhere((song) => song.id == track.key);
    return index < 0 ? null : () => _play(index);
  }

  void playAll(BuildContext context) => _songs.isNotEmpty
      ? _play(0)
      : playOnlineExtensionTrack(
          context,
          _ref,
          _streamed.first,
          queue: _streamed,
        );

  void _play(int index) =>
      _ref.read(audioHandlerProvider).playTracks(_songs, initialIndex: index);

  Future<void> save(BuildContext context) =>
      showAddTracksToPlaylist(context, _ref, _songs);
}

/// Opens an artist's page in the tabs, under the profile and Settings.
void openArtistFromProfile(BuildContext context, String name, String? art) {
  final container = ProviderScope.containerOf(context, listen: false);
  Navigator.of(context, rootNavigator: true).popUntil((route) => route.isFirst);
  container.read(openGroupProvider.notifier).open((
    group: TrackGroup.artist,
    name: name,
    artPath: art,
  ));
}

/// How a song is told from others in the player, by what it is called.
String playedSongKey(String title, String? artist) =>
    '$title\n${artist ?? ''}'.toLowerCase();
