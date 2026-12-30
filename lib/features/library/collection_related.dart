// What follows the songs of an album or playlist, from Mornye
// (lib/widgets/collection_suggestions_section.dart,
// lib/widgets/album_related_shelves.dart,
// lib/providers/collection_suggestions_provider.dart and the footer of
// lib/widgets/track_detail_actions.dart), https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune: its own library,
// online sources, rows and shelves, and only the phone's glass look.

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app/providers.dart';
import '../../core/theme/app_look.dart';
import '../../core/tr.dart';
import '../../data/models/playlist.dart';
import '../../data/models/track.dart';
import '../../data/repositories/library_repository.dart';
import '../../third_party/mornye/collection_suggestions.dart';
import '../../third_party/mornye/library_mixes.dart' show stableTextHash;
import '../../third_party/mornye/material/late_part.dart';
import '../../third_party/mornye/material/look_icon.dart';
import '../../third_party/mornye/material/steady_page_route.dart';
import '../../third_party/mornye/material/track_card.dart'
    show TrackCardSegment, connectedRunTitleInset;
import '../../third_party/mornye/zoom_route.dart';
import '../extensions/extension_controller.dart';
import '../extensions/extension_models.dart';
import '../home/home_shelves.dart';
import '../search/online_results.dart';
import '../search/search_screen.dart';
import 'collection_actions.dart';
import 'collection_screen.dart';
import 'library_view.dart';
import 'material_collection_page.dart';
import 'song_rows.dart';

/// The most albums a shelf shows.
const _shelfLimit = 12;

SuggestionSeed suggestionSeed(Track track) => (
  id: '',
  providerId: '',
  title: track.title,
  artist: track.artist ?? '',
  album: track.album ?? '',
  duration: track.duration,
);

SuggestionSeed onlineSuggestionSeed(ExtensionTrackResult track) => (
  id: track.id,
  providerId: track.providerId,
  title: track.title,
  artist: track.artist,
  album: track.album,
  duration: track.duration,
);

/// When a collection came out, how many songs it has and how long they run,
/// under the last of them.
class CollectionFooter extends StatelessWidget {
  const CollectionFooter({super.key, this.released, required this.lengths});

  /// A date such as `2026-01-31`, or only its year.
  final String? released;
  final List<Duration> lengths;

  @override
  Widget build(BuildContext context) {
    final released = this.released ?? '';
    final date = released.length < 10
        ? null
        : DateTime.tryParse(released.substring(0, 10));
    final seconds = lengths.fold(0, (sum, length) => sum + length.inSeconds);
    final minutes = seconds ~/ 60;
    final style = Theme.of(context).textTheme.bodyMedium?.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
      height: 20 / 15,
    );
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(homeInset, 16, homeInset, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (released.isNotEmpty)
              Text(
                date == null ? released : DateFormat.yMMMMd().format(date),
                style: style,
              ),
            Text(
              [
                songCount(lengths.length),
                if (minutes > 0)
                  '$minutes ${minutes == 1 ? 'minute' : 'minutes'}',
              ].join(', '),
              style: style,
            ),
          ],
        ),
      ),
    );
  }
}

/// The songs suggested for a collection. Two requests are the same one when
/// they are for the same collection and round.
@immutable
class _Request {
  const _Request(this.collection, this.round, this.source, this.tracks);

  final String collection;
  final int round;

  /// The source the collection itself is from, which is asked first.
  final String? source;
  final List<SuggestionSeed> tracks;

  @override
  bool operator ==(Object other) =>
      other is _Request &&
      other.collection == collection &&
      other.round == round;

  @override
  int get hashCode => Object.hash(collection, round);
}

/// The enabled sources that can tell songs like others, one a line, and the
/// one to search. Other changes to the extensions ask nothing again.
final _suggestionSourcesProvider = Provider.autoDispose<(String, String)>(
  (ref) => ref.watch(
    extensionControllerProvider.select(
      (state) => (
        [
          for (final extension in state.extensions)
            if (extension.enabled && extension.hasRelatedTracks) extension.id,
        ].join('\n'),
        automaticSearchSource(
          state.enabledSearchExtensions,
          onlineSupported: false,
        ),
      ),
    ),
  ),
);

final _suggestionsProvider = FutureProvider.autoDispose
    .family<CollectionSuggestions, _Request>((ref, request) async {
      final (related, searched) = ref.watch(_suggestionSourcesProvider);
      final chosen = ref.watch(selectedSearchProviderIdProvider);
      final channel = ref.watch(extensionChannelProvider);
      final sources = related.isEmpty ? const <String>[] : related.split('\n');
      final source = sources.contains(request.source)
          ? request.source
          : sources.contains(chosen)
          ? chosen
          : sources.firstOrNull;
      final found = await loadCollectionSuggestions(
        tracks: request.tracks,
        round: request.round,
        related: source == null
            ? null
            : (seeds, limit) => channel.relatedTracks(source, [
                for (final seed in seeds)
                  {
                    'id': seed.id,
                    'name': seed.title,
                    'artists': seed.artist,
                    'album_name': seed.album,
                    'isrc': '',
                    'duration_ms': seed.duration.inMilliseconds,
                    'provider_id': seed.providerId,
                  },
              ], limit: limit),
        search: searched == kSearchLibraryOnly
            ? null
            : (artist) => channel.search(
                artist,
                filter: 'tracks',
                providerId: searched,
              ),
      );
      // Found ones stay for when the page is opened again.
      if (found.tracks.isNotEmpty) ref.keepAlive();
      return found;
    }, retry: (_, _) => null);

/// Songs from the internet that go with a collection's, and a button for
/// others. Nothing shows without a source, or while none have been found.
class CollectionSuggestionsSliver extends ConsumerStatefulWidget {
  const CollectionSuggestionsSliver({
    super.key,
    required this.collection,
    required this.tracks,
    this.source,
  });

  /// Tells the collection from others, such as `album:<name>`.
  final String collection;

  /// Its songs, most important first.
  final List<SuggestionSeed> tracks;
  final String? source;

  @override
  ConsumerState<CollectionSuggestionsSliver> createState() =>
      _CollectionSuggestionsSliverState();
}

class _CollectionSuggestionsSliverState
    extends ConsumerState<CollectionSuggestionsSliver> {
  var _round = 0;
  CollectionSuggestions? _shown;

  @override
  Widget build(BuildContext context) {
    final answer = ref.watch(
      _suggestionsProvider(
        _Request(widget.collection, _round, widget.source, widget.tracks),
      ),
    );
    // The last round stays, dimmed, while another one is looked up, and
    // when that finds nothing.
    final found = answer.value;
    if (found != null && found.tracks.isNotEmpty) _shown = found;
    final shown = _shown;
    if (context.isMaterialLook) {
      // Songs that join the library while the page is open stay listed.
      return LateSliver(
        sliver: shown == null ? null : _section(shown, answer.isLoading),
      );
    }
    return shown == null
        ? const SliverToBoxAdapter()
        : _section(shown, answer.isLoading);
  }

  Widget _row(List<ExtensionTrackResult> tracks, int index, Key key) {
    final row = OnlineSongRow(
      result: tracks[index],
      queue: tracks,
      margin: homeInset,
      showSource: false,
    );
    return context.isMaterialLook
        ? TrackCardSegment.at(
            key: key,
            index: index,
            count: tracks.length,
            child: row,
          )
        : DividedRow(key: key, child: row);
  }

  Widget _section(CollectionSuggestions shown, bool loading) {
    return SliverAnimatedOpacity(
      opacity: loading ? 0.38 : 1,
      duration: const Duration(milliseconds: 150),
      sliver: SliverList.list(
        children: [
          _SuggestionsHeader(
            related: shown.related,
            onRefresh: () => setState(() => _round++),
          ),
          for (final (index, track) in shown.tracks.indexed)
            _row(
              shown.tracks,
              index,
              ValueKey('suggestion-${track.uniqueKey}'),
            ),
        ],
      ),
    );
  }
}

class _SuggestionsHeader extends StatelessWidget {
  const _SuggestionsHeader({required this.related, required this.onRefresh});

  final bool related;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(
        context.isMaterialLook ? connectedRunTitleInset : homeInset,
        24,
        context.isMaterialLook ? 16 : 8,
        8,
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    tr('Suggested songs'),
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  related
                      ? tr('Based on the songs above')
                      : tr('More from these artists'),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: tr('Suggest other songs'),
            onPressed: onRefresh,
            icon: LookIcon(
              CupertinoIcons.refresh,
              size: 20,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

/// The genre most of [tracks] have, if any has one.
String? mostCommonGenre(Iterable<Track> tracks) {
  final counts = <String, int>{};
  for (final track in tracks) {
    final genre = track.genre?.trim() ?? '';
    if (genre.isNotEmpty) counts[genre] = (counts[genre] ?? 0) + 1;
  }
  return counts.isEmpty
      ? null
      : counts.entries.reduce((a, b) => b.value > a.value ? b : a).key;
}

/// Shelves under the songs of an album of the library, all from this device:
/// its artist's other albums, and other artists' albums in its genre. One
/// without albums is left out.
class LibraryAlbumShelves extends ConsumerWidget {
  const LibraryAlbumShelves({
    super.key,
    required this.album,
    required this.tracks,
  });

  final String album;
  final List<Track> tracks;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final first = tracks.firstOrNull;
    final artist = first?.albumArtist ?? first?.artist;
    final genre = mostCommonGenre(tracks)?.toLowerCase();
    final others = [
      for (final other
          in ref.watch(trackGroupsProvider(TrackGroup.album)).value ??
              const <TrackGroupSummary>[])
        if (other.name != album) other,
    ];
    final byArtist = artist == null
        ? const <TrackGroupSummary>[]
        : AlbumSort.yearDown.apply([
            for (final other in others)
              if (other.artist?.toLowerCase() == artist.toLowerCase()) other,
          ]);
    final ofGenre = genre == null
        ? const <String?>{}
        : {
            for (final track
                in ref.watch(allTracksProvider).value ?? const <Track>[])
              if (track.genre?.trim().toLowerCase() == genre) track.album,
          };
    // Each album has its own place in the order, so these are not always the
    // first ones of the alphabet.
    int place(TrackGroupSummary other) =>
        stableTextHash('$album|${other.name}');
    final alike = [
      for (final other in others)
        if (ofGenre.contains(other.name) && !byArtist.contains(other)) other,
    ]..sort((a, b) => place(a).compareTo(place(b)));

    CollectionShelfItem tile(TrackGroupSummary album, String subtitle) => (
      cover: album.artPath,
      title: album.name,
      subtitle: subtitle,
      page: (_) => GroupScreen(
        group: TrackGroup.album,
        name: album.name,
        artPath: album.artPath,
      ),
    );
    return _Shelves([
      if (byArtist.isNotEmpty)
        (
          title: tr('More by {artist}', {'artist': artist!}),
          onShowAll: () => Navigator.of(context).push(
            SteadyPageRoute<void>(
              builder: (_) =>
                  GroupScreen(group: TrackGroup.artist, name: artist),
            ),
          ),
          tiles: [
            for (final album in byArtist.take(_shelfLimit))
              tile(album, album.year?.toString() ?? ''),
          ],
        ),
      if (alike.isNotEmpty)
        (
          title: tr('You might also like'),
          onShowAll: null,
          tiles: [
            for (final album in alike.take(_shelfLimit))
              tile(album, album.artist ?? ''),
          ],
        ),
    ]);
  }
}

/// An artist's albums, read from the source they were found in.
final _artistAlbumsProvider = FutureProvider.autoDispose
    .family<List<ExtensionTrackResult>, ({String source, String artist})>((
      ref,
      key,
    ) async {
      final found = await ref
          .watch(extensionChannelProvider)
          .getArtist(providerId: key.source, artistId: key.artist);
      return found?.albums ?? const [];
    }, retry: (_, _) => null);

/// The other albums of an online album's artist, from the same source.
class OnlineAlbumShelves extends ConsumerWidget {
  const OnlineAlbumShelves({
    super.key,
    required this.album,
    required this.artistId,
    required this.artist,
  });

  final ExtensionTrackResult album;
  final String artistId;
  final String artist;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final key = (source: album.providerId, artist: artistId);
    final albums = [
      for (final other
          in ref.watch(_artistAlbumsProvider(key)).value ??
              const <ExtensionTrackResult>[])
        if (other.id != album.id && other.title != album.title) other,
    ];
    return _Shelves([
      if (albums.isNotEmpty)
        (
          title: tr('More by {artist}', {'artist': artist}),
          onShowAll: () => openOnlineCollection(
            context,
            ExtensionTrackResult(
              id: artistId,
              title: artist,
              artist: artist,
              providerId: album.providerId,
              providerName: album.providerName,
              itemType: 'artist',
            ),
          ),
          tiles: [
            for (final other in albums.take(_shelfLimit))
              (
                cover: other.coverUrl,
                title: other.title,
                subtitle: context.isMaterialLook
                    ? other.releaseDate.split('-').first
                    : other.artist,
                page: (_) => OnlineAlbumPage(album: other),
              ),
          ],
        ),
    ]);
  }
}

/// Rows of covers one under the other, each under its name.
class _Shelves extends StatelessWidget {
  const _Shelves(this.shelves);

  final List<
    ({String title, VoidCallback? onShowAll, List<CollectionShelfItem> tiles})
  >
  shelves;

  @override
  Widget build(BuildContext context) => SliverList.list(
    children: [
      for (final (:title, :onShowAll, :tiles) in shelves)
        if (context.isMaterialLook)
          CollectionShelf(title: title, onShowAll: onShowAll, items: tiles)
        else
          Padding(
            padding: const EdgeInsets.only(top: 28),
            child: HomeSection(
              title: title,
              onShowAll: onShowAll,
              child: HomeShelf(
                itemCount: tiles.length,
                itemBuilder: (_, index) => Builder(
                  builder: (tile) => HomeShelfTile(
                    artPath: tiles[index].cover,
                    title: tiles[index].title,
                    subtitle: tiles[index].subtitle,
                    onTap: () => pushFromCard<void>(
                      tile,
                      cardRadius: homeCoverRadius,
                      builder: tiles[index].page,
                    ),
                  ),
                ),
              ),
            ),
          ),
    ],
  );
}
