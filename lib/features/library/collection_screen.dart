import 'package:flutter/cupertino.dart' show CupertinoButton, CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/format.dart';
import '../../core/kept_options.dart';
import '../../core/theme/app_look.dart';
import '../../core/tr.dart';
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
import '../../third_party/mornye/material/app_sliver_header.dart';
import '../../third_party/mornye/material/collection_hero.dart';
import '../../third_party/mornye/material/cover_collage.dart';
import '../../third_party/mornye/material/hero_buttons.dart';
import '../../third_party/mornye/material/look_icon.dart';
import '../../third_party/mornye/material/result_rows.dart';
import '../../third_party/mornye/material/steady_page_route.dart';
import '../../third_party/mornye/material/track_card.dart';
import '../../third_party/mornye/settings_rows.dart';
import '../../third_party/mornye/smart_playlist.dart';
import '../../third_party/spotiflac/mornye_chrome.dart';
import '../../third_party/spotiflac/mornye_theme.dart';
import '../home/home_pins.dart';
import '../home/home_shelves.dart' show homeInset;
import 'artist_portraits.dart';
import 'artwork_finder.dart';
import 'collection_actions.dart';
import 'collection_related.dart';
import 'cover_viewer.dart';
import 'covers.dart';
import 'groups_page.dart';
import 'library_options.dart';
import 'library_page.dart';
import 'library_selection.dart';
import 'library_tiles.dart';
import 'library_view.dart';
import 'material_collection_page.dart';
import 'material_library_cells.dart';
import 'material_library_screen.dart' show LibraryAlbumGrid;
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
    this.menuTooltip,
    this.menu,
    this.tinted = false,
    this.mix = false,
    this.standInCover = false,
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
  final String? menuTooltip;

  /// What the page's menu offers after what every collection has.
  final List<List<LibraryAction>> Function(BuildContext button)? menu;

  /// Gives the page a colour of its own from its cover.
  final bool tinted;

  /// Fills the top of the page with the covers of the songs.
  final bool mix;

  /// Whether [cover] is only that of one of the songs, in place of which the
  /// Material look shows several of them.
  final bool standInCover;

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
  final _materialPage = GlobalKey<MaterialCollectionPageState>();
  String _query = '';

  /// The song that leads the covers at the top in the Material look: the last
  /// one of the page that played while it was open.
  Track? _lead;

  /// Whether the songs came after the page, which had opened with one cover.
  bool _loadedLate = false;

  @override
  void initState() {
    super.initState();
    _loadedLate = !widget.tracks.hasValue;
  }

  @override
  void dispose() {
    _selection.dispose();
    super.dispose();
  }

  Future<void> _sort(BuildContext button, CollectionSort sort) async {
    final chosen = await showSettingsChoices<CollectionSort>(
      button,
      title: tr('Sort songs'),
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
    // The Material look shows an artist's albums over their songs.
    final material = context.isMaterialLook;
    final showAlbums =
        !material && widget.albums && !artistSongs && _query.isEmpty;

    void menu(BuildContext button) => showLibraryMenu(
      button,
      groups: [
        if (all.isNotEmpty) ...[
          [
            libraryAction(
              CupertinoIcons.music_note_list,
              tr('Play next'),
              () => playCollectionNext(context, ref, all),
            ),
            libraryAction(
              CupertinoIcons.text_badge_plus,
              tr('Add to queue'),
              () => queueCollection(context, ref, all),
            ),
            libraryAction(
              CupertinoIcons.text_badge_plus,
              tr('Add to playlist…'),
              () => showAddTracksToPlaylist(button, ref, all),
            ),
          ],
          [
            if ((widget.numbered || material) && all.length > 1)
              libraryAction(
                CupertinoIcons.search,
                tr('Find a song'),
                () => material
                    ? _materialPage.currentState?.search()
                    : _page.currentState?.search(),
              ),
            if (!showAlbums)
              libraryAction(
                CupertinoIcons.list_bullet,
                tr('Select songs'),
                _selection.start,
              ),
            if (widget.sortKey != null)
              libraryAction(
                CupertinoIcons.arrow_up_arrow_down,
                tr('Sort by'),
                () => _sort(button, sort),
                detail: sort!.label,
              ),
          ],
        ],
        ...?widget.menu?.call(button),
      ],
    );

    if (material) return _material(all, tracks, menu);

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
          searchHint: all.length < 2
              ? null
              : tr('Find in {widget}', {'widget': widget.title}),
          // An album has the button that shares it there.
          searchButton: !widget.numbered,
          onSearch: (query) => setState(() => _query = query.toLowerCase()),
          actions: [
            if (widget.numbered && all.isNotEmpty)
              (
                icon: CupertinoIcons.share,
                label: tr('Share'),
                onPressed: (button) =>
                    sharePlaylist(button, name: widget.title, tracks: all),
              ),
            if (all.isNotEmpty || widget.menu != null)
              (
                icon: CupertinoIcons.ellipsis,
                label: widget.menuTooltip ?? tr('Options'),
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
                    labels: [tr('Albums'), tr('Songs')],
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
                return [
                  LibraryEmpty(
                    icon: CupertinoIcons.search,
                    title: tr('No matches'),
                    message: tr('No song here matches.'),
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

  Widget _material(
    List<Track> all,
    List<Track> tracks,
    ValueChanged<BuildContext> menu,
  ) {
    final page = widget;
    final loaded = page.tracks.hasValue;
    final ids = {for (final track in all) track.id};
    final playing = ref.watch(
      currentTrackIdProvider.select((id) => ids.contains(id) ? id : null),
    );
    if (playing != null) {
      _lead = all.firstWhere((track) => track.id == playing);
    } else if (!ids.contains(_lead?.id)) {
      _lead = null;
    }
    final cover = page.cover ?? _coverOf(all);
    final picks =
        page.cover != null && !page.standInCover ||
            page.numbered ||
            page.roundCover
        ? const <CollagePick>[]
        : collagePicks(all.map(collagePickOf));
    final collage = picks.length >= CoverCollage.fewest;
    final length = all.fold(
      Duration.zero,
      (total, track) => total + track.duration,
    );
    final artist = page.artist;
    void openArtist() => ref.read(openGroupProvider.notifier).open((
      group: TrackGroup.artist,
      name: artist!,
      artPath: null,
    ));
    Widget picture(BuildContext _) => CoverViewerTap(
      cover: cover,
      songFile: all
          .where(
            (track) =>
                track.artPath != null &&
                (page.cover == null || track.artPath == page.cover),
          )
          .firstOrNull
          ?.uri,
      title: page.title,
      artist: artist,
      radius: 0,
      child: LibraryPicture(
        cover,
        icon: page.roundCover
            ? CupertinoIcons.person
            : CupertinoIcons.music_note,
      ),
    );
    final albums = !page.albums || _query.isNotEmpty
        ? const <TrackGroupSummary>[]
        : _albumsOf(ref, all);
    final subtitle = artist ?? page.subtitle;

    return SongSelectionHost(
      selection: _selection,
      tracks: tracks,
      playlistId: page.playlistId,
      child: EntranceScope(
        id: 'collection-${page.playlistId ?? page.title}',
        child: ListenableBuilder(
          listenable: _selection,
          builder: (context, _) => MaterialCollectionPage(
            key: _materialPage,
            title: page.title,
            kind: page.roundCover
                ? HeroPictureKind.portrait
                : collage
                ? HeroPictureKind.collage
                : HeroPictureKind.cover,
            tint: collage ? _lead?.artPath ?? cover : cover,
            picture: (context, side) => collage
                ? CollageArrival(
                    before: _loadedLate ? picture : null,
                    child: CollectionCollage(
                      picks: picks,
                      lead: switch (_lead) {
                        final lead? => collagePickOf(lead),
                        null => null,
                      },
                      size: side,
                    ),
                  )
                : picture(context),
            portrait: artist == null
                ? null
                : HeroArtistPortrait(artist: artist, onTap: openArtist),
            subtitle: subtitle == null
                ? null
                : CollectionCredit(
                    subtitle,
                    onTap: artist == null ? null : openArtist,
                  ),
            meta: !loaded
                ? null
                : CollectionMeta(
                    [
                      if (page.year case final year?) '$year',
                      if (albums.isNotEmpty) albumCount(albums.length),
                      if (all.isNotEmpty) songCount(all.length),
                      if (length > Duration.zero) formatLongDuration(length),
                      ?page.note,
                    ],
                    qualities: !page.numbered
                        ? const {}
                        : collectionQualities(
                            all,
                            ref.watch(
                              keptOptionsProvider.select(
                                (options) => options.named(
                                  LibraryOptions.quality,
                                  QualityLabel.values,
                                ),
                              ),
                            ),
                          ),
                  ),
            actions: all.isEmpty
                ? null
                : CollectionPlayActions(
                    isCurrent: (ref) =>
                        ref.watch(currentTrackIdProvider.select(ids.contains)),
                    onPlay: () => playCollection(ref, all),
                    onShuffle: () => playCollection(ref, all, shuffled: true),
                    more: [
                      HeroRowButton(
                        icon: page.onAdd == null
                            ? Icons.playlist_add
                            : Icons.add,
                        label: page.onAdd == null
                            ? tr('Add to playlist')
                            : tr('Add songs'),
                        onPressed:
                            page.onAdd ??
                            () => showAddTracksToPlaylist(context, ref, all),
                      ),
                    ],
                  ),
            barActions: all.isEmpty && page.menu == null
                ? null
                : [
                    CollectionBar(
                      children: [
                        if (all.isNotEmpty)
                          CollectionBarButton(
                            icon: Icons.ios_share,
                            label: tr('Share'),
                            onPressed: (button) => sharePlaylist(
                              button,
                              name: page.title,
                              tracks: all,
                            ),
                          ),
                        CollectionBarButton(
                          icon: Icons.more_horiz,
                          label: page.menuTooltip ?? tr('Options'),
                          onPressed: menu,
                        ),
                      ],
                    ),
                  ],
            findHint: tr('Find in {widget}', {'widget': page.title}),
            onFind: (query) => setState(() => _query = query.toLowerCase()),
            slivers: [
              if (page.tracks.isLoading && !loaded)
                const SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.only(top: 12),
                    child: SongRowsSkeleton(count: 8),
                  ),
                )
              else
                ...librarySlivers(page.tracks, (_) {
                  if (all.isEmpty) return [page.empty];
                  if (tracks.isEmpty) {
                    return [
                      LibraryEmpty(
                        icon: CupertinoIcons.search,
                        title: tr('No matches'),
                        message: tr('No song here matches.'),
                      ),
                    ];
                  }
                  return [
                    if (albums.isNotEmpty) ...[
                      SliverToBoxAdapter(
                        child: CollectionSectionTitle(
                          tr('Albums'),
                          // A few are all in view already.
                          onShowAll: albums.length > 3 && !_selection.active
                              ? () => Navigator.of(context).push(
                                  SteadyPageRoute<void>(
                                    builder: (_) => _ArtistAlbumsPage(
                                      artist: page.title,
                                      albums: albums,
                                    ),
                                  ),
                                )
                              : null,
                        ),
                      ),
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: ArtistAlbumStrip(
                            enabled: !_selection.active,
                            albums: albums,
                          ),
                        ),
                      ),
                      SliverToBoxAdapter(
                        child: CollectionSectionTitle(tr('Songs')),
                      ),
                    ],
                    _materialSongs(tracks),
                    if (_query.isEmpty) ...?page.end?.call(all),
                  ];
                }),
            ],
          ),
        ),
      ),
    );
  }

  /// One list for the whole page, whose rows join to a run for each disc.
  Widget _materialSongs(List<Track> tracks) {
    final songs = LibrarySongs(
      ref,
      tracks,
      _selection,
      playlistId: widget.playlistId,
    );
    int discAt(int index) => tracks[index].discNumber ?? 1;
    final grouped =
        widget.numbered &&
        {for (final track in tracks) track.discNumber ?? 1}.length > 1;
    return SliverPadding(
      padding: EdgeInsets.only(top: grouped || _query.isNotEmpty ? 0 : 12),
      sliver: SliverList.builder(
        itemCount: tracks.length,
        itemBuilder: (context, index) {
          final first =
              index == 0 || grouped && discAt(index - 1) != discAt(index);
          final row = TrackCardSegment(
            first: first,
            last:
                index == tracks.length - 1 ||
                grouped && discAt(index + 1) != discAt(index),
            child: EntranceItem(
              index: index,
              child: LibrarySongRow(
                songs: songs,
                index: index,
                numbered: widget.numbered,
                albumArtist: widget.artist,
              ),
            ),
          );
          return !grouped || !first
              ? row
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [DiscSeparator(discAt(index)), row],
                );
        },
      ),
    );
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
            PinnedHeaderSliver(
              child: LibraryHeading(tr('Disc {disc}', {'disc': disc})),
            ),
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

/// The albums [tracks] are from, newest first.
List<TrackGroupSummary> _albumsOf(WidgetRef ref, List<Track> tracks) {
  final names = {for (final track in tracks) track.album};
  return AlbumSort.yearDown.apply([
    for (final album
        in ref.watch(trackGroupsProvider(TrackGroup.album)).value ??
            const <TrackGroupSummary>[])
      if (names.contains(album.name)) album,
  ]);
}

/// All the albums of an artist as covers, in the Material look.
class _ArtistAlbumsPage extends StatelessWidget {
  const _ArtistAlbumsPage({required this.artist, required this.albums});

  final String artist;
  final List<TrackGroupSummary> albums;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: CustomScrollView(
      slivers: [
        AppSliverHeader.page(title: artist),
        LibraryAlbumGrid(albums: albums),
        SliverToBoxAdapter(
          child: SizedBox(height: 32 + MediaQuery.paddingOf(context).bottom),
        ),
      ],
    ),
  );
}

/// The albums the songs of an artist are from, and the songs of theirs that
/// name none.
class _AlbumsOf extends ConsumerWidget {
  const _AlbumsOf({required this.tracks});

  final List<Track> tracks;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final albums = _albumsOf(ref, tracks);
    if (albums.isEmpty) {
      return LibraryEmpty(
        icon: CupertinoIcons.square_stack,
        title: tr('No albums'),
        message: tr(
          'None of these songs has an album tag. They are under Songs.',
        ),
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
        label: page.onAdd == null ? tr('Add to playlist') : tr('Add songs'),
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
                      label: tr('Shuffle'),
                      onPressed: onShuffle,
                    ),
                    CollectionPill(
                      icon: CupertinoIcons.play_fill,
                      label: tr('Play'),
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
          child: LookIcon(
            icon,
            size: 20,
            color: Theme.of(context).colorScheme.primary,
          ),
        ),
      ),
    ),
  );
}

LibraryEmpty get _gone => LibraryEmpty(
  icon: CupertinoIcons.music_note,
  title: tr('Nothing here any more'),
  message: tr('These songs are no longer in your library.'),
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
      cover: group == TrackGroup.artist
          ? ref.watch(artistPortraitProvider(name)).value?.uri ?? artPath
          : artPath,
      roundCover: group == TrackGroup.artist,
      standInCover: group == TrackGroup.genre || group == TrackGroup.folder,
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
                if (group == TrackGroup.artist)
                  ...artistPictureActions(button, ref, name),
                if (album && tracks.value!.any(ArtworkFinder.isFound))
                  libraryAction(
                    CupertinoIcons.clear_circled,
                    tr('Remove found cover'),
                    () => ref
                        .read(artworkFinderProvider.notifier)
                        .remove(tracks.value!),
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
    standInCover: true,
    subtitle: subtitle,
    note: tr('Made from your Library, updated daily'),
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
      title: tr('Favourites'),
      cover: cover,
      tracks: ref.watch(favoritesProvider),
      sortKey: 'favourites',
      sorts: [
        for (final sort in CollectionSort.values)
          if (sort != CollectionSort.custom) sort,
      ],
      empty: LibraryEmpty(
        icon: CupertinoIcons.heart,
        title: tr('No favourites yet'),
        message: tr('Tap the heart on a song you love to keep it here.'),
      ),
      menuTooltip: tr('Favourites options'),
      menu: (button) => [
        [
          homePinAction(button, ref, HomePin.favourites),
          libraryAction(CupertinoIcons.photo, tr('Change cover'), () async {
            final picked = await ref.read(coverStoreProvider).pick();
            if (picked != null) await setCover(picked);
          }),
          if (cover != null)
            libraryAction(
              CupertinoIcons.clear_circled,
              tr('Remove cover'),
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
        title: tr('No songs match yet'),
        message: tr('Songs show up here as soon as they fit the rules.'),
        action: PillButton(
          icon: CupertinoIcons.slider_horizontal_3,
          label: tr('Edit rules'),
          filled: true,
          onTap: () => openSmartPlaylistEditor(context, playlist: current),
        ),
      ),
      menuTooltip: tr('Playlist options'),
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
      SteadyPageRoute<void>(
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
        title: tr('This playlist is empty'),
        message: tr('Pick the songs that belong in it.'),
        action: PillButton(
          icon: CupertinoIcons.add,
          label: tr('Add songs'),
          filled: true,
          onTap: addSongs,
        ),
      ),
      menuTooltip: tr('Playlist options'),
      menu: (button) => [
        [
          libraryAction(CupertinoIcons.add, tr('Add songs'), addSongs),
          if ((tracks.value?.length ?? 0) > 1)
            libraryAction(
              CupertinoIcons.line_horizontal_3,
              tr('Edit order'),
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
