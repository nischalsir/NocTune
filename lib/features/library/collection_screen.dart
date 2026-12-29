import 'package:flutter/cupertino.dart' show CupertinoButton, CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/format.dart';
import '../../core/widgets/artwork.dart';
import '../../core/widgets/cover_surface.dart';
import '../../core/widgets/first_entrance.dart';
import '../../core/widgets/pill_button.dart';
import '../../data/models/playlist.dart';
import '../../data/models/track.dart';
import '../../data/repositories/library_repository.dart';
import '../../third_party/mornye/action_button.dart';
import '../../third_party/mornye/collection_artwork.dart';
import '../../third_party/mornye/glass_press.dart';
import '../../third_party/mornye/settings_rows.dart';
import '../../third_party/mornye/smart_playlist.dart';
import '../../third_party/spotiflac/mornye_chrome.dart';
import '../../third_party/spotiflac/mornye_theme.dart';
import '../home/home_pins.dart';
import '../home/home_shelves.dart' show homeInset;
import 'collection_actions.dart';
import 'collection_related.dart';
import 'cover_viewer.dart';
import 'covers.dart';
import 'groups_page.dart';
import 'library_page.dart';
import 'library_selection.dart';
import 'library_tiles.dart';
import 'library_view.dart';
import 'playlist_dialogs.dart';
import 'reorder_page.dart';
import 'share.dart';
import 'smart_playlist_editor.dart';
import 'smart_playlists.dart';
import 'song_rows.dart';

/// A page for the songs of one album, artist, genre, folder or playlist, or
/// for the favourites.
///
/// From the top: the cover, its name with how many songs it holds and how
/// long they run, Shuffle, Play and adding, and the songs. All of it scrolls
/// as one list; the way back and the page's own menu stay at the top.
class _CollectionPage extends ConsumerStatefulWidget {
  const _CollectionPage({
    required this.title,
    required this.tracks,
    required this.empty,
    this.playlistId,
    this.cover,
    this.roundCover = false,
    this.artist,
    this.year,
    this.sortKey,
    this.sorts = const [],
    this.numbered = false,
    this.albums = false,
    this.onAdd,
    this.menuTooltip = 'Options',
    this.menu,
    this.tinted = false,
    this.mix = false,
    this.subtitle,
    this.note,
    this.end,
  });

  final String title;
  final AsyncValue<List<Track>> tracks;

  /// Shown under the header when there are no songs.
  final Widget empty;
  final int? playlistId;

  /// The page's picture. The songs' own stands in until there is one.
  final String? cover;
  final bool roundCover;

  /// An album's artist, whose page the name leads to, and its year.
  final String? artist;
  final int? year;

  /// What the chosen order of the songs is kept under, and the orders to
  /// choose from, the first of them the one the songs come in. A page
  /// without them lists its songs as they come.
  final String? sortKey;
  final List<CollectionSort> sorts;

  /// An album's rows have their number in place of the cover, under a
  /// heading for each disc when there are several.
  final bool numbered;

  /// Offers the albums the songs are from beside the songs.
  final bool albums;

  /// What the button after Play does; adds the songs to a playlist when
  /// null.
  final VoidCallback? onAdd;
  final String menuTooltip;

  /// What the page's menu offers after what every collection has.
  final List<List<LibraryAction>> Function(BuildContext button)? menu;

  /// Gives the page a colour of its own from its cover.
  final bool tinted;

  /// Fills the top of the page with the covers of the songs.
  final bool mix;

  /// Plain lines under the name, and under the details.
  final String? subtitle;
  final String? note;

  /// What follows the songs.
  final List<Widget> Function(List<Track> tracks)? end;

  @override
  ConsumerState<_CollectionPage> createState() => _CollectionPageState();
}

class _CollectionPageState extends ConsumerState<_CollectionPage> {
  final _selection = LibrarySelection();
  final _page = GlobalKey<LibraryPageState>();
  String _query = '';

  @override
  void dispose() {
    _selection.dispose();
    super.dispose();
  }

  Future<void> _sort(BuildContext button, CollectionSort sort) async {
    final chosen = await showSettingsChoices<CollectionSort>(
      button,
      title: 'Sort songs',
      selected: sort,
      choices: [
        for (final sort in widget.sorts)
          (value: sort, icon: sort.icon, title: sort.label, subtitle: null),
      ],
    );
    if (chosen == null) return;
    ref
        .read(libraryViewProvider.notifier)
        .sortCollection(widget.sortKey!, chosen);
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final coverSize = (width * 0.65).clamp(140.0, 280.0);
    final (artistSongs, savedSort) = ref.watch(
      libraryViewProvider.select(
        (view) => (view.artistSongs, view.collectionSorts[widget.sortKey]),
      ),
    );
    final sort = savedSort ?? widget.sorts.firstOrNull;
    final loaded = widget.tracks.value;
    final all = sort == null || loaded == null
        ? loaded ?? const <Track>[]
        : sort.apply(loaded);
    final tracks = _query.isEmpty
        ? all
        : [
            for (final track in all)
              if ([
                track.title,
                track.displayArtist,
                track.displayAlbum,
              ].any((text) => text.toLowerCase().contains(_query)))
                track,
          ];
    final showAlbums = widget.albums && !artistSongs && _query.isEmpty;

    void menu(BuildContext button) => showLibraryMenu(
      button,
      groups: [
        if (all.isNotEmpty) ...[
          [
            libraryAction(
              CupertinoIcons.text_insert,
              'Play next',
              () => playCollectionNext(context, ref, all),
            ),
            libraryAction(
              CupertinoIcons.text_append,
              'Add to queue',
              () => queueCollection(context, ref, all),
            ),
            libraryAction(
              CupertinoIcons.text_badge_plus,
              'Add to playlist…',
              () => showAddTracksToPlaylist(button, ref, all),
            ),
          ],
          [
            if (widget.numbered && all.length > 1)
              libraryAction(
                CupertinoIcons.search,
                'Find a song',
                () => _page.currentState?.search(),
              ),
            if (!showAlbums)
              libraryAction(
                CupertinoIcons.checkmark_circle,
                'Select songs',
                _selection.start,
              ),
            if (widget.sortKey != null)
              libraryAction(
                CupertinoIcons.arrow_up_arrow_down,
                'Sort by',
                () => _sort(button, sort),
                detail: sort!.label,
              ),
          ],
        ],
        ...?widget.menu?.call(button),
      ],
    );

    final header = _Header(
      page: widget,
      tracks: loaded == null ? null : all,
      coverSize: coverSize,
      onAdd: widget.onAdd ?? () => showAddTracksToPlaylist(context, ref, all),
    );
    final page = SongSelectionHost(
      selection: _selection,
      tracks: showAlbums ? const [] : tracks,
      playlistId: widget.playlistId,
      // The rows come in the first time the collection is opened.
      child: EntranceScope(
        id: 'collection-${widget.playlistId ?? widget.title}',
        child: LibraryPage(
          title: widget.title,
          largeTitle: false,
          titleAt: widget.mix
              ? fullArtworkTitleTop(context) -
                    MediaQuery.paddingOf(context).top -
                    LibraryPage.barHeight
              : coverSize + 62,
          artwork: widget.mix ? header : null,
          key: _page,
          searchHint: all.length < 2 ? null : 'Find in ${widget.title}',
          // An album has the button that shares it there.
          searchButton: !widget.numbered,
          onSearch: (query) => setState(() => _query = query.toLowerCase()),
          actions: [
            if (widget.numbered && all.isNotEmpty)
              (
                icon: CupertinoIcons.share,
                label: 'Share',
                onPressed: (button) =>
                    sharePlaylist(button, name: widget.title, tracks: all),
              ),
            if (all.isNotEmpty || widget.menu != null)
              (
                icon: CupertinoIcons.ellipsis,
                label: widget.menuTooltip,
                onPressed: menu,
              ),
          ],
          slivers: (context) => [
            if (_query.isEmpty && !widget.mix)
              SliverToBoxAdapter(child: header),
            if (widget.albums && _query.isEmpty && all.isNotEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    homeInset,
                    0,
                    homeInset,
                    16,
                  ),
                  child: MornyeSegmentedControl(
                    labels: const ['Albums', 'Songs'],
                    selectedIndex: artistSongs ? 1 : 0,
                    onChanged: (index) => ref
                        .read(libraryViewProvider.notifier)
                        .change(
                          (view) => view.copyWith(artistSongs: index == 1),
                        ),
                  ),
                ),
              ),
            ...librarySlivers(widget.tracks, (_) {
              if (all.isEmpty) return [widget.empty];
              if (tracks.isEmpty) {
                return const [
                  LibraryEmpty(
                    icon: CupertinoIcons.search,
                    title: 'No matches',
                    message: 'No song here matches.',
                  ),
                ];
              }
              if (showAlbums) return [_AlbumsOf(tracks: all)];
              return [
                ..._songs(tracks),
                if (_query.isEmpty) ...?widget.end?.call(all),
              ];
            }),
          ],
        ),
      ),
    );
    return widget.tinted
        ? CoverSurface(cover: widget.cover ?? _coverOf(all), child: page)
        : page;
  }

  List<Widget> _songs(List<Track> tracks) {
    SongRows rows(List<Track> some, int first) => SongRows(
      tracks: some,
      queue: tracks,
      first: first,
      selection: _selection,
      playlistId: widget.playlistId,
      numbered: widget.numbered,
      albumArtist: widget.artist,
      divided: widget.tinted,
    );
    final discs = {for (final track in tracks) track.discNumber ?? 1};
    if (!widget.numbered || discs.length < 2) return [rows(tracks, 0)];
    var first = 0;
    return [
      for (final disc in discs)
        SliverMainAxisGroup(
          slivers: [
            PinnedHeaderSliver(child: LibraryHeading('Disc $disc')),
            () {
              final some = [
                for (final track in tracks)
                  if ((track.discNumber ?? 1) == disc) track,
              ];
              first += some.length;
              return rows(some, first - some.length);
            }(),
          ],
        ),
    ];
  }
}

/// The first cover there is among [tracks].
String? _coverOf(List<Track> tracks) =>
    tracks.map((track) => track.artPath).nonNulls.firstOrNull;

/// The albums the songs of an artist are from, and the songs of theirs that
/// name none.
class _AlbumsOf extends ConsumerWidget {
  const _AlbumsOf({required this.tracks});

  final List<Track> tracks;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final names = {for (final track in tracks) track.album};
    final albums = AlbumSort.yearDown.apply([
      for (final album
          in ref.watch(trackGroupsProvider(TrackGroup.album)).value ??
              const <TrackGroupSummary>[])
        if (names.contains(album.name)) album,
    ]);
    if (albums.isEmpty) {
      return const LibraryEmpty(
        icon: CupertinoIcons.square_stack,
        title: 'No albums',
        message: 'None of these songs has an album tag. They are under Songs.',
      );
    }
    return CoverGrid(
      itemCount: albums.length,
      itemBuilder: (_, index, width) =>
          AlbumTile(album: albums[index], size: width),
    );
  }
}

/// The cover, the name and its details, and the buttons that play it.
class _Header extends ConsumerWidget {
  const _Header({
    required this.page,
    required this.tracks,
    required this.coverSize,
    required this.onAdd,
  });

  final _CollectionPage page;

  /// Null until the songs have been read.
  final List<Track>? tracks;
  final double coverSize;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tracks = this.tracks;
    final artist = page.artist;
    final length = (tracks ?? const <Track>[]).fold(
      Duration.zero,
      (total, track) => total + track.duration,
    );
    final details = [
      if (page.year case final year?) '$year',
      if (tracks != null) songCount(tracks.length),
      if (tracks != null && tracks.isNotEmpty) formatLongDuration(length),
    ].join(' · ');

    return CollectionHeader(
      title: page.title,
      artwork: !page.mix
          ? null
          : tracks == null || tracks.isEmpty
          ? [page.cover]
          : mixCovers([
              for (final track in tracks)
                (
                  '${track.albumArtist ?? track.artist}|${track.album}',
                  track.artPath,
                ),
            ]),
      note: page.note,
      cover: page.cover ?? _coverOf(tracks ?? const []),
      songFile: tracks
          ?.where(
            (track) =>
                track.artPath != null &&
                (page.cover == null || track.artPath == page.cover),
          )
          .firstOrNull
          ?.uri,
      coverSize: coverSize,
      roundCover: page.roundCover,
      artist: artist ?? page.subtitle,
      onArtist: artist == null
          ? null
          : () => ref.read(openGroupProvider.notifier).open((
              group: TrackGroup.artist,
              name: artist,
              artPath: null,
            )),
      details: details,
      onShuffle: () => playCollection(ref, tracks!, shuffled: true),
      onPlay: tracks == null || tracks.isEmpty
          ? null
          : () => playCollection(ref, tracks),
      end: CollectionRoundButton(
        icon: page.onAdd == null
            ? CupertinoIcons.text_badge_plus
            : CupertinoIcons.add,
        label: page.onAdd == null ? 'Add to playlist' : 'Add songs',
        onPressed: onAdd,
      ),
    );
  }
}

/// The top of a collection's page: its cover, its name with who it is by and
/// what is in it, and the buttons that play it.
class CollectionHeader extends StatelessWidget {
  const CollectionHeader({
    super.key,
    required this.title,
    required this.cover,
    required this.coverSize,
    required this.details,
    required this.onShuffle,
    required this.onPlay,
    this.songFile,
    this.roundCover = false,
    this.artist,
    this.onArtist,
    this.end,
    this.artwork,
    this.note,
    this.buttons,
  });

  final String title;
  final String? cover;

  /// A song that has [cover] in its file, at its full size.
  final String? songFile;
  final double coverSize;
  final bool roundCover;
  final String? artist;

  /// Opens the page of [artist], whose name is plain text without it.
  final VoidCallback? onArtist;
  final String details;
  final VoidCallback onShuffle;

  /// Null while there is nothing to play, which leaves the buttons out.
  final VoidCallback? onPlay;

  /// The button after Play.
  final Widget? end;

  /// One cover or four that fill the top of the page, in place of [cover].
  final List<String?>? artwork;

  /// A small line under the details.
  final String? note;

  /// Stand in place of Shuffle, Play and [end].
  final List<Widget>? buttons;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final artist = this.artist;
    final artwork = this.artwork;
    final radius = roundCover ? coverSize / 2 : 10.0;

    final details = Padding(
      padding: EdgeInsets.fromLTRB(
        homeInset,
        artwork == null ? 20 : fullArtworkTitleTop(context),
        homeInset,
        0,
      ),
      child: Column(
        children: [
          if (artwork == null) ...[
            CoverViewerTap(
              cover: cover,
              songFile: songFile,
              title: title,
              artist: artist,
              radius: radius,
              child: DecoratedBox(
                key: const ValueKey('collection-covers'),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(radius),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.16),
                      blurRadius: 20,
                      offset: const Offset(0, 10),
                    ),
                  ],
                ),
                child: Artwork(path: cover, size: coverSize, radius: radius),
              ),
            ),
            const SizedBox(height: 20),
          ],
          Semantics(
            header: true,
            child: Text(
              title,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          if (artist != null)
            CupertinoButton(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
              minimumSize: const Size(44, 28),
              onPressed: onArtist,
              child: Text(
                artist,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyLarge?.copyWith(
                  fontSize: 20,
                  color: onArtist == null ? null : colors.primary,
                ),
              ),
            ),
          for (final line in [this.details, ?note])
            if (line.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                line,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall,
              ),
            ],
          if (onPlay != null) ...[
            SizedBox(height: artwork == null ? 12 : 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              spacing: 14,
              children:
                  buttons ??
                  [
                    CollectionRoundButton(
                      icon: CupertinoIcons.shuffle,
                      label: 'Shuffle',
                      onPressed: onShuffle,
                    ),
                    CollectionPill(
                      icon: CupertinoIcons.play_fill,
                      label: 'Play',
                      onPressed: onPlay,
                    ),
                    ?end,
                  ],
            ),
            if (artwork == null) ...[
              const SizedBox(height: 23),
              Divider(
                height: 1,
                color: colors.onSurface.withValues(alpha: 0.16),
              ),
              const SizedBox(height: 8),
            ] else
              const SizedBox(height: 28),
          ],
        ],
      ),
    );
    return artwork == null
        ? details
        : Stack(
            alignment: Alignment.topCenter,
            children: [
              FullArtwork(
                key: const ValueKey('collection-covers'),
                covers: artwork,
              ),
              details,
            ],
          );
  }
}

/// The wide button between the round ones.
class CollectionPill extends StatelessWidget {
  const CollectionPill({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.kind = MornyeActionKind.prominent,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final MornyeActionKind kind;

  @override
  Widget build(BuildContext context) => Flexible(
    child: SizedBox(
      width: 160,
      height: 50,
      child: MornyeActionButton(
        icon: icon,
        label: label,
        onPressed: onPressed,
        kind: kind,
      ),
    ),
  );
}

/// A soft round button beside Play.
class CollectionRoundButton extends StatelessWidget {
  const CollectionRoundButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: label,
    excludeFromSemantics: true,
    child: Semantics(
      label: label,
      child: MornyeGlassPress(
        radius: 24,
        child: CupertinoButton(
          padding: EdgeInsets.zero,
          minimumSize: const Size.square(48),
          borderRadius: BorderRadius.circular(24),
          color: MornyeTheme.controlFill(context),
          onPressed: onPressed,
          child: Icon(
            icon,
            size: 20,
            color: Theme.of(context).colorScheme.primary,
          ),
        ),
      ),
    ),
  );
}

const _gone = LibraryEmpty(
  icon: CupertinoIcons.music_note,
  title: 'Nothing here any more',
  message: 'These songs are no longer in your library.',
);

/// The tracks of one album, artist, genre or folder.
class GroupScreen extends ConsumerWidget {
  const GroupScreen({
    super.key,
    required this.group,
    required this.name,
    this.artPath,
  });

  final TrackGroup group;
  final String name;

  /// The cover of what opened the page, which shows while the tracks are
  /// still being read.
  final String? artPath;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tracks = ref.watch(groupTracksProvider((group: group, name: name)));
    final first = tracks.value?.firstOrNull;
    final album = group == TrackGroup.album;
    return _CollectionPage(
      title: groupTitle(group, name),
      tracks: tracks,
      cover: artPath,
      roundCover: group == TrackGroup.artist,
      artist: album ? first?.albumArtist ?? first?.artist : null,
      year: album ? first?.year : null,
      numbered: album,
      albums: group == TrackGroup.artist,
      tinted: album,
      end: album
          ? (tracks) => [
              CollectionFooter(
                released: first?.year?.toString(),
                lengths: [for (final track in tracks) track.duration],
              ),
              CollectionEndSliver(
                builder: (_) => [
                  CollectionSuggestionsSliver(
                    collection: 'album:$name',
                    tracks: [for (final track in tracks) suggestionSeed(track)],
                  ),
                  LibraryAlbumShelves(album: name, tracks: tracks),
                ],
              ),
            ]
          : null,
      empty: _gone,
      menu: first == null
          ? null
          : (button) => [
              [
                homePinAction(
                  button,
                  ref,
                  HomePin.group(
                    group,
                    name,
                    title: groupTitle(group, name),
                    artPath: artPath ?? first.artPath,
                  ),
                ),
              ],
            ],
    );
  }
}

/// The songs of a mix made for the listener.
class MixScreen extends ConsumerWidget {
  const MixScreen({
    super.key,
    required this.title,
    required this.trackIds,
    this.subtitle,
    this.artPath,
  });

  final String title;
  final List<int> trackIds;

  /// The artists it leads with.
  final String? subtitle;

  /// Its first cover, which gives the page its colour.
  final String? artPath;

  @override
  Widget build(BuildContext context, WidgetRef ref) => _CollectionPage(
    title: title,
    tracks: ref.watch(tracksByIdsProvider(trackIds.join(','))),
    empty: _gone,
    cover: artPath,
    tinted: true,
    mix: true,
    subtitle: subtitle,
    note: 'Made from your Library, updated daily',
  );
}

/// The tracks the user has favourited, under a cover they can choose.
class FavouritesScreen extends ConsumerWidget {
  const FavouritesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cover = ref.watch(favouritesCoverProvider);

    Future<void> setCover(String? path) async {
      ref.read(favouritesCoverProvider.notifier).set(path);
      await ref.read(coverStoreProvider).discard(cover);
    }

    return _CollectionPage(
      title: 'Favourites',
      cover: cover,
      tracks: ref.watch(favoritesProvider),
      sortKey: 'favourites',
      sorts: [
        for (final sort in CollectionSort.values)
          if (sort != CollectionSort.custom) sort,
      ],
      empty: const LibraryEmpty(
        icon: CupertinoIcons.heart,
        title: 'No favourites yet',
        message: 'Tap the heart on a song you love to keep it here.',
      ),
      menuTooltip: 'Favourites options',
      menu: (button) => [
        [
          homePinAction(button, ref, HomePin.favourites),
          libraryAction(CupertinoIcons.photo, 'Change cover', () async {
            final picked = await ref.read(coverStoreProvider).pick();
            if (picked != null) await setCover(picked);
          }),
          if (cover != null)
            libraryAction(
              CupertinoIcons.clear_circled,
              'Remove cover',
              () => setCover(null),
            ),
        ],
      ],
    );
  }
}

/// The songs that match the rules of a smart playlist now.
class SmartPlaylistScreen extends ConsumerWidget {
  const SmartPlaylistScreen({super.key, required this.playlist});

  final SmartPlaylist playlist;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Follow edits made from this screen.
    final current =
        ref
            .watch(smartPlaylistsProvider)
            .where((candidate) => candidate.id == playlist.id)
            .firstOrNull ??
        playlist;
    return _CollectionPage(
      title: current.name,
      tracks: ref.watch(smartTracksProvider(current.rules)),
      sortKey: 'smart-${playlist.id}',
      sorts: [
        for (final sort in CollectionSort.values)
          if (sort != CollectionSort.custom) sort,
      ],
      empty: LibraryEmpty(
        icon: CupertinoIcons.wand_stars,
        title: 'No songs match yet',
        message: 'Songs show up here as soon as they fit the rules.',
        action: PillButton(
          icon: CupertinoIcons.slider_horizontal_3,
          label: 'Edit rules',
          filled: true,
          onTap: () => openSmartPlaylistEditor(context, playlist: current),
        ),
      ),
      menuTooltip: 'Playlist options',
      menu: (_) => smartPlaylistActions(
        context,
        ref,
        current,
        onDeleted: () {
          if (context.mounted) Navigator.of(context).pop();
        },
      ),
    );
  }
}

/// One playlist: an album of the user's own making, with tracks they pick
/// and a cover they can choose.
class PlaylistScreen extends ConsumerWidget {
  const PlaylistScreen({super.key, required this.playlist});

  final Playlist playlist;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Follow renames and cover changes made from this screen.
    final current =
        ref
            .watch(playlistsProvider)
            .value
            ?.where((candidate) => candidate.id == playlist.id)
            .firstOrNull ??
        playlist;
    final tracks = ref.watch(playlistTracksProvider(playlist.id));
    final key = 'playlist-${playlist.id}';

    void addSongs() => addSongsTo(context, ref, current);

    // From the order they were put in, however they are listed now.
    void editOrder() => Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ReorderPage(
          items: [
            for (final track in tracks.value!)
              (
                id: track.id,
                artPath: track.artPath,
                title: track.title,
                subtitle: track.displayArtist,
              ),
          ],
          onSave: (ids) async {
            await ref
                .read(libraryRepositoryProvider)
                .reorderPlaylist(playlist.id, ids);
            ref
                .read(libraryViewProvider.notifier)
                .sortCollection(key, CollectionSort.custom);
          },
        ),
      ),
    );

    return _CollectionPage(
      title: current.name,
      playlistId: playlist.id,
      cover: current.cover,
      tracks: tracks,
      sortKey: key,
      sorts: CollectionSort.values,
      onAdd: addSongs,
      empty: LibraryEmpty(
        icon: CupertinoIcons.music_note_list,
        title: 'This playlist is empty',
        message: 'Pick the songs that belong in it.',
        action: PillButton(
          icon: CupertinoIcons.add,
          label: 'Add songs',
          filled: true,
          onTap: addSongs,
        ),
      ),
      menuTooltip: 'Playlist options',
      menu: (button) => [
        [
          libraryAction(CupertinoIcons.add, 'Add songs', addSongs),
          if ((tracks.value?.length ?? 0) > 1)
            libraryAction(
              CupertinoIcons.line_horizontal_3,
              'Edit order',
              editOrder,
            ),
        ],
        ...playlistActions(
          context,
          ref,
          current,
          onDeleted: () {
            if (context.mounted) Navigator.of(context).pop();
          },
        ),
      ],
    );
  }
}
