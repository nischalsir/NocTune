import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../app/providers.dart';
import '../../core/widgets/artwork.dart';
import '../../core/widgets/first_entrance.dart';
import '../../core/widgets/pill_button.dart';
import '../../data/models/playlist.dart';
import '../../data/repositories/library_repository.dart';
import '../../third_party/mornye/settings_rows.dart';
import '../../third_party/mornye/smart_playlist.dart';
import 'collection_actions.dart';
import 'collection_screen.dart';
import 'covers.dart';
import 'library_page.dart';
import 'library_selection.dart';
import 'library_tiles.dart';
import 'library_view.dart';
import 'playlist_dialogs.dart';
import 'playlist_import.dart';
import 'reorder_page.dart';
import 'smart_playlist_editor.dart';
import 'smart_playlists.dart';

enum _PlaylistStart { empty, folder, smart, file }

/// Asks how to start a new playlist, then opens it, ready for songs and a
/// cover.
Future<void> createPlaylist(BuildContext context, WidgetRef ref) async {
  final repository = ref.read(libraryRepositoryProvider);
  final navigator = Navigator.of(context);
  final folders = await repository.groups(TrackGroup.folder);
  if (!context.mounted) return;
  final start = await showSettingsChoices<_PlaylistStart>(
    context,
    title: 'New playlist',
    choices: [
      const (
        value: _PlaylistStart.empty,
        icon: CupertinoIcons.music_note_list,
        title: 'Empty playlist',
        subtitle: 'Name it, then pick its songs',
      ),
      if (folders.isNotEmpty)
        const (
          value: _PlaylistStart.folder,
          icon: CupertinoIcons.folder,
          title: 'From a folder',
          subtitle: 'Starts with every song in the folder',
        ),
      const (
        value: _PlaylistStart.smart,
        icon: CupertinoIcons.wand_stars,
        title: 'Smart playlist',
        subtitle: 'Songs that match your rules, kept up to date',
      ),
      const (
        value: _PlaylistStart.file,
        icon: CupertinoIcons.doc_text,
        title: 'From a playlist file',
        subtitle: 'M3U, M3U8 or CSV',
      ),
    ],
  );
  if (start == null || !context.mounted) return;
  if (start == _PlaylistStart.smart) {
    final saved = await openSmartPlaylistEditor(context);
    if (saved == null || !navigator.mounted) return;
    await navigator.push(
      MaterialPageRoute<void>(
        builder: (_) => SmartPlaylistScreen(playlist: saved),
      ),
    );
    return;
  }
  if (start == _PlaylistStart.file) {
    final made = await importPlaylistFile(context, ref);
    if (made == null || !navigator.mounted) return;
    await navigator.push(
      MaterialPageRoute<void>(builder: (_) => PlaylistScreen(playlist: made)),
    );
    return;
  }
  String? folder;
  if (start == _PlaylistStart.folder) {
    folder = await showSettingsChoices<String>(
      context,
      title: 'Choose a folder',
      choices: [
        for (final folder in folders)
          (
            value: folder.name,
            icon: CupertinoIcons.folder,
            title: p.basename(folder.name),
            subtitle: songCount(folder.trackCount),
          ),
      ],
    );
    if (folder == null || !context.mounted) return;
  }
  final name = await askPlaylistName(
    context,
    initialName: folder == null ? null : p.basename(folder),
    creating: true,
  );
  if (name == null) return;
  final id = await repository.createPlaylist(name);
  if (folder != null) {
    final tracks = await repository.groupTracks(TrackGroup.folder, folder);
    await repository.addTracksToPlaylist(id, [
      for (final track in tracks) track.id,
    ]);
  }
  final created = (await repository.playlists()).firstWhere(
    (playlist) => playlist.id == id,
  );
  if (!navigator.mounted) return;
  await navigator.push(
    MaterialPageRoute<void>(builder: (_) => PlaylistScreen(playlist: created)),
  );
}

/// A playlist as a row, which opens it.
class PlaylistRow extends ConsumerWidget {
  const PlaylistRow({
    super.key,
    required this.playlist,
    this.selected,
    this.onToggle,
    this.onSelect,
  });

  final Playlist playlist;

  /// Whether it is picked, while playlists are being selected, when a tap
  /// calls [onToggle] instead of opening it.
  final bool? selected;
  final VoidCallback? onToggle;

  /// Starts selecting with this one.
  final VoidCallback? onSelect;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void open() => Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PlaylistScreen(playlist: playlist),
      ),
    );
    return CollectionRow(
      cover: playlist.cover == null
          ? const CollectionIcon(CupertinoIcons.music_note_list)
          : Artwork(
              path: playlist.cover,
              size: CollectionRow.coverSize,
              radius: 8,
            ),
      title: playlist.name,
      subtitle: songCount(playlist.trackCount),
      divider: true,
      selected: selected,
      onTap: selected == null ? open : onToggle!,
      onMenu: (row) => showLibraryMenu(
        row,
        card: (
          artPath: playlist.cover,
          title: playlist.name,
          subtitle: 'Playlist',
          caption: songCount(playlist.trackCount),
        ),
        groups: [
          [
            libraryAction(CupertinoIcons.arrow_up_right_square, 'Open', open),
            if (onSelect case final onSelect?)
              libraryAction(
                CupertinoIcons.checkmark_circle,
                'Select',
                onSelect,
              ),
          ],
          if (playlist.trackCount > 0)
            ...collectionActions(
              row,
              ref,
              tracks: () => ref
                  .read(libraryRepositoryProvider)
                  .playlistTracks(playlist.id),
            ),
          [
            libraryAction(
              CupertinoIcons.add,
              'Add songs',
              () => addSongsTo(row, ref, playlist),
            ),
          ],
          ...playlistActions(row, ref, playlist),
        ],
      ),
    );
  }
}

/// A smart playlist as a row, which opens it.
class SmartPlaylistRow extends ConsumerWidget {
  const SmartPlaylistRow({super.key, required this.playlist});

  final SmartPlaylist playlist;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tracks = ref.watch(smartTracksProvider(playlist.rules)).value;
    final count = tracks == null ? null : songCount(tracks.length);
    void open() => Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SmartPlaylistScreen(playlist: playlist),
      ),
    );
    return CollectionRow(
      cover: const CollectionIcon(CupertinoIcons.wand_stars),
      title: playlist.name,
      subtitle: count ?? '',
      divider: true,
      onTap: open,
      onMenu: (row) => showLibraryMenu(
        row,
        card: (
          artPath: null,
          title: playlist.name,
          subtitle: 'Smart playlist',
          caption: count ?? '',
        ),
        groups: [
          [libraryAction(CupertinoIcons.arrow_up_right_square, 'Open', open)],
          if (tracks != null && tracks.isNotEmpty)
            ...collectionActions(row, ref, tracks: () async => tracks),
          ...smartPlaylistActions(row, ref, playlist),
        ],
      ),
    );
  }
}

/// The listener's playlists, with a way to start another.
class PlaylistsPage extends ConsumerStatefulWidget {
  const PlaylistsPage({super.key});

  @override
  ConsumerState<PlaylistsPage> createState() => _PlaylistsPageState();
}

class _PlaylistsPageState extends ConsumerState<PlaylistsPage> {
  final _selection = LibrarySelection();
  String _query = '';

  @override
  void dispose() {
    _selection.dispose();
    super.dispose();
  }

  void _setOrder(List<int> order) => ref
      .read(libraryViewProvider.notifier)
      .change(
        (view) => view.copyWith(
          playlistOrder: order,
          playlistSort: PlaylistSort.custom,
        ),
      );

  Future<void> _menu(BuildContext button, List<Playlist> playlists) {
    final view = ref.read(libraryViewProvider);
    final sort = view.playlistSort;
    return showLibraryMenu(
      button,
      groups: [
        [
          libraryAction(
            CupertinoIcons.checkmark_circle,
            'Select',
            () => _selection.start(),
          ),
        ],
        [
          libraryAction(
            CupertinoIcons.arrow_up_arrow_down,
            'Sort by',
            detail: sort.label,
            () async {
              final chosen = await showSettingsChoices<PlaylistSort>(
                button,
                title: 'Sort playlists',
                selected: sort,
                choices: [
                  for (final sort in PlaylistSort.values)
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
                  .change((view) => view.copyWith(playlistSort: chosen));
            },
          ),
          libraryAction(
            CupertinoIcons.line_horizontal_3,
            'Edit order',
            () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => ReorderPage(
                  items: [
                    for (final playlist in PlaylistSort.custom.apply(
                      playlists,
                      view.playlistOrder,
                    ))
                      (
                        id: playlist.id,
                        artPath: playlist.cover,
                        title: playlist.name,
                        subtitle: songCount(playlist.trackCount),
                      ),
                  ],
                  onSave: (order) async => _setOrder(order),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final value = ref.watch(sortedPlaylistsProvider);
    final all = value.value ?? const <Playlist>[];
    final playlists = [
      for (final playlist in all)
        if (playlist.name.toLowerCase().contains(_query)) playlist,
    ];
    final allSmart = ref.watch(smartPlaylistsProvider);
    final smart = [
      for (final playlist in allSmart)
        if (playlist.name.toLowerCase().contains(_query)) playlist,
    ];
    final none = all.isEmpty && allSmart.isEmpty;
    return SelectionHost(
      selection: _selection,
      all: [for (final playlist in playlists) playlist.id],
      hint: 'Tap playlists to select',
      actions: (ids) {
        final chosen = [
          for (final playlist in playlists)
            if (ids.contains(playlist.id)) playlist,
        ];
        final repository = ref.read(libraryRepositoryProvider);
        Future<void> play({required bool shuffled}) async {
          _selection.stop();
          final tracks = [
            for (final playlist in chosen)
              ...await repository.playlistTracks(playlist.id),
          ];
          if (mounted) await playCollection(ref, tracks, shuffled: shuffled);
        }

        return [
          (
            icon: CupertinoIcons.play_fill,
            label: 'Play',
            destructive: false,
            onPressed: () => play(shuffled: false),
          ),
          (
            icon: CupertinoIcons.shuffle,
            label: 'Shuffle',
            destructive: false,
            onPressed: () => play(shuffled: true),
          ),
          (
            icon: CupertinoIcons.delete,
            label: chosen.length == 1 ? 'Delete playlist' : 'Delete playlists',
            destructive: true,
            onPressed: () async {
              if (!await confirmPlaylistDeletion(context, [
                for (final playlist in chosen) playlist.name,
              ])) {
                return;
              }
              final covers = ref.read(coverStoreProvider);
              _selection.stop();
              for (final playlist in chosen) {
                await repository.deletePlaylist(playlist.id);
                await covers.discard(playlist.coverPath);
              }
            },
          ),
        ];
      },
      child: EntranceScope(
        id: 'library-playlists',
        child: LibraryPage(
          title: 'Playlists',
          searchHint: none ? null : 'Search playlists',
          onSearch: (query) => setState(() => _query = query.toLowerCase()),
          actions: [
            if (!none)
              (
                icon: CupertinoIcons.add,
                label: 'New playlist',
                onPressed: (_) => createPlaylist(context, ref),
              ),
            if (all.isNotEmpty)
              (
                icon: CupertinoIcons.ellipsis,
                label: 'Playlists options',
                onPressed: (button) => _menu(button, all),
              ),
          ],
          slivers: (context) => librarySlivers(
            value,
            (all) => [
              if (none)
                LibraryEmpty(
                  icon: CupertinoIcons.music_note_list,
                  title: 'No playlists yet',
                  message:
                      'Make an album of your own: name it, pick its songs '
                      'and give it a cover.',
                  action: PillButton(
                    icon: CupertinoIcons.add,
                    label: 'New playlist',
                    filled: true,
                    onTap: () => createPlaylist(this.context, ref),
                  ),
                )
              else if (playlists.isEmpty && smart.isEmpty)
                const LibraryEmpty(
                  icon: CupertinoIcons.search,
                  title: 'No matches',
                  message: 'No playlist has that in its name.',
                )
              else ...[
                ListenableBuilder(
                  listenable: _selection,
                  builder: (context, _) => SliverList.builder(
                    itemCount: playlists.length,
                    itemBuilder: (_, index) {
                      final playlist = playlists[index];
                      return EntranceItem(
                        index: index,
                        child: PlaylistRow(
                          playlist: playlist,
                          selected: _selection.active
                              ? _selection.ids.contains(playlist.id)
                              : null,
                          onToggle: () => _selection.toggle(playlist.id),
                          onSelect: () => _selection.start(playlist.id),
                        ),
                      );
                    },
                  ),
                ),
                if (smart.isNotEmpty) ...[
                  const SliverToBoxAdapter(
                    child: LibraryHeading('Smart playlists'),
                  ),
                  SliverList.list(
                    children: [
                      for (final playlist in smart)
                        SmartPlaylistRow(playlist: playlist),
                    ],
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}
