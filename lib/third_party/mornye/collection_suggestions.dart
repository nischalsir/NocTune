// From Mornye (lib/services/collection_suggestions.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder. Changed for NocTune: the songs of
// its library and of its online sources, and Dart records for the seeds.

import '../../features/extensions/extension_models.dart';

/// A song as suggestions match it.
typedef SuggestionSeed = ({
  String id,
  String providerId,
  String title,
  String artist,
  String album,
  Duration duration,
});

/// Songs suggested under a collection and how they were found: from a
/// source's related songs, or by the collection's artists.
typedef CollectionSuggestions = ({
  List<ExtensionTrackResult> tracks,
  bool related,
});

/// How many songs a collection shows as suggestions.
const collectionSuggestionCount = 10;

/// How many collection songs a request starts from. Extensions make about
/// one request per seed, and a refresh moves on to other seeds.
const collectionSuggestionSeedCount = 3;

/// Up to [count] of [tracks] (most important first) to start from, one per
/// artist while others remain. [round] moves on to later songs, so a
/// refresh suggests from another part of the collection.
List<SuggestionSeed> collectionSuggestionSeeds(
  List<SuggestionSeed> tracks, {
  int round = 0,
  int count = collectionSuggestionSeedCount,
}) {
  if (tracks.isEmpty) return const [];
  final start = (round * count) % tracks.length;
  final rotated = [...tracks.skip(start), ...tracks.take(start)];
  final seeds = <SuggestionSeed>[];
  final artists = <String>{};
  for (final track in rotated) {
    if (seeds.length == count) break;
    if (artists.add(track.artist.trim().toLowerCase())) seeds.add(track);
  }
  for (final track in rotated) {
    if (seeds.length == count) break;
    if (!seeds.contains(track)) seeds.add(track);
  }
  return seeds;
}

/// Up to [limit] of [found] that are neither in [collection] nor repeated.
List<ExtensionTrackResult> filterCollectionSuggestions(
  Iterable<ExtensionTrackResult> found,
  Iterable<SuggestionSeed> collection, {
  int limit = collectionSuggestionCount,
}) {
  final seen = {
    for (final track in collection) _trackKey(track.title, track.artist),
  };
  final result = <ExtensionTrackResult>[];
  for (final track in found) {
    if (result.length == limit) break;
    if (!track.isTrack || track.title.trim().isEmpty) continue;
    if (seen.add(_trackKey(track.title, track.artist))) result.add(track);
  }
  return result;
}

/// Loads suggestions for [tracks] (most important first). [related] asks a
/// source for songs like the seeds; [search] finds songs by an artist, also
/// when [related] fails or finds none.
Future<CollectionSuggestions> loadCollectionSuggestions({
  required List<SuggestionSeed> tracks,
  required int round,
  Future<List<ExtensionTrackResult>> Function(
    List<SuggestionSeed> seeds,
    int limit,
  )?
  related,
  Future<List<ExtensionTrackResult>> Function(String query)? search,
}) async {
  final seeds = collectionSuggestionSeeds(tracks, round: round);
  if (seeds.isEmpty)
    return (tracks: const <ExtensionTrackResult>[], related: false);
  if (related != null) {
    try {
      // Ask for more than shown: some are already in the collection.
      final found = filterCollectionSuggestions(
        await related(seeds, collectionSuggestionCount * 3),
        tracks,
      );
      if (found.isNotEmpty) return (tracks: found, related: true);
    } on Exception {
      // A service with no songs like these may fail instead of answering
      // none; the artists' own songs are suggested then.
    }
  }
  if (search == null)
    return (tracks: const <ExtensionTrackResult>[], related: false);
  final artists = {
    for (final seed in seeds)
      if (_primaryArtist(seed.artist) case final artist when artist.isNotEmpty)
        artist.toLowerCase(): artist,
  }.values;
  Future<List<ExtensionTrackResult>> by(String artist) async {
    try {
      return [
        for (final track in await search(artist))
          if (track.artist.toLowerCase().contains(artist.toLowerCase())) track,
      ];
    } on Object {
      return const [];
    }
  }

  final lists = await Future.wait(artists.map(by));
  // One song from each list in turn, so no artist's search fills them.
  final mixed = [
    for (var i = 0; lists.any((list) => i < list.length); i++)
      for (final list in lists)
        if (i < list.length) list[i],
  ];
  return (tracks: filterCollectionSuggestions(mixed, tracks), related: false);
}

String _primaryArtist(String artists) => artists
    .split(RegExp(r'\s*(?:,|;|&| feat\.? | ft\.? | x )\s*'))
    .first
    .trim();

/// What identifies a song across sources: its title with its first artist.
String _trackKey(String title, String artist) {
  final name = title
      .toLowerCase()
      .replaceAll(RegExp(r'\s*[(\[].*?[)\]]'), '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  return '$name|${_primaryArtist(artist).toLowerCase()}';
}
