// The online playlists and albums of Top Picks follow Mornye's
// (lib/providers/home_top_picks_provider.dart and
// lib/providers/explore_provider.dart), https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune: its own sources
// and preferences, and another source is tried when one has nothing.

import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/app_log.dart';
import '../extensions/extension_controller.dart';
import '../extensions/extension_models.dart';
import '../search/search_screen.dart' show selectedSearchProviderIdProvider;
import 'home_mixes.dart';

/// Where the last answer is kept.
const homeFeedKey = 'home_feed_picks';

/// The most online playlists and albums Top Picks show beside the mixes, and
/// the most of those that are albums.
const homeFeedPickCount = 9;
const homeFeedPickAlbums = 4;

/// How many sources are asked before Home goes without.
const _sourcesTried = 3;

/// Chart playlists and sections are left out.
final _chartName = RegExp(r'\b(top \d+|charts?)\b', caseSensitive: false);

/// Up to [count] playlists and albums of [sections] with a cover, each once,
/// at most [albums] of them albums while playlists are left to take. The
/// order holds for the [day] and changes with the next: an album, then a
/// playlist, by turns.
List<ExtensionTrackResult> pickFromFeed(
  List<ExtensionFeedSection> sections,
  String day, {
  int count = homeFeedPickCount,
  int albums = homeFeedPickAlbums,
}) {
  final found = {
    for (final type in const ['album', 'playlist'])
      type: <String, ExtensionTrackResult>{},
  };
  for (final section in sections) {
    if (_chartName.hasMatch(section.title)) continue;
    for (final item in section.items) {
      final ofType = found[item.itemType];
      if (ofType == null || item.id.isEmpty) continue;
      if (_chartName.hasMatch(item.title)) continue;
      if (!item.coverUrl.startsWith('http')) continue;
      ofType.putIfAbsent(item.uniqueKey, () => item);
    }
  }
  final seed = int.tryParse(day.replaceAll('-', '')) ?? 0;
  List<ExtensionTrackResult> ordered(String type) =>
      found[type]!.values.toList()
        ..sort((a, b) => a.uniqueKey.compareTo(b.uniqueKey))
        ..shuffle(math.Random(seed));
  final allAlbums = ordered('album'), allPlaylists = ordered('playlist');
  // Albums take their share, and what playlists leave of the rest.
  final albumCount = math.min(
    count,
    math.min(allAlbums.length, math.max(albums, count - allPlaylists.length)),
  );
  final pickedAlbums = allAlbums.take(albumCount).toList();
  final pickedPlaylists = allPlaylists.take(count - albumCount).toList();
  return [
    for (
      var index = 0;
      index < math.max(pickedAlbums.length, pickedPlaylists.length);
      index++
    ) ...[
      if (index < pickedAlbums.length) pickedAlbums[index],
      if (index < pickedPlaylists.length) pickedPlaylists[index],
    ],
  ];
}

/// The sources with a front page, the one chosen in Search first. They are
/// named in one line, so other changes to the extensions ask nothing again.
final _feedSourcesProvider = Provider<String>((ref) {
  final chosen = ref.watch(selectedSearchProviderIdProvider);
  final ids = ref.watch(
    extensionControllerProvider.select(
      (state) => [
        for (final extension in state.extensions)
          if (extension.enabled && extension.hasHomeFeed) extension.id,
      ].join('\n'),
    ),
  );
  final sources = ids.isEmpty ? const <String>[] : ids.split('\n');
  return [
    if (sources.contains(chosen)) chosen,
    for (final id in sources)
      if (id != chosen) id,
  ].take(_sourcesTried).join('\n');
});

/// The day's playlists and albums from an online source, kept for that day.
/// When none can be read, the last day's stay, and the next launch tries
/// again.
final homeFeedPicksProvider = FutureProvider<List<ExtensionTrackResult>>((
  ref,
) async {
  final sources = ref.watch(_feedSourcesProvider);
  if (sources.isEmpty) return const [];
  final day = ref.watch(homeTodayProvider);
  final preferences = ref.watch(sharedPreferencesProvider);
  final channel = ref.watch(extensionChannelProvider);
  final cached = _decode(preferences.getString(homeFeedKey));
  final usable = cached != null && cached.sources == sources ? cached : null;
  if (usable != null && usable.day == day) return usable.items;
  for (final source in sources.split('\n')) {
    try {
      final items = pickFromFeed(await channel.browseFeed(source), day);
      if (items.isEmpty) continue;
      await preferences.setString(
        homeFeedKey,
        jsonEncode({
          'day': day,
          'sources': sources,
          'items': [
            for (final item in items)
              {
                'id': item.id,
                'name': item.title,
                'artists': item.artist,
                'cover_url': item.coverUrl,
                'provider_id': item.providerId,
                'provider_name': item.providerName,
                'item_type': item.itemType,
                'description': item.raw['description'],
              },
          ],
        }),
      );
      return items;
    } on Exception catch (error) {
      AppLog.instance.warning('Home', 'No picks from $source: $error');
    }
  }
  return usable?.items ?? const [];
}, retry: (_, _) => null);

({String day, String sources, List<ExtensionTrackResult> items})? _decode(
  String? value,
) {
  if (value == null) return null;
  try {
    if (jsonDecode(value) case {
      'day': final String day,
      'sources': final String sources,
      'items': final List<Object?> items,
    }) {
      return (
        day: day,
        sources: sources,
        items: [
          for (final item in items)
            if (item is Map<String, Object?>)
              ExtensionTrackResult.fromMap(item),
        ],
      );
    }
  } on FormatException {
    // Made again.
  }
  return null;
}
