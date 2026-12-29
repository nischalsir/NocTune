// The first page of the library, as Mornye's glass style draws it
// (lib/screens/mornye_library_screen.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune's sections,
// library and player.

import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/theme/mornye_text_theme.dart';
import '../../core/theme/noc_palette.dart';
import '../../core/widgets/noc_backdrop.dart';
import '../../core/widgets/status_bar_shade.dart';
import '../../data/models/playlist.dart';
import '../../data/models/track.dart';
import '../../data/repositories/library_repository.dart';
import '../../third_party/mornye/library_rows.dart';
import '../../third_party/mornye/motion.dart';
import '../../third_party/mornye/rewind/rewind_card.dart';
import '../../third_party/mornye/settings_rows.dart';
import '../extensions/extension_controller.dart';
import '../extensions/extension_downloads_screen.dart';
import '../extensions/extension_models.dart';
import '../home/home_shelves.dart' show homeInset;
import '../profile/profile_avatar.dart';
import '../settings/settings_controller.dart';
import 'collection_screen.dart';
import 'groups_page.dart';
import 'library_page.dart';
import 'library_selection.dart';
import 'library_tiles.dart';
import 'library_view.dart';
import 'playlists_page.dart';
import 'scan/add_music_actions.dart';
import 'scan/scan_banner.dart';
import 'scan/scan_controller.dart';
import 'smart_playlists.dart';
import 'song_rows.dart';
import 'songs_page.dart';
import 'wishlist.dart';

/// The library: its sections as rows, which the listener can hide and put in
/// their own order, over the albums added last. The search looks through all
/// of it. The profile picture at the top opens Settings.
class LibraryScreen extends ConsumerStatefulWidget {
  const LibraryScreen({super.key, required this.onOpenSettings});

  final VoidCallback onOpenSettings;

  @override
  ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends ConsumerState<LibraryScreen>
    with SingleTickerProviderStateMixin {
  /// How many albums are shown under the sections.
  static const _recentAlbums = 40;

  late final _edit = AnimationController(
    vsync: this,
    duration: MornyeMotion.glassMorph.duration,
  )..addStatusListener((_) => setState(() {}));
  late final _swap = CurvedAnimation(
    parent: _edit,
    curve: MornyeMotion.glassMorph.curve,
    reverseCurve: MornyeMotion.glassMorph.curve.flipped,
  );
  bool _editing = false;

  final _scroll = ScrollController();
  final _field = TextEditingController();
  final _focus = FocusNode();
  final _selection = LibrarySelection();
  Timer? _debounce;
  bool _searching = false;
  String _query = '';

  @override
  void dispose() {
    _debounce?.cancel();
    _swap.dispose();
    _edit.dispose();
    _scroll.dispose();
    _field.dispose();
    _focus.dispose();
    _selection.dispose();
    super.dispose();
  }

  void _setEditing(bool editing) {
    if (editing) _closeSearch();
    setState(() => _editing = editing);
    if (MediaQuery.disableAnimationsOf(context)) {
      _edit.value = editing ? 1 : 0;
    } else {
      editing ? _edit.forward() : _edit.reverse();
    }
  }

  void _toggleSearch() {
    if (_searching) return _closeSearch();
    setState(() => _searching = true);
    if (_scroll.hasClients) _scroll.jumpTo(0);
    _focus.requestFocus();
  }

  void _closeSearch() {
    _debounce?.cancel();
    _field.clear();
    setState(() {
      _searching = false;
      _query = '';
    });
  }

  void _searchChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () {
      if (mounted) setState(() => _query = value.trim());
    });
  }

  void _moveSection(List<LibrarySection> listed, int from, int to) {
    final moved = [...listed];
    moved.insert(to, moved.removeAt(from));
    ref
        .read(libraryViewProvider.notifier)
        .change(
          (view) => view.copyWith(
            order: [
              ...moved,
              // One this device doesn't offer keeps to the end.
              for (final section in view.order)
                if (!moved.contains(section)) section,
            ],
          ),
        );
  }

  /// Shows or hides [section]; the last one shown stays.
  void _toggleSection(List<LibrarySection> listed, LibrarySection section) =>
      ref.read(libraryViewProvider.notifier).change((view) {
        final hidden = {...view.hidden};
        if (!hidden.remove(section)) hidden.add(section);
        return listed.every(hidden.contains)
            ? view
            : view.copyWith(hidden: hidden);
      });

  void _open(LibrarySection section) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => switch (section) {
        LibrarySection.playlists => const PlaylistsPage(),
        LibrarySection.favourites => const FavouritesScreen(),
        LibrarySection.artists => GroupsPage(
          section: section,
          group: TrackGroup.artist,
        ),
        LibrarySection.albums => const AlbumsPage(),
        LibrarySection.tracks => const SongsPage(),
        LibrarySection.genres => GroupsPage(
          section: section,
          group: TrackGroup.genre,
        ),
        LibrarySection.folders => GroupsPage(
          section: section,
          group: TrackGroup.folder,
        ),
        LibrarySection.wishlist => const WishlistPage(),
        LibrarySection.downloads => const ExtensionDownloadsScreen(),
      },
    ),
  );

  @override
  Widget build(BuildContext context) {
    final found = _query.isEmpty
        ? const <Track>[]
        : ref.watch(searchResultsProvider(_query)).value ?? const <Track>[];
    return SongSelectionHost(
      selection: _selection,
      tracks: found,
      // Back closes an open search, or ends the editing, before it leaves
      // the library.
      child: PopScope(
        canPop: !_searching && !_editing,
        onPopInvokedWithResult: (didPop, _) {
          if (didPop || _selection.active) return;
          _editing ? _setEditing(false) : _closeSearch();
        },
        child: NocBackdrop(
          child: MornyeType(child: Builder(builder: _page)),
        ),
      ),
    );
  }

  Widget _page(BuildContext context) {
    final inset = MediaQuery.paddingOf(context);
    return Stack(
      children: [
        CustomScrollView(
          controller: _scroll,
          slivers: [
            SliverToBoxAdapter(child: _titleRow(context, inset.top)),
            if (_searching)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    homeInset,
                    0,
                    homeInset,
                    12,
                  ),
                  child: SettingsSearchField(
                    controller: _field,
                    focusNode: _focus,
                    hint: 'Search songs, artists, albums…',
                    onChanged: _searchChanged,
                  ),
                ),
              ),
            const SliverToBoxAdapter(
              child: Padding(
                // The banner brings 16 of its own.
                padding: EdgeInsets.symmetric(horizontal: homeInset - 16),
                child: ScanBanner(),
              ),
            ),
            if (_query.isNotEmpty)
              _LibraryResults(query: _query, selection: _selection)
            else ...[
              ..._sections(context),
              if (!_editing &&
                  ref.watch(settingsProvider.select((s) => s.recordListening)))
                const SliverToBoxAdapter(
                  child: ListeningRewindBanner(
                    margin: EdgeInsets.fromLTRB(20, 0, 20, 16),
                  ),
                ),
              ..._recentlyAdded(context),
            ],
            SliverToBoxAdapter(child: SizedBox(height: inset.bottom + 24)),
          ],
        ),
        const StatusBarShade(),
      ],
    );
  }

  Widget _titleRow(BuildContext context, double top) => Padding(
    // The picture has 6 of its own around it.
    padding: EdgeInsets.fromLTRB(homeInset, top + 6, homeInset - 6, 16),
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                'Library',
                key: const ValueKey('library-title'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.headlineMedium
                    ?.copyWith(letterSpacing: -0.7),
              ),
            ),
          ),
          MornyeLibraryHeaderControls(
            swap: _swap,
            editing: _editing,
            onSearch: _toggleSearch,
            onEdit: () => _setEditing(true),
            onDone: () => _setEditing(false),
            profile: HomeProfileButton(onTap: widget.onOpenSettings),
          ),
        ],
      ),
    ),
  );

  /// The library's sections, every one of them while editing, then the ways
  /// to add music, which editing sets aside.
  List<Widget> _sections(BuildContext context) {
    final (order, hidden) = ref.watch(
      libraryViewProvider.select((view) => (view.order, view.hidden)),
    );
    // Downloads need the extensions, which only Android runs.
    final downloads = ref.watch(extensionChannelProvider).isSupported;
    final offered = [
      for (final section in order)
        if (downloads || section != LibrarySection.downloads) section,
    ];
    final sections = [
      for (final section in offered)
        if (!_edit.isDismissed || !hidden.contains(section)) section,
    ];
    final scanning = ref.watch(scanControllerProvider) is ScanRunning;
    final scan = ref.read(scanControllerProvider.notifier);
    const padding = EdgeInsets.symmetric(
      horizontal: homeInset - MornyeLibrarySectionRow.padding,
    );
    Widget action(IconData icon, String label, VoidCallback run) =>
        MornyeLibrarySectionRow(
          icon: icon,
          label: label,
          edit: _swap,
          editing: _editing,
          editable: false,
          onOpen: scanning || _editing ? null : run,
        );

    return [
      SliverPadding(
        padding: padding,
        sliver: SliverReorderableList(
          itemCount: sections.length,
          onReorderStart: (_) => HapticFeedback.selectionClick(),
          onReorderItem: (from, to) => _moveSection(offered, from, to),
          proxyDecorator: (child, _, _) => Material(
            color: context.noc.glassSolid,
            borderRadius: BorderRadius.circular(12),
            child: child,
          ),
          itemBuilder: (context, index) {
            final section = sections[index];
            Widget row({int badge = 0}) => MornyeLibrarySectionRow(
              index: index,
              icon: section.icon,
              label: section.label,
              edit: _swap,
              editing: _editing,
              checked: !hidden.contains(section),
              badge: badge,
              onOpen: () => _open(section),
              onToggle: () => _toggleSection(offered, section),
              onMoveUp: index > 0
                  ? () => _moveSection(offered, index, index - 1)
                  : null,
              onMoveDown: index < sections.length - 1
                  ? () => _moveSection(offered, index, index + 1)
                  : null,
            );
            if (section != LibrarySection.downloads) {
              return KeyedSubtree(key: ValueKey(section), child: row());
            }
            return Consumer(
              key: ValueKey(section),
              builder: (context, ref, _) => row(
                badge: ref.watch(
                  extensionControllerProvider.select(
                    (state) => state.downloadQueue
                        .where(
                          (item) =>
                              item.status != ExtensionDownloadStatus.completed,
                        )
                        .length,
                  ),
                ),
              ),
            );
          },
        ),
      ),
      SliverPadding(
        padding: padding.copyWith(bottom: 20),
        sliver: SliverList.list(
          children: [
            // An app on iOS sees only its own folder, so there is nothing to
            // scan there.
            if (Theme.of(context).platform == TargetPlatform.android)
              action(
                CupertinoIcons.arrow_clockwise,
                'Scan for music',
                scan.scan,
              ),
            action(CupertinoIcons.doc, 'Import files', scan.importFiles),
          ],
        ),
      ),
    ];
  }

  List<Widget> _recentlyAdded(BuildContext context) {
    final tracks = ref.watch(allTracksProvider).value;
    if (tracks != null && tracks.isEmpty) {
      return const [
        LibraryEmpty(
          icon: CupertinoIcons.music_note,
          title: 'No music yet',
          message: 'Add music to see your library here.',
          action: AddMusicActions(),
        ),
      ];
    }
    final albums = AlbumSort.added
        .apply(
          ref.watch(trackGroupsProvider(TrackGroup.album)).value ??
              const <TrackGroupSummary>[],
        )
        .take(_recentAlbums)
        .toList();
    if (albums.isEmpty) return const [];
    return [
      const SliverToBoxAdapter(child: _Heading('Recently Added')),
      CoverGrid(
        itemCount: albums.length,
        itemBuilder: (_, index, width) =>
            AlbumTile(album: albums[index], size: width),
      ),
    ];
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.label);

  final String label;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(homeInset, 8, homeInset, 16),
    child: Semantics(
      header: true,
      child: Text(
        label,
        style: Theme.of(context).textTheme.headlineSmall
            ?.copyWith(fontWeight: FontWeight.w700),
      ),
    ),
  );
}

/// What the library holds that matches [query]: playlists, artists, albums,
/// genres and songs.
class _LibraryResults extends ConsumerWidget {
  const _LibraryResults({required this.query, required this.selection});

  final String query;
  final LibrarySelection selection;

  /// Most of one kind shown before the songs, which are all listed.
  static const _limit = 6;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final wanted = query.toLowerCase();
    List<TrackGroupSummary> groups(TrackGroup group) =>
        (ref.watch(trackGroupsProvider(group)).value ??
                const <TrackGroupSummary>[])
            .where((summary) => summary.name.toLowerCase().contains(wanted))
            .take(_limit)
            .toList();
    final playlists =
        (ref.watch(sortedPlaylistsProvider).value ?? const <Playlist>[])
            .where((playlist) => playlist.name.toLowerCase().contains(wanted))
            .take(_limit)
            .toList();
    final smart = ref
        .watch(smartPlaylistsProvider)
        .where((playlist) => playlist.name.toLowerCase().contains(wanted))
        .take(_limit)
        .toList();
    final artists = groups(TrackGroup.artist);
    final albums = groups(TrackGroup.album);
    final genres = groups(TrackGroup.genre);
    final songs = ref.watch(searchResultsProvider(query));
    if (songs.hasValue &&
        [
          songs.requireValue,
          playlists,
          smart,
          artists,
          albums,
          genres,
        ].every((found) => found.isEmpty)) {
      return LibraryEmpty(
        icon: CupertinoIcons.search,
        title: 'No matches',
        message: 'Nothing in your library matches "$query".',
      );
    }
    Widget heading(LibrarySection section) => SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.only(top: 12),
        child: _Heading(section.label),
      ),
    );
    return SliverMainAxisGroup(
      slivers: [
        if (playlists.isNotEmpty || smart.isNotEmpty) ...[
          heading(LibrarySection.playlists),
          SliverList.list(
            children: [
              for (final playlist in playlists) PlaylistRow(playlist: playlist),
              for (final playlist in smart)
                SmartPlaylistRow(playlist: playlist),
            ],
          ),
        ],
        for (final (section, group, found) in [
          (LibrarySection.artists, TrackGroup.artist, artists),
          (LibrarySection.genres, TrackGroup.genre, genres),
        ])
          if (found.isNotEmpty) ...[
            heading(section),
            SliverList.list(
              children: [
                for (final summary in found)
                  GroupRow(group: group, summary: summary),
              ],
            ),
          ],
        if (albums.isNotEmpty) ...[
          heading(LibrarySection.albums),
          CoverGrid(
            itemCount: albums.length,
            itemBuilder: (_, index, width) =>
                AlbumTile(album: albums[index], size: width),
          ),
        ],
        if (songs.value?.isNotEmpty ?? false) ...[
          heading(LibrarySection.tracks),
          SongRows(
            tracks: songs.requireValue,
            selection: selection,
            playButtons: true,
          ),
        ],
      ],
    );
  }
}
