// The results of a search, laid out as Mornye's glass style lays them out
// (lib/screens/home_tab_search_results.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune: the library's own
// matches come before what the online source found, and both are played with
// NocTune's player.

import 'package:flutter/cupertino.dart' show CupertinoButton, CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../data/models/playlist.dart';
import '../../data/models/track.dart';
import '../../data/repositories/library_repository.dart';
import '../../third_party/mornye/search_rows.dart';
import '../../third_party/mornye/search_sort.dart';
import '../../third_party/mornye/settings_rows.dart';
import '../../third_party/mornye/smart_playlist.dart';
import '../extensions/extension_actions.dart';
import '../extensions/extension_controller.dart';
import '../extensions/extension_models.dart';
import '../library/collection_actions.dart';
import '../library/collection_screen.dart';
import '../library/smart_playlists.dart';
import '../library/track_menu.dart';
import 'online_results.dart';
import 'search_screen.dart' show SearchCategory;

/// What the library and [source] have for a search.
class SearchResults extends ConsumerStatefulWidget {
  const SearchResults({
    super.key,
    required this.query,
    required this.onlineQuery,
    required this.category,
    required this.source,
    required this.onPlayed,
  });

  final String query;

  /// [query] once the typing has paused, so not every letter is looked up.
  final String onlineQuery;
  final SearchCategory category;

  /// The online source to ask, or null to search the library alone.
  final String? source;

  /// Told when one of the results is used.
  final VoidCallback onPlayed;

  @override
  ConsumerState<SearchResults> createState() => _SearchResultsState();
}

class _SearchResultsState extends ConsumerState<SearchResults> {
  /// The library's songs shown before what was found online, until the rest
  /// is asked for.
  static const _few = 5;

  SearchSort _sort = SearchSort.defaultOrder;
  bool _allLocal = false;

  /// What was found last. It stays while the next letters are looked up, so
  /// the page does not empty between them.
  List<Track>? _local;
  List<ExtensionTrackResult> _online = const [];

  @override
  void didUpdateWidget(SearchResults old) {
    super.didUpdateWidget(old);
    if (old.query != widget.query) _allLocal = false;
    if (old.source != widget.source || old.category != widget.category) {
      _online = const [];
    }
  }

  Future<void> _chooseSort() async {
    final chosen = await showSettingsChoices<SearchSort>(
      context,
      title: 'Sort results',
      selected: _sort,
      choices: [
        for (final sort in SearchSort.values)
          (value: sort, icon: sort.icon, title: sort.label, subtitle: null),
      ],
    );
    if (chosen != null && mounted) setState(() => _sort = chosen);
  }

  List<ExtensionTrackResult> _sorted(Iterable<ExtensionTrackResult> found) =>
      _sort.apply(
        found.toList(),
        title: (item) => item.title,
        artist: (item) => item.artist,
        duration: (item) => item.duration,
        date: (item) => item.releaseDate,
      );

  @override
  Widget build(BuildContext context) {
    final SearchResults(:query, :category, :source, :onPlayed) = widget;
    final local = ref.watch(searchResultsProvider(query));
    final request = (
      query: widget.onlineQuery,
      filter: category.filterId,
      providerId: source ?? '',
    );
    final online = source == null || category == SearchCategory.playlists
        ? const AsyncValue<List<ExtensionTrackResult>>.data([])
        : ref.watch(extensionFilteredSearchProvider(request));
    if (local.hasValue) _local = local.requireValue;
    if (online.hasError) {
      _online = const [];
    } else if (online.hasValue && !online.isLoading) {
      _online = online.requireValue;
    }
    final loading = online.isLoading || (_local == null && !local.hasError);

    bool shows(SearchCategory kind) =>
        category == SearchCategory.all || category == kind;

    final wanted = query.toLowerCase();
    final artists = <String, Track>{};
    final albums = <String, Track>{};
    for (final track in ref.watch(allTracksProvider).value ?? <Track>[]) {
      void add(Map<String, Track> found, String? raw) {
        final name = raw?.trim() ?? '';
        if (name.isNotEmpty && name.toLowerCase().contains(wanted)) {
          found.putIfAbsent(name, () => track);
        }
      }

      if (shows(SearchCategory.artists)) add(artists, track.artist);
      if (shows(SearchCategory.albums)) add(albums, track.album);
    }
    final playlists = [
      if (shows(SearchCategory.playlists)) ...[
        for (final playlist
            in ref.watch(playlistsProvider).value ?? const <Playlist>[])
          if (playlist.name.toLowerCase().contains(wanted)) _playlist(playlist),
        for (final playlist in ref.watch(smartPlaylistsProvider))
          if (playlist.name.toLowerCase().contains(wanted))
            _smartPlaylist(playlist),
      ],
    ];
    final songs = !shows(SearchCategory.songs)
        ? const <Track>[]
        : _sort.apply(
            _local ?? const <Track>[],
            title: (track) => track.title,
            artist: (track) => track.displayArtist,
            duration: (track) => track.duration,
            date: (track) => track.year?.toString() ?? '',
          );

    // Not every source keeps to the category it is asked for.
    final found = _sorted(_online);
    final foundSongs = [
      if (shows(SearchCategory.songs)) ...found.where((item) => item.isTrack),
    ];
    final foundAlbums = [
      if (shows(SearchCategory.albums))
        ...found.where((item) => item.isAlbum || item.isPlaylist),
    ];
    final foundArtists = [
      if (shows(SearchCategory.artists))
        ...found.where((item) => item.isArtist),
    ];
    final hasLocal =
        songs.isNotEmpty ||
        albums.isNotEmpty ||
        artists.isNotEmpty ||
        playlists.isNotEmpty;
    final hasOnline =
        foundSongs.isNotEmpty ||
        foundAlbums.isNotEmpty ||
        foundArtists.isNotEmpty;

    if (!hasLocal && !hasOnline) {
      if (loading) {
        return const SliverToBoxAdapter(
          child: MornyeSearchSkeleton(label: 'Searching…'),
        );
      }
      if (!online.hasError) {
        return MornyeSearchMessage(
          icon: CupertinoIcons.doc_text_search,
          title: 'No matches',
          message: category == SearchCategory.playlists
              ? 'None of your playlists matches "$query".'
              : source == null
              ? 'Nothing in your library matches "$query".'
              : 'Nothing was found for "$query".',
        );
      }
    }

    var sortShown = false;
    Widget heading(String title) {
      final first = !sortShown;
      sortShown = true;
      return SliverToBoxAdapter(
        child: first && (hasLocal || hasOnline)
            ? MornyeResultHeading.sorted(
                title,
                action: _sort == SearchSort.defaultOrder ? 'Sort' : _sort.label,
                onAction: _chooseSort,
                actionActive: _sort != SearchSort.defaultOrder,
              )
            : MornyeResultHeading(title),
      );
    }

    return SliverMainAxisGroup(
      slivers: [
        if (hasLocal) ...[
          heading('In your library'),
          _localCard(artists, albums, playlists, songs),
        ],
        for (final (title, found) in [
          ('Artists', foundArtists),
          ('Albums', foundAlbums),
        ])
          if (found.isNotEmpty) ...[
            heading(title),
            MornyeResultCard(
              itemCount: found.length,
              itemBuilder: (context, index) =>
                  OnlineCollectionRow(result: found[index], onOpened: onPlayed),
            ),
          ],
        if (foundSongs.isNotEmpty) ...[
          heading('Songs'),
          MornyeResultCard(
            itemCount: foundSongs.length,
            itemBuilder: (context, index) => OnlineSongRow(
              key: ValueKey('play-online-${foundSongs[index].uniqueKey}'),
              result: foundSongs[index],
              queue: foundSongs,
              onPlayed: onPlayed,
            ),
          ),
        ],
        if (online.hasError && !online.isLoading)
          SliverToBoxAdapter(
            child: MornyeSearchError(
              title: 'Search unavailable',
              message: extensionError(online.error!),
              onRetry: () =>
                  ref.invalidate(extensionFilteredSearchProvider(request)),
            ),
          )
        else if (online.isLoading && !hasOnline)
          const SliverToBoxAdapter(
            child: MornyeSearchSkeleton(label: 'Searching…', rows: 4),
          ),
      ],
    );
  }

  /// The library's matches on one card: artists, albums, playlists, then
  /// songs. With online results under it, the card starts short.
  Widget _localCard(
    Map<String, Track> artists,
    Map<String, Track> albums,
    List<Widget> playlists,
    List<Track> songs,
  ) {
    final count =
        artists.length + albums.length + playlists.length + songs.length;
    final short = widget.source != null && !_allLocal && count > _few + 1;
    Iterable<T> few<T>(Iterable<T> all, int most) =>
        short ? all.take(most) : all;
    final rows = [
      for (final MapEntry(key: name, value: track) in few(artists.entries, 2))
        _collection(TrackGroup.artist, name, track),
      for (final MapEntry(key: name, value: track) in few(albums.entries, 2))
        _collection(TrackGroup.album, name, track),
      ...few(playlists, 2),
    ];
    final shown = rows.length + few(songs, _few).length;
    return MornyeResultCard(
      itemCount: shown + (shown < count ? 1 : 0),
      itemBuilder: (context, index) {
        if (index < rows.length) return rows[index];
        if (index < shown) {
          return _LocalSongRow(
            tracks: songs,
            index: index - rows.length,
            onPlayed: widget.onPlayed,
          );
        }
        final theme = Theme.of(context);
        return SizedBox(
          width: double.infinity,
          child: CupertinoButton(
            onPressed: () => setState(() => _allLocal = true),
            child: Text(
              'Show all $count',
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
                color: theme.colorScheme.primary,
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _collection(TrackGroup group, String name, Track track) {
    final artist = group == TrackGroup.artist;
    return MornyeResultRow(
      cover: ResultCover(path: track.artPath, round: artist),
      title: name,
      subtitle: artist ? 'Artist' : 'Album · ${track.displayArtist}',
      onTap: () =>
          _open(GroupScreen(group: group, name: name, artPath: track.artPath)),
    );
  }

  Widget _playlist(Playlist playlist) => MornyeResultRow(
    cover: playlist.cover == null
        ? const _PlaylistIcon(CupertinoIcons.music_note_list)
        : ResultCover(path: playlist.cover),
    title: playlist.name,
    subtitle: 'Playlist · ${songCount(playlist.trackCount)}',
    onTap: () => _open(PlaylistScreen(playlist: playlist)),
  );

  Widget _smartPlaylist(SmartPlaylist playlist) => MornyeResultRow(
    cover: const _PlaylistIcon(CupertinoIcons.wand_stars),
    title: playlist.name,
    subtitle: 'Smart playlist',
    onTap: () => _open(SmartPlaylistScreen(playlist: playlist)),
  );

  void _open(Widget page) {
    widget.onPlayed();
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
  }
}

/// Stands for the cover of a playlist without one.
class _PlaylistIcon extends StatelessWidget {
  const _PlaylistIcon(this.icon);

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      width: MornyeResultRow.coverSize,
      height: MornyeResultRow.coverSize,
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(MornyeResultRow.coverRadius),
      ),
      child: Icon(icon, size: 24, color: colors.onSurfaceVariant),
    );
  }
}

/// A song of the library: a tap plays [tracks] from it on, or pauses it
/// while it is the one playing.
class _LocalSongRow extends ConsumerWidget {
  const _LocalSongRow({
    required this.tracks,
    required this.index,
    required this.onPlayed,
  });

  final List<Track> tracks;
  final int index;
  final VoidCallback onPlayed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final track = tracks[index];
    final current = ref.watch(
      currentTrackIdProvider.select((id) => id == track.id),
    );
    final playing =
        current &&
        ref.watch(
          playbackStateProvider.select(
            (state) => state.value?.playing ?? false,
          ),
        );
    return MornyeResultRow(
      cover: ResultCover(
        path: track.artPath,
        current: current,
        playing: playing,
      ),
      title: track.title,
      subtitle: track.displayArtist,
      current: current,
      onTap: () {
        onPlayed();
        final handler = ref.read(audioHandlerProvider);
        if (!current) {
          handler.playTracks(tracks, initialIndex: index);
        } else {
          playing ? handler.pause() : handler.play();
        }
      },
      onHold: (row) => showTrackMenu(row, ref, track),
      actions: [
        ResultMenuButton(
          title: track.title,
          onTap: (button) => showTrackMenu(button, ref, track, button: true),
        ),
      ],
    );
  }
}
