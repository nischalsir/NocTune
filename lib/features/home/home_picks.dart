// The order songs and albums take on Home follows Mornye's
// (lib/screens/home_tab_quick.dart and home_tab_intro.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune's library.

import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../data/models/track.dart';
import '../../data/models/playlist.dart';
import '../../data/repositories/library_repository.dart';
import '../../third_party/mornye/library_mixes.dart';
import '../playback/online_plays.dart';
import 'home_mixes.dart';

/// Items a shelf shows; the full list opens from its title.
const homeShelfLimit = 10;

// An online song's album may only be the name of its source.
String _albumOf(Track track) =>
    isOnlineTrack(track) || (track.album ?? '').trim().isEmpty
    ? track.uri
    : '${track.artist ?? ''}/${track.album}'.toLowerCase();

/// Up to [limit] songs for Quick play: [played] first, then [pool] in the
/// day's order, one song per album while albums are left. So a library
/// change swaps a tile, not the grid.
List<Track> quickPicks({
  required List<Track> played,
  required List<Track> pool,
  required String day,
  int limit = 9,
}) {
  final picks = played.take(limit).toList();
  final chosen = {for (final track in picks) track.id};
  final order = {
    for (final track in pool) track: stableTextHash('$day|${track.id}'),
  };
  final rest = [
    for (final track in pool)
      if (!chosen.contains(track.id)) track,
  ]..sort((a, b) => order[a]!.compareTo(order[b]!));
  final albums = {for (final track in picks) _albumOf(track)};
  final repeats = <Track>[];
  for (final track in rest) {
    if (picks.length == limit) break;
    (albums.add(_albumOf(track)) ? picks : repeats).add(track);
  }
  return [...picks, ...repeats.take(limit - picks.length)];
}

/// The last song played of each album in [played], latest first. A song
/// without an album stands for itself.
List<Track> recentAlbumTracks(List<Track> played) {
  final albums = <String>{};
  return [
    for (final track in played)
      if (albums.add(_albumOf(track))) track,
  ];
}

/// [albums] in an order of the day. Each has its own place in it, so a
/// library change swaps a cover instead of the whole shelf.
List<TrackGroupSummary> dayAlbums(List<TrackGroupSummary> albums, String day) {
  final order = {
    for (final album in albums) album: stableTextHash('$day|${album.name}'),
  };
  return order.keys.toList()..sort((a, b) => order[a]!.compareTo(order[b]!));
}

/// One item of each list by turns until all are used.
List<T> takeByTurns<T>(List<List<T>> lists) {
  final longest = lists.fold(0, (most, list) => math.max(most, list.length));
  return [
    for (var index = 0; index < longest; index++)
      for (final list in lists)
        if (index < list.length) list[index],
  ];
}

/// The songs of Quick play. They hold still as songs are played, and change
/// with the day or the library.
final homeQuickPicksProvider = FutureProvider<List<Track>>((ref) async {
  final day = ref.watch(homeTodayProvider);
  ref.watch(libraryStatsProvider.select((stats) => stats.value?.trackCount));
  final repository = ref.watch(libraryRepositoryProvider);
  final now = DateTime.now();
  final (played, pool) = await (
    repository.topTracksSince(
      DateTime(now.year, now.month, now.day - 27),
      limit: 9,
    ),
    repository.tracks(),
  ).wait;
  return quickPicks(
    played: [for (final entry in played) entry.track],
    pool: pool,
    day: day,
  );
});

/// The day's albums from the library, for Top Picks.
final homeDayAlbumsProvider = FutureProvider<List<TrackGroupSummary>>((
  ref,
) async {
  final day = ref.watch(homeTodayProvider);
  ref.watch(libraryStatsProvider.select((stats) => stats.value?.trackCount));
  final repository = ref.watch(libraryRepositoryProvider);
  final albums = await repository.groups(TrackGroup.album);
  return dayAlbums(albums, day).take(homeShelfLimit).toList();
});
