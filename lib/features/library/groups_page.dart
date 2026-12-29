import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../app/providers.dart';
import '../../core/widgets/artwork.dart';
import '../../core/widgets/first_entrance.dart';
import '../../data/models/playlist.dart';
import '../../data/repositories/library_repository.dart';
import '../../third_party/mornye/settings_rows.dart';
import '../../third_party/mornye/zoom_route.dart';
import 'collection_actions.dart';
import 'collection_screen.dart';
import 'library_page.dart';
import 'library_tiles.dart';
import 'library_view.dart';
import 'song_filter.dart';

/// What a group is shown as: a folder is known by its whole path but named
/// by the last part of it.
String groupTitle(TrackGroup group, String name) =>
    group == TrackGroup.folder ? p.basename(name) : name;

/// An album as its cover, which its page grows out of.
class AlbumTile extends ConsumerWidget {
  const AlbumTile({super.key, required this.album, required this.size});

  final TrackGroupSummary album;
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void open(BuildContext tile) => pushFromCard<void>(
      tile,
      cardRadius: CoverTile.radius,
      builder: (_) => GroupScreen(
        group: TrackGroup.album,
        name: album.name,
        artPath: album.artPath,
      ),
    );
    return CoverTile(
      artPath: album.artPath,
      title: album.name,
      subtitle: album.artist ?? '',
      size: size,
      onTap: open,
      onMenu: (tile) => showGroupMenu(
        tile,
        ref,
        group: TrackGroup.album,
        summary: album,
        title: album.name,
        onOpen: () => open(tile),
      ),
    );
  }
}

/// An artist, genre or folder as a row.
class GroupRow extends ConsumerWidget {
  const GroupRow({super.key, required this.group, required this.summary});

  final TrackGroup group;
  final TrackGroupSummary summary;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final title = groupTitle(group, summary.name);
    void open() => Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => GroupScreen(
          group: group,
          name: summary.name,
          artPath: summary.artPath,
        ),
      ),
    );
    return CollectionRow(
      cover: Artwork(
        path: summary.artPath,
        size: CollectionRow.coverSize,
        radius: group == TrackGroup.artist ? CollectionRow.coverSize / 2 : 8,
      ),
      title: title,
      subtitle: songCount(summary.trackCount),
      divider: true,
      onTap: open,
      onMenu: (row) => showGroupMenu(
        row,
        ref,
        group: group,
        summary: summary,
        title: title,
        onOpen: open,
      ),
    );
  }
}

/// Every album, as covers.
class AlbumsPage extends ConsumerStatefulWidget {
  const AlbumsPage({super.key});

  @override
  ConsumerState<AlbumsPage> createState() => _AlbumsPageState();
}

class _AlbumsPageState extends ConsumerState<AlbumsPage> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final (sort, filters) = ref.watch(
      libraryViewProvider.select((view) => (view.albumSort, view.filter.count)),
    );
    return LibraryPage(
      title: 'Albums',
      searchHint: 'Search albums',
      onSearch: (query) => setState(() => _query = query.toLowerCase()),
      slivers: (context) =>
          librarySlivers(ref.watch(filteredAlbumsProvider), (all) {
            final albums = [
              for (final album in all)
                if (album.name.toLowerCase().contains(_query) ||
                    (album.artist?.toLowerCase().contains(_query) ?? false))
                  album,
            ];
            return [
              if (all.isNotEmpty || filters > 0)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: LibraryListBar(
                      count:
                          '${albums.length} '
                          '${albums.length == 1 ? 'album' : 'albums'}',
                      sort: sort.label,
                      onSort: () async {
                        final chosen = await showSettingsChoices<AlbumSort>(
                          context,
                          title: 'Sort albums',
                          selected: sort,
                          choices: [
                            for (final sort in AlbumSort.values)
                              (
                                value: sort,
                                icon: sort.icon,
                                title: sort.label,
                                subtitle: null,
                              ),
                          ],
                        );
                        if (chosen == null) return;
                        ref
                            .read(libraryViewProvider.notifier)
                            .change((view) => view.copyWith(albumSort: chosen));
                      },
                    ),
                  ),
                ),
              if (albums.isEmpty)
                LibraryEmpty(
                  icon: CupertinoIcons.square_stack,
                  title: all.isEmpty && filters == 0
                      ? 'Nothing to show'
                      : 'No matches',
                  message: all.isEmpty && filters == 0
                      ? 'None of your songs has an album tag.'
                      : 'No album in your library matches.',
                )
              else
                CoverGrid(
                  itemCount: albums.length,
                  itemBuilder: (_, index, width) =>
                      AlbumTile(album: albums[index], size: width),
                ),
            ];
          }),
    );
  }
}

/// Every artist, genre or folder, by name.
class GroupsPage extends ConsumerStatefulWidget {
  const GroupsPage({super.key, required this.section, required this.group});

  final LibrarySection section;
  final TrackGroup group;

  @override
  ConsumerState<GroupsPage> createState() => _GroupsPageState();
}

class _GroupsPageState extends ConsumerState<GroupsPage> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final group = widget.group;
    final title = widget.section.label;
    final value = ref.watch(trackGroupsProvider(group));
    final groups = [
      for (final summary in value.value ?? const <TrackGroupSummary>[])
        if (groupTitle(group, summary.name).toLowerCase().contains(_query))
          summary,
    ];
    return EntranceScope(
      id: 'library-${widget.section.name}',
      child: LibraryPage(
        title: title,
        searchHint: 'Search ${title.toLowerCase()}',
        onSearch: (query) => setState(() => _query = query.toLowerCase()),
        labelAt: groups.isEmpty
            ? null
            : (fraction) => sectionLetter(
                groupTitle(
                  group,
                  groups[(fraction * (groups.length - 1)).round()].name,
                ),
              ),
        slivers: (context) => librarySlivers(
          value,
          (all) => [
            if (groups.isEmpty)
              LibraryEmpty(
                icon: widget.section.icon,
                title: all.isEmpty ? 'Nothing to show' : 'No matches',
                message: all.isNotEmpty
                    ? 'Nothing in your library matches.'
                    : switch (group) {
                        TrackGroup.genre =>
                          'None of your songs has a genre '
                              'tag.',
                        TrackGroup.album =>
                          'None of your songs has an album '
                              'tag.',
                        TrackGroup.artist =>
                          'None of your songs has an '
                              'artist tag.',
                        TrackGroup.folder =>
                          'Add music to browse it by '
                              'folder.',
                      },
              )
            else
              SliverList.builder(
                itemCount: groups.length,
                itemBuilder: (_, index) => EntranceItem(
                  index: index,
                  child: GroupRow(group: group, summary: groups[index]),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
