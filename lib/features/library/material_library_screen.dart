// The Library in the Material look, from Mornye
// (lib/screens/queue_tab.dart, queue_tab_covers.dart, queue_tab_widgets.dart
// and queue_tab_sections.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune's sections,
// library and player.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/kept_options.dart';
import '../../core/tr.dart';
import '../../core/widgets/empty_state.dart';
import '../../core/widgets/pill_button.dart';
import '../../data/models/playlist.dart';
import '../../data/models/track.dart';
import '../../data/repositories/library_repository.dart';
import '../../third_party/mornye/material/app_icon_button.dart';
import '../../third_party/mornye/material/app_search_field.dart';
import '../../third_party/mornye/material/app_sliver_header.dart';
import '../../third_party/mornye/material/choice_group.dart';
import '../../third_party/mornye/material/cover_columns.dart';
import '../../third_party/mornye/material/cover_restack.dart';
import '../../third_party/mornye/material/expressive_pressable.dart';
import '../../third_party/mornye/material/fold_away.dart';
import '../../third_party/mornye/material/genre_card.dart';
import '../../third_party/mornye/material/library_fast_scroller.dart';
import '../../third_party/mornye/material/library_pill.dart';
import '../../third_party/mornye/material/library_pocket.dart';
import '../../third_party/mornye/material/loaded_sliver_fade_in.dart';
import '../../third_party/mornye/material/loading_shape.dart';
import '../../third_party/mornye/material/holiday_snow.dart';
import '../../third_party/mornye/material/look_icon.dart';
import '../../third_party/mornye/material/material_layer.dart';
import '../../third_party/mornye/material/opens_at.dart';
import '../../third_party/mornye/material/pinned_section_sliver_list.dart';
import '../../third_party/mornye/material/rolling_count_text.dart';
import '../../third_party/mornye/material/search_tools_row.dart';
import '../../third_party/mornye/material/shared_axis_page_switch.dart';
import '../../third_party/mornye/material/steady_page_route.dart';
import '../../third_party/mornye/material/step_swap.dart';
import '../../third_party/mornye/material/tool_button_group.dart';
import '../../third_party/mornye/material/track_card.dart';
import '../../third_party/mornye/material/two_finger_pinch_listener.dart';
import '../../third_party/mornye/queue_swipe.dart';
import '../../third_party/mornye/rewind/rewind_card.dart';
import '../../third_party/mornye/smart_playlist.dart';
import '../../third_party/mornye/zoom_route.dart';
import '../../third_party/spotiflac/animated_badge.dart';
import '../extensions/extension_controller.dart';
import '../extensions/extension_downloads_screen.dart';
import '../extensions/extension_models.dart';
import '../profile/profile_avatar.dart';
import '../settings/settings_controller.dart';
import 'collection_actions.dart';
import 'collection_screen.dart';
import 'groups_page.dart';
import 'library_matches.dart';
import 'library_options.dart';
import 'library_sections_page.dart';
import 'library_selection.dart';
import 'library_view.dart';
import 'material_library_cells.dart';
import 'playlists_page.dart';
import 'scan/add_music_actions.dart';
import 'scan/scan_banner.dart';
import 'scan/scan_controller.dart';
import 'smart_playlists.dart';
import 'song_filter.dart';
import 'songs_page.dart';
import 'wishlist.dart';

/// The Library in the Material look: its sections as pages side by side under
/// one large title, with a row of pills to pick them by. Two fingers make the
/// covers of a page larger and smaller.
class MaterialLibraryScreen extends ConsumerStatefulWidget {
  const MaterialLibraryScreen({super.key, required this.onOpenSettings});

  final VoidCallback onOpenSettings;

  @override
  ConsumerState<MaterialLibraryScreen> createState() =>
      _MaterialLibraryScreenState();
}

class _MaterialLibraryScreenState extends ConsumerState<MaterialLibraryScreen> {
  /// The sections that are pages, in the order the Library ships.
  static const _shipped = [
    LibrarySection.tracks,
    LibrarySection.albums,
    LibrarySection.artists,
    LibrarySection.genres,
    LibrarySection.playlists,
    LibrarySection.folders,
  ];

  final _nested = GlobalKey<NestedScrollViewState>();
  final _restack = GlobalKey<CoverRestackState>();
  final _scroll = ScrollController();
  final _songs = LibrarySelection();
  final _playlists = LibrarySelection();

  late List<LibrarySection> _pages;
  late LibrarySection _page;
  late PageController _pager;

  final _field = TextEditingController();
  final _focus = FocusNode();
  Timer? _debounce;
  bool _searching = false;
  String _query = '';

  double _pinchBase = 1;
  Offset? _pinchAt;

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onSearchFocus);
    _pages = _pagesOf(ref.read(libraryViewProvider));
    final options = ref.read(keptOptionsProvider);
    var start = options.of(LibraryOptions.startSection);
    if (start == LibraryOptions.lastUsed) {
      start = options.of(LibraryOptions.lastSection);
    }
    final section = LibrarySection.values.asNameMap()[start];
    _page = _pages.contains(section)
        ? section!
        // These two are collections among the playlists.
        : (section == LibrarySection.favourites ||
                  section == LibrarySection.wishlist) &&
              _pages.contains(LibrarySection.playlists)
        ? LibrarySection.playlists
        : _pages.first;
    _pager = PageController(initialPage: _pages.indexOf(_page));
    if (section == null || section == _page) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      switch (section) {
        case LibrarySection.favourites:
          _push(const FavouritesScreen());
        case LibrarySection.wishlist:
          _push(const WishlistPage());
        case LibrarySection.downloads:
          _push(const ExtensionDownloadsScreen());
        case _:
      }
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _focus.dispose();
    _field.dispose();
    _pager.dispose();
    _scroll.dispose();
    _songs.dispose();
    _playlists.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------------ Pages

  /// The pages [view] shows: in the listener's order, or as shipped here
  /// until they changed it.
  static List<LibrarySection> _pagesOf(LibraryView view) {
    final order = listEquals(view.order, LibrarySection.values)
        ? _shipped
        : [
            for (final section in view.order)
              if (_shipped.contains(section)) section,
          ];
    final shown = [
      for (final section in order)
        if (!view.hidden.contains(section)) section,
    ];
    return shown.isEmpty ? const [LibrarySection.tracks] : shown;
  }

  /// Takes on a new set of pages, staying on the open one if it is there.
  void _setPages(List<LibrarySection> pages) {
    final old = _pager;
    setState(() {
      _pages = pages;
      if (!pages.contains(_page)) _page = pages.first;
      _pager = PageController(initialPage: pages.indexOf(_page));
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
  }

  void _push(Widget page) =>
      Navigator.of(context).push(SteadyPageRoute<void>(builder: (_) => page));

  void _pick(int index) {
    if (_pages[index] == _page) return;
    _stopSelecting();
    HapticFeedback.selectionClick();
    final pager = _pager;
    void show() {
      if (pager.hasClients) pager.jumpToPage(index);
    }

    // Folders have no covers for the pile to wait for.
    _pages[index] == LibrarySection.folders
        ? _restackCovers(show, patience: Duration.zero)
        : _restackCovers(show);
  }

  void _pageChanged(int index) {
    final section = _pages[index];
    if (section == _page) return;
    if (_pager.hasClients &&
        _pager.position.userScrollDirection != ScrollDirection.idle) {
      HapticFeedback.selectionClick();
    }
    _stopSelecting();
    setState(() => _page = section);
    ref
        .read(keptOptionsProvider.notifier)
        .set(LibraryOptions.lastSection, section.name);
  }

  void _stopSelecting() {
    _songs.stop();
    _playlists.stop();
  }

  // ----------------------------------------------------------------- Covers

  /// Runs [change], and moves the covers on the page to where they are after
  /// it.
  void _restackCovers(
    VoidCallback change, {
    bool leave = true,
    bool expectsChange = false,
    Duration patience = const Duration(milliseconds: 260),
    VoidCallback? laidOut,
  }) {
    final restack = _restack.currentState;
    if (restack == null) return change();
    restack.run(
      change,
      leave: leave,
      expectsChange: expectsChange,
      patience: patience,
      laidOut: laidOut,
    );
  }

  /// The kept size of the covers on [section], or null where it is fixed.
  static KeptOption<int>? _columnsOption(LibrarySection section) =>
      switch (section) {
        LibrarySection.tracks => LibraryOptions.songColumns,
        LibrarySection.albums => LibraryOptions.albumColumns,
        LibrarySection.artists => LibraryOptions.artistColumns,
        _ => null,
      };

  int _columnsOf(KeptOption<int> option) =>
      coverColumnStep(ref.read(keptOptionsProvider).of(option));

  void _pinchTo(KeptOption<int> option, double scale) {
    const step = 1.28;
    final at = _pinchAt;
    final ratio = scale / _pinchBase;
    if (at == null || ratio < step && ratio > 1 / step) return;
    _pinchBase = scale;
    final from = _columnsOf(option);
    final to = coverColumnSteps.indexOf(from) + (ratio > 1 ? -1 : 1);
    if (to < 0 || to >= coverColumnSteps.length) return;
    _setColumns(option, from, coverColumnSteps[to], at);
  }

  /// Sets the covers to the size of [columns], with the one nearest to [at]
  /// on the screen staying at its height.
  void _setColumns(KeptOption<int> option, int from, int columns, Offset at) {
    final pages = _restack.currentContext?.findRenderObject();
    final width = pages is RenderBox && pages.hasSize ? pages.size.width : 0.0;
    final index = width == 0 ? null : _restack.currentState?.nearestIndex(at);
    final scrolled = _coverScroll();
    double middle(int columns) {
      final grid = _coverGrid(context, columns);
      final cells = grid.measure(width - coverColumnsLook(columns).margin * 2);
      return index! ~/ cells.count * cells.stride + cells.side / 2;
    }

    final shift = index == null ? 0.0 : middle(columns) - middle(from);
    HapticFeedback.selectionClick();
    _restackCovers(
      () => ref.read(keptOptionsProvider.notifier).set(option, columns),
      leave: false,
      laidOut: scrolled == null
          ? null
          : () => _scrollCoversTo(scrolled + shift),
    );
  }

  ScrollPosition? get _innerPosition {
    final positions = _nested.currentState?.innerController.positions;
    // Two pages are laid out during a swipe; neither is the page then.
    return positions?.length == 1 ? positions!.first : null;
  }

  /// How far header and page are scrolled together.
  double? _coverScroll() {
    final inner = _innerPosition;
    if (inner == null || !_scroll.hasClients) return null;
    return _scroll.offset + inner.pixels;
  }

  void _scrollCoversTo(double offset) {
    final inner = _innerPosition;
    if (inner == null || !_scroll.hasClients) return;
    final outer = _scroll.position;
    final header = outer.maxScrollExtent;
    final to = offset.clamp(0.0, header + inner.maxScrollExtent);
    if (to <= header) {
      outer.jumpTo(to);
    } else {
      inner.jumpTo(to - header);
    }
  }

  // ----------------------------------------------------------------- Search

  void _openSearch() {
    if (!_searching) setState(() => _searching = true);
    // The field is only there while it is open.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _searching) _focus.requestFocus();
    });
  }

  void _closeSearch() {
    _debounce?.cancel();
    _field.clear();
    _songs.stop();
    if (!mounted) return;
    setState(() {
      _searching = false;
      _query = '';
    });
  }

  /// An empty field that loses the keyboard gives the tools back.
  void _onSearchFocus() {
    if (_focus.hasFocus || !_searching || _field.text.trim().isNotEmpty) return;
    _closeSearch();
  }

  void _searchChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () {
      if (mounted) setState(() => _query = value.trim());
    });
  }

  // ------------------------------------------------------------------ Build

  @override
  Widget build(BuildContext context) {
    final pages = ref.watch(libraryViewProvider.select(_joinedPages));
    ref.listen(
      libraryViewProvider.select(_joinedPages),
      (_, _) => _setPages(_pagesOf(ref.read(libraryViewProvider))),
    );
    final playlists =
        ref.watch(sortedPlaylistsProvider).value ?? const <Playlist>[];
    final songs = _query.isEmpty
        ? ref.watch(filteredTracksProvider).value
        : ref.watch(searchResultsProvider(_query)).value;
    final bar = MediaQuery.paddingOf(context).top + kToolbarHeight;
    return SongSelectionHost(
      selection: _songs,
      tracks: songs ?? const [],
      child: SelectionHost(
        selection: _playlists,
        all: [for (final playlist in playlists) playlist.id],
        hint: tr('Tap playlists to select'),
        actions: (ids) => playlistSelectionActions(
          context,
          ref,
          selection: _playlists,
          playlists: playlists,
          ids: ids,
        ),
        // Back closes an open search before it leaves the Library.
        child: PopScope(
          canPop: !_searching,
          onPopInvokedWithResult: (didPop, _) {
            if (didPop || _songs.active || _playlists.active) return;
            _closeSearch();
          },
          child: ScrollConfiguration(
            // A pull at the end belongs to the page inside.
            behavior: ScrollConfiguration.of(context)
                .copyWith(overscroll: false),
            child: SnowBackdrop(
              // It skips the backdrop the app's other lists get.
              child: NestedScrollView(
                key: _nested,
                controller: _scroll,
                headerSliverBuilder: (context, _) => [
                  // The bar stays over the pages, so each starts with its room.
                  _UnderBar(
                    bar: bar,
                    sliver: SliverMainAxisGroup(slivers: _header(context)),
                  ),
                ],
                body: _query.isNotEmpty
                    ? _LibraryResults(
                        query: _query,
                        selection: _songs,
                        top: bar,
                      )
                    : QueueSwipePager(
                        controller: _pager,
                        child: CoverRestack(
                          key: _restack,
                          child: SharedAxisPageSwitch(
                            key: ValueKey(pages),
                            controller: _pager,
                            child: PageView.builder(
                              key: PageStorageKey('library-pages-$pages'),
                              controller: _pager,
                              physics: const ClampingScrollPhysics(),
                              onPageChanged: _pageChanged,
                              itemCount: _pages.length,
                              itemBuilder: (context, index) =>
                                  _pageOf(_pages[index], bar),
                            ),
                          ),
                        ),
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The pages as one name, which changes with them.
  static String _joinedPages(LibraryView view) =>
      _pagesOf(view).map((page) => page.name).join(' ');

  List<Widget> _header(BuildContext context) => [
    AppSliverHeader.tabRoot(
      title: tr('Library'),
      headingNote: _CountNote(section: _searching ? null : _page),
      actions: [
        // Downloads need the extensions, which only Android runs.
        if (ref.watch(extensionChannelProvider).isSupported)
          _DownloadsButton(
            onOpen: () => _push(const ExtensionDownloadsScreen()),
          ),
        Builder(
          builder: (button) => AppIconButton(
            icon: const LookIcon(Icons.add),
            tooltip: tr('Add music'),
            onPressed: () => _showMenu(button),
          ),
        ),
      ],
      titleTrailing: HomeProfileButton(onTap: widget.onOpenSettings),
    ),
    const SliverToBoxAdapter(child: ScanBanner()),
    SliverToBoxAdapter(
      child: FoldAway(
        shown: !_searching,
        child: Padding(
          padding: const EdgeInsets.only(top: 8),
          child: _LibraryPageTabs(
            key: ValueKey(_pages.map((page) => page.name).join(' ')),
            labels: [for (final page in _pages) page.label],
            selectedIndex: _pages.indexOf(_page),
            onSelected: _pick,
            pager: _pager,
            inset: context.tokens.gapLg,
          ),
        ),
      ),
    ),
    SliverToBoxAdapter(child: _toolsRow(context)),
  ];

  /// The ways to add music, and to arrange the pages.
  Future<void> _showMenu(BuildContext button) {
    final scan = ref.read(scanControllerProvider.notifier);
    final scanning = ref.read(scanControllerProvider) is ScanRunning;
    return showLibraryMenu(
      button,
      groups: [
        if (!scanning)
          [
            // An app on iOS sees only its own folder, so there is nothing to
            // scan there.
            if (Theme.of(context).platform == TargetPlatform.android)
              libraryAction(
                CupertinoIcons.arrow_clockwise,
                tr('Scan for music'),
                scan.scan,
              ),
            libraryAction(
              CupertinoIcons.doc,
              tr('Import files'),
              scan.importFiles,
            ),
          ],
        [
          libraryAction(
            CupertinoIcons.line_horizontal_3,
            tr('Edit sections'),
            () => _push(const LibrarySectionsPage()),
          ),
        ],
      ],
    );
  }

  /// The page's order at the start, its tools at the end, and the search
  /// field that opens over both.
  Widget _toolsRow(BuildContext context) {
    final view = ref.watch(libraryViewProvider);
    final songs = _page == LibrarySection.tracks;
    final albums = _page == LibrarySection.albums;
    final playlists = _page == LibrarySection.playlists;
    final hasSongs = ref.watch(allTracksProvider).value?.isNotEmpty ?? false;
    final hasPlaylists =
        ref.watch(playlistsProvider).value?.isNotEmpty ?? false;
    final sortable = hasSongs && (songs || albums);

    final (String, String, Future<void> Function(BuildContext))? order;
    if (hasSongs && songs) {
      final chosen = ref.watch(trackOrderProvider);
      final label = songSorts
          .where((sort) => sort.order == chosen)
          .map((sort) => tr(sort.label))
          .firstOrNull;
      order = (
        label ?? chosen.sort.label,
        tr('Sort songs'),
        (button) => chooseSongSort(
          button,
          ref,
          apply: (change) => _restackCovers(change, expectsChange: true),
        ),
      );
    } else if (hasSongs && albums) {
      order = (
        view.albumSort.label,
        tr('Sort albums'),
        (button) => chooseAlbumSort(button, ref, apply: _restackCovers),
      );
    } else if (hasPlaylists && playlists) {
      order = (
        view.playlistSort.label,
        tr('Sort playlists'),
        (button) => choosePlaylistSort(button, ref),
      );
    } else {
      order = null;
    }

    // The covers under it keep their place while some are picked.
    Widget resting(Widget child) => ListenableBuilder(
      listenable: Listenable.merge([_songs, _playlists]),
      builder: (context, child) => FoldAway(
        keepRoom: true,
        shown: !_songs.active && !_playlists.active,
        child: child!,
      ),
      child: child,
    );

    BuildContext? searchTool;
    final asCovers = ref.watch(
      keptOptionsProvider.select(
        (kept) => kept.of(LibraryOptions.songsAsCovers),
      ),
    );
    final filters = view.filter.count;
    final tools = [
      ToolButton(
        icon: const LookIcon(Icons.search),
        tooltip: tr('Search'),
        onPressed: (_) => _openSearch(),
      ),
      if (songs && hasSongs)
        ToolButton(
          icon: const LookIcon(Icons.shuffle),
          tooltip: tr('Shuffle'),
          onPressed: (_) => playCollection(
            ref,
            ref.read(filteredTracksProvider).value ?? const [],
            shuffled: true,
          ),
        ),
      if (sortable)
        ToolButton(
          icon: AnimatedBadge(
            count: filters,
            child: Badge.count(
              count: filters,
              isLabelVisible: filters > 0,
              child: const LookIcon(Icons.filter_list),
            ),
          ),
          tooltip: tr('Filter'),
          onPressed: showLibraryFilter,
        ),
      if (songs && hasSongs)
        ToolButton(
          icon: LookIcon(
            asCovers ? Icons.format_list_bulleted : Icons.grid_view,
          ),
          tooltip: asCovers ? tr('Show as list') : tr('Show as covers'),
          onPressed: (_) => _restackCovers(
            () => ref
                .read(keptOptionsProvider.notifier)
                .set(LibraryOptions.songsAsCovers, !asCovers),
          ),
        ),
      if (playlists) ...[
        if (hasPlaylists)
          ToolButton(
            icon: const LookIcon(Icons.swap_vert),
            tooltip: tr('Edit order'),
            onPressed: (_) => editPlaylistOrder(
              context,
              ref,
              ref.read(playlistsProvider).value ?? const [],
            ),
          ),
        ToolButton(
          icon: const LookIcon(Icons.add),
          tooltip: tr('New playlist'),
          onPressed: (_) => createPlaylist(context, ref),
        ),
      ],
    ];
    final edge = context.tokens.gapLg;
    return Padding(
      padding: EdgeInsets.fromLTRB(edge, 4, edge, 4),
      child: SearchToolsRow(
        searching: _searching,
        start: resting(
          StepSwap(
            value: order?.$1,
            step: 0,
            alignment: AlignmentDirectional.centerStart,
            child: order == null
                ? const SizedBox.shrink()
                : _SortName(
                    label: order.$1,
                    tooltip: order.$2,
                    onOpen: order.$3,
                  ),
          ),
        ),
        tools: resting(
          // Another page's tools fade in their place, with the page under
          // them: which tools there are, not what each is set to.
          StepSwap(
            value: (songs, albums, playlists, hasSongs, hasPlaylists),
            step: 0,
            alignment: AlignmentDirectional.centerEnd,
            child: Builder(
              builder: (context) {
                searchTool = context;
                return ToolButtonGroup(tools: tools);
              },
            ),
          ),
        ),
        searchTool: () => searchTool,
        field: (context) => AppSearchField(
          controller: _field,
          focusNode: _focus,
          hintText: tr('Search songs, artists, albums…'),
          clearTooltip: tr('Clear'),
          onChanged: _searchChanged,
          onClear: _closeSearch,
          suffixIcon: AppIconButton(
            key: const ValueKey('library-search-close'),
            icon: const LookIcon(Icons.close),
            tooltip: tr('Close search'),
            onPressed: _closeSearch,
          ),
        ),
      ),
    );
  }

  Widget _pageOf(LibrarySection section, double top) {
    final option = _columnsOption(section);
    final page = switch (section) {
      LibrarySection.tracks => _SongsPage(selection: _songs, top: top),
      LibrarySection.albums => _AlbumsPage(top: top),
      LibrarySection.artists => _ArtistsPage(top: top),
      LibrarySection.genres => _GenresPage(top: top),
      LibrarySection.playlists => _PlaylistsPage(
        selection: _playlists,
        top: top,
        onCreate: () => createPlaylist(context, ref),
      ),
      _ => _FoldersPage(top: top),
    };
    if (option == null) return page;
    return TwoFingerPinchListener(
      onStart: () => _pinchBase = 1,
      onStartAt: (point) => _pinchAt = point,
      onUpdate: (scale) => _pinchTo(option, scale),
      onEnd: () => _pinchAt = null,
      child: page,
    );
  }
}

// ------------------------------------------------------------------- Header

/// Lets what follows [sliver] begin [bar] higher, under the end of it. A page
/// that keeps [bar] free at its top then starts right below the header while
/// it is open, and right below its pinned bar while it is not.
class _UnderBar extends SingleChildRenderObjectWidget {
  const _UnderBar({required this.bar, required Widget sliver})
    : super(child: sliver);

  final double bar;

  @override
  _RenderUnderBar createRenderObject(BuildContext context) =>
      _RenderUnderBar(bar);

  @override
  void updateRenderObject(BuildContext context, _RenderUnderBar renderObject) =>
      renderObject.bar = bar;
}

class _RenderUnderBar extends RenderProxySliver {
  _RenderUnderBar(this._bar);

  double _bar;
  set bar(double value) {
    if (value == _bar) return;
    _bar = value;
    markNeedsLayout();
  }

  @override
  void performLayout() {
    super.performLayout();
    final header = geometry!;
    if (header.scrollOffsetCorrection != null) return;
    geometry = header.copyWith(
      scrollExtent: math.max(0, header.scrollExtent - _bar),
      layoutExtent: math.max(0, header.paintExtent - _bar),
      maxScrollObstructionExtent: _bar,
    );
  }
}

/// How much the open page holds, beside the Library's title. A count that is
/// not known yet, or belongs to another page, fades in its place.
class _CountNote extends ConsumerWidget {
  const _CountNote({required this.section});

  final LibrarySection? section;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    String? some(int? count, String Function(int count) text) =>
        count == null || count == 0 ? null : text(count);
    int? groups(TrackGroup group) =>
        ref.watch(trackGroupsProvider(group)).value?.length;
    String? plural(int? count, String text) =>
        some(count, (count) => tr(text, {'count': count}));
    final text = switch (section) {
      LibrarySection.tracks => some(
        ref.watch(filteredTracksProvider).value?.length,
        songCount,
      ),
      LibrarySection.albums => some(
        ref.watch(filteredAlbumsProvider).value?.length,
        albumCount,
      ),
      LibrarySection.artists => plural(
        groups(TrackGroup.artist),
        '{count, plural, =1{1 artist} other{{count} artists}}',
      ),
      LibrarySection.genres => plural(
        groups(TrackGroup.genre),
        '{count, plural, =1{1 genre} other{{count} genres}}',
      ),
      LibrarySection.playlists => plural(
        (ref.watch(playlistsProvider).value?.length ?? 0) +
            ref.watch(smartPlaylistsProvider).length,
        '{count, plural, =1{1 playlist} other{{count} playlists}}',
      ),
      _ => null,
    };
    final theme = Theme.of(context);
    return StepSwap(
      value: text == null ? null : section,
      step: 0,
      // An empty text keeps the baseline the title's row lines up on.
      child: RollingCountText(
        text ?? '',
        maxLines: 1,
        style: theme.textTheme.bodyMedium?.copyWith(
          fontWeight: FontWeight.w500,
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// Opens the downloads, with how many are still on their way.
class _DownloadsButton extends ConsumerWidget {
  const _DownloadsButton({required this.onOpen});

  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = ref.watch(
      extensionControllerProvider.select(
        (state) => state.downloadQueue
            .where((item) => item.status != ExtensionDownloadStatus.completed)
            .length,
      ),
    );
    return AppIconButton(
      icon: AnimatedBadge(
        count: count,
        child: Badge.count(
          count: count,
          isLabelVisible: count > 0,
          child: const LookIcon(Icons.download),
        ),
      ),
      tooltip: tr('Downloads'),
      onPressed: onOpen,
    );
  }
}

/// The Library's pages as a scrolling row of pills, which follow [pager]
/// while it is swiped.
class _LibraryPageTabs extends StatefulWidget {
  const _LibraryPageTabs({
    super.key,
    required this.labels,
    required this.selectedIndex,
    required this.onSelected,
    required this.pager,
    required this.inset,
  });

  final List<String> labels;
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final PageController pager;

  /// Start and end padding of the row, which itself reaches the screen
  /// edges.
  final double inset;

  @override
  State<_LibraryPageTabs> createState() => _LibraryPageTabsState();
}

class _LibraryPageTabsState extends State<_LibraryPageTabs>
    with SingleTickerProviderStateMixin {
  late final _controller = TabController(
    length: widget.labels.length,
    initialIndex: widget.selectedIndex,
    vsync: this,
  );
  late final _pillKeys = [for (final _ in widget.labels) GlobalKey()];
  final _pillScroll = ScrollController();
  late int _shownIndex = widget.selectedIndex;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_revealSelectedPill);
    widget.pager.addListener(_followPager);
  }

  @override
  void didUpdateWidget(_LibraryPageTabs oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pager != widget.pager) {
      oldWidget.pager.removeListener(_followPager);
      widget.pager.addListener(_followPager);
    }
    if (widget.selectedIndex == _controller.index) return;
    final page = _pagerPage();
    // A picked page fades in past no other, so the two pills crossfade
    // (LibraryPill eases the jump) and the pills between stay as they are.
    _controller.index = widget.selectedIndex;
    if (page != null && (page - widget.selectedIndex).abs() < 1) {
      // A swipe crossed into the page: the pills keep following it.
      _controller.offset = (page - widget.selectedIndex).clamp(-1.0, 1.0);
    }
  }

  @override
  void dispose() {
    widget.pager.removeListener(_followPager);
    _controller.dispose();
    _pillScroll.dispose();
    super.dispose();
  }

  /// The pager's fractional page, or null while it has no single position.
  double? _pagerPage() {
    final pager = widget.pager;
    if (!pager.hasClients || pager.positions.length != 1) return null;
    final position = pager.position;
    if (!position.hasContentDimensions || !position.hasPixels) return null;
    return pager.page;
  }

  /// Moves the selection between two pills as the pages slide, as a
  /// [TabBarView] drives its tabs.
  void _followPager() {
    if (_controller.indexIsChanging) return;
    final page = _pagerPage();
    if (page == null) return;
    final offset = page - _controller.index;
    if (offset.abs() > 1) return;
    _controller.offset = offset;
  }

  /// Scrolls the selected pill toward the middle of the row once the
  /// selection changes, after the frame that lays it out.
  void _revealSelectedPill() {
    if (_controller.index == _shownIndex) return;
    _shownIndex = _controller.index;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_pillScroll.hasClients) return;
      final pill = _pillKeys[_shownIndex].currentContext?.findRenderObject();
      if (pill == null || !pill.attached) return;
      final viewport = RenderAbstractViewport.maybeOf(pill);
      if (viewport == null) return;
      // Only the pill row scrolls, never the page around it.
      final position = _pillScroll.position;
      final target = viewport
          .getOffsetToReveal(pill, 0.5)
          .offset
          .clamp(position.minScrollExtent, position.maxScrollExtent);
      final motion = AppMotion.spatial(
        context,
        const AppMotionSpec(Duration.zero, Curves.linear),
      );
      if (motion.duration == Duration.zero) {
        position.jumpTo(target);
      } else {
        position.animateTo(
          target,
          duration: motion.duration,
          curve: motion.curve,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final animation = _controller.animation!;
    Widget pill(int index, double selection) => KeyedSubtree(
      key: _pillKeys[index],
      child: LibraryPill(
        key: ValueKey('library-page-pill-$index'),
        label: widget.labels[index],
        selection: selection,
        selected: _controller.index == index,
        onTap: () => widget.onSelected(index),
      ),
    );

    // A swipe only changes the two pills it crosses. Reuse the others
    // until the parent rebuilds, e.g. with new labels.
    final idle = List<Widget?>.filled(widget.labels.length, null);
    Widget pillAt(int index, double page) {
      final selection = (1 - (page - index).abs()).clamp(0.0, 1.0);
      if (selection == 0 && _controller.index != index) {
        return idle[index] ??= pill(index, 0);
      }
      return pill(index, selection);
    }

    return OpensAt(
      controller: _pillScroll,
      item: () =>
          _pillKeys[_controller.index].currentContext?.findRenderObject(),
      child: SingleChildScrollView(
        key: const ValueKey('library-page-pills'),
        controller: _pillScroll,
        scrollDirection: Axis.horizontal,
        // Pills carry 4dp of their gap on each side.
        padding: EdgeInsets.symmetric(horizontal: widget.inset - 4),
        child: AppChoiceChipGroup(
          child: AnimatedBuilder(
            animation: animation,
            builder: (context, _) => Row(
              children: [
                for (var i = 0; i < idle.length; i++)
                  pillAt(i, animation.value),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The name of a page's order, which opens the others.
class _SortName extends StatefulWidget {
  const _SortName({
    required this.label,
    required this.tooltip,
    required this.onOpen,
  });

  final String label;
  final String tooltip;

  /// Shows the choices below the given button and ends with them.
  final Future<void> Function(BuildContext button) onOpen;

  @override
  State<_SortName> createState() => _SortNameState();
}

class _SortNameState extends State<_SortName> {
  static const _inset = 10.0;

  bool _open = false;

  Future<void> _choose() async {
    setState(() => _open = true);
    try {
      await widget.onOpen(context);
    } finally {
      if (mounted) setState(() => _open = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final turn = AppMotion.spatial(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    final start = Directionality.of(context) == TextDirection.rtl ? 1.0 : -1.0;
    return Transform.translate(
      // The word itself starts on the covers' edge.
      offset: Offset(_inset * start, 0),
      child: Tooltip(
        message: widget.tooltip,
        child: ExpressivePressable(
          onTap: _choose,
          shape: const StadiumBorder(),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: context.tokens.minTouchTarget,
            ),
            child: Padding(
              padding: const EdgeInsetsDirectional.only(start: _inset, end: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      widget.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: colors.onSurface,
                      ),
                    ),
                  ),
                  const SizedBox(width: 2),
                  AnimatedRotation(
                    turns: _open ? 0.5 : 0,
                    duration: turn.duration,
                    curve: turn.curve,
                    child: LookIcon(
                      Icons.arrow_drop_down,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// -------------------------------------------------------------------- Pages

/// How [columns] covers lie on a page as wide as this screen.
CoverColumnsDelegate _coverGrid(BuildContext context, int columns) {
  final look = coverColumnsLook(columns);
  final text = Theme.of(context).textTheme;
  final scaler = MediaQuery.textScalerOf(context);
  double line(TextStyle? style) =>
      scaler.scale(style?.fontSize ?? 14) * (style?.height ?? 1.4);
  final gap = LibraryCoverCell.captionGap(look);
  final lines = look.large
      ? line(text.bodyMedium) + line(text.bodySmall)
      : line(text.bodySmall) + line(text.labelSmall);
  return CoverColumnsDelegate(
    columns: columns,
    // On its side a phone shows more covers, not larger ones.
    across: MediaQuery.sizeOf(context).shortestSide - look.margin * 2,
    gap: look.gap,
    rowGap: look.large
        ? 16
        : look.named
        ? 14
        : null,
    caption: !look.named
        ? 0
        // The button beside the lines may be taller than they are.
        : (gap + math.max(LibrarySongButton.captionSize.height, lines))
              .ceilToDouble(),
  );
}

/// One page of the Library: what it lists between the room the bar takes and
/// the end of the screen.
class _LibraryPage<T> extends ConsumerWidget {
  const _LibraryPage({
    required this.top,
    required this.value,
    required this.slivers,
    this.form,
    this.labelAt,
  });

  final double top;
  final AsyncValue<T> value;
  final List<Widget> Function(BuildContext context, T value) slivers;

  /// What the page looks like. Another one fades in.
  final Object? form;
  final String? Function(double fraction)? labelAt;

  Future<void> _refresh(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final scan = ref.read(scanControllerProvider.notifier).scan();
    unawaited(
      scan.then((_) {
        final last = switch (ref.read(scanControllerProvider)) {
          ScanIdle(:final lastScan) => lastScan,
          _ => null,
        };
        if (last == null || last.cancelled || !messenger.mounted) return;
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(
                tr(
                  '{count, plural, =0{Your library is up to date} '
                  '=1{1 song added or updated} '
                  'other{{count} songs added or updated}}',
                  {'count': last.scanned},
                ),
              ),
            ),
          );
      }),
    );
    // A long one goes on under the banner at the top.
    await scan.timeout(const Duration(seconds: 5), onTimeout: () {});
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final inset = MediaQuery.paddingOf(context);
    final loaded = value.value;
    Widget page = CustomScrollView(
      primary: true,
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        SliverToBoxAdapter(child: SizedBox(height: top)),
        LoadedSliverFadeIn(
          loading: loaded == null && !value.hasError,
          form: form,
          loadingDelay: loadingMarkDelay,
          sliver: loaded != null
              ? SliverMainAxisGroup(slivers: slivers(context, loaded))
              : value.hasError
              ? LibraryNotice(
                  icon: CupertinoIcons.exclamationmark_circle,
                  title: tr("Couldn't load your library"),
                  message: tr(
                    'Something went wrong while reading it. Close the app and '
                    'open it again.',
                  ),
                )
              : const SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.only(top: 96),
                    child: Center(child: AppLoadingIndicator()),
                  ),
                ),
        ),
        SliverToBoxAdapter(child: SizedBox(height: inset.bottom + 16)),
      ],
    );
    if (labelAt case final labelAt?) {
      page = LibraryFastScroller(
        topPadding: top,
        bottomPadding: inset.bottom,
        labelAt: labelAt,
        child: page,
      );
    }
    // An app on iOS sees only its own folder: there is nothing to look for.
    if (Theme.of(context).platform != TargetPlatform.android) return page;
    return RefreshIndicator(
      edgeOffset: top,
      onRefresh: () => _refresh(context, ref),
      child: page,
    );
  }
}

/// Says that a page has nothing to list, a little under its tools.
class LibraryNotice extends StatelessWidget {
  const LibraryNotice({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.action,
  });

  final IconData icon;
  final String title;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) => SliverToBoxAdapter(
    child: Padding(
      padding: const EdgeInsets.only(top: 24),
      child: EmptyState(
        icon: icon,
        title: title,
        message: message,
        action: action,
      ),
    ),
  );
}

/// What a page says while there are no songs, or none that fit the filter.
Widget _noSongs(WidgetRef ref) => ref.read(libraryViewProvider).filter.count > 0
    ? LibraryNotice(
        icon: CupertinoIcons.line_horizontal_3_decrease,
        title: tr('No songs match the filter'),
        message: tr('Change the filter to see more of your library.'),
      )
    : LibraryNotice(
        icon: CupertinoIcons.music_note,
        title: tr('No music yet'),
        message: tr('Add music to see your library here.'),
        action: const AddMusicActions(),
      );

class _SongsPage extends ConsumerWidget {
  const _SongsPage({required this.selection, required this.top});

  final LibrarySelection selection;
  final double top;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final order = ref.watch(trackOrderProvider);
    final value = ref.watch(filteredTracksProvider);
    final (asCovers, columns) = ref.watch(
      keptOptionsProvider.select(
        (kept) => (
          kept.of(LibraryOptions.songsAsCovers),
          coverColumnStep(kept.of(LibraryOptions.songColumns)),
        ),
      ),
    );
    final now = DateTime.now();
    String? sectionOf(Track track) => trackSection(track, order.sort, now);
    final tracks = value.value ?? const <Track>[];
    return _LibraryPage(
      top: top,
      value: value,
      labelAt: tracks.isEmpty
          ? null
          : (fraction) =>
                sectionOf(tracks[(fraction * (tracks.length - 1)).round()]),
      slivers: (context, tracks) {
        if (tracks.isEmpty) return [_noSongs(ref)];
        final songs = LibrarySongs(ref, tracks, selection);
        final margin = coverColumnsLook(columns).margin;
        return [
          if (ref.watch(settingsProvider.select((s) => s.recordListening)))
            SliverToBoxAdapter(
              child: ListenableBuilder(
                listenable: selection,
                builder: (context, child) =>
                    FoldAway(shown: !selection.active, child: child!),
                child: const ListeningRewindBanner(
                  margin: EdgeInsets.fromLTRB(16, 8, 16, 4),
                ),
              ),
            ),
          if (asCovers)
            SliverPadding(
              padding: EdgeInsets.fromLTRB(margin, 8, margin, 0),
              sliver: SliverGrid.builder(
                gridDelegate: _coverGrid(context, columns),
                itemCount: tracks.length,
                itemBuilder: (_, index) => LibrarySongCell(
                  songs: songs,
                  index: index,
                  columns: columns,
                ),
              ),
            )
          else
            _SongRun(
              songs: songs,
              sections: songSections(tracks, sectionOf),
              pinInset: top,
            ),
        ];
      },
    );
  }
}

/// Songs as connected runs of rows, each under a heading that pins below the
/// bar.
class _SongRun extends StatelessWidget {
  const _SongRun({
    required this.songs,
    required this.sections,
    required this.pinInset,
  });

  final LibrarySongs songs;
  final List<({String? label, int first, List<Track> tracks})> sections;
  final double pinInset;

  @override
  Widget build(BuildContext context) {
    final starts = <int>[];
    final headers = <int>[];
    var count = 0;
    for (final section in sections) {
      starts.add(count);
      if (section.label != null) headers.add(count++);
      count += section.tracks.length;
    }
    return PinnedSectionSliverList(
      headerIndexes: headers,
      pinInset: pinInset,
      delegate: SliverChildBuilderDelegate((context, index) {
        var low = 0;
        var high = starts.length;
        while (low < high) {
          final middle = (low + high) ~/ 2;
          if (starts[middle] <= index) {
            low = middle + 1;
          } else {
            high = middle;
          }
        }
        final section = sections[low - 1];
        final offset = index - starts[low - 1];
        final label = section.label;
        if (label != null && offset == 0) return _SectionHeader(label);
        final row = offset - (label == null ? 0 : 1);
        return TrackCardSegment.at(
          index: row,
          count: section.tracks.length,
          child: LibrarySongRow(songs: songs, index: section.first + row),
        );
      }, childCount: count),
    );
  }
}

/// The label above a run of rows, in line with their content.
class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // Opaque, so the pinned header covers the rows scrolling under it.
    return ColoredBox(
      color: theme.scaffoldBackgroundColor,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(28, 20, 28, 4),
        child: Semantics(
          header: true,
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
              color: theme.colorScheme.primary,
            ),
          ),
        ),
      ),
    );
  }
}

/// Albums as covers, as many side by side as the listener chose.
class LibraryAlbumGrid extends ConsumerWidget {
  const LibraryAlbumGrid({super.key, required this.albums});

  final List<TrackGroupSummary> albums;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final columns = ref.watch(
      keptOptionsProvider.select(
        (kept) => coverColumnStep(kept.of(LibraryOptions.albumColumns)),
      ),
    );
    final margin = coverColumnsLook(columns).margin;
    return SliverPadding(
      padding: EdgeInsets.fromLTRB(margin, 8, margin, 0),
      sliver: SliverGrid.builder(
        gridDelegate: _coverGrid(context, columns),
        itemCount: albums.length,
        itemBuilder: (_, index) => LibraryAlbumCell(
          album: albums[index],
          index: index,
          columns: columns,
        ),
      ),
    );
  }
}

class _AlbumsPage extends ConsumerWidget {
  const _AlbumsPage({required this.top});

  final double top;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return _LibraryPage(
      top: top,
      value: ref.watch(filteredAlbumsProvider),
      slivers: (context, albums) => [
        if (albums.isEmpty) _noSongs(ref) else LibraryAlbumGrid(albums: albums),
      ],
    );
  }
}

class _ArtistsPage extends ConsumerWidget {
  const _ArtistsPage({required this.top});

  final double top;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final columns = ref.watch(
      keptOptionsProvider.select(
        (kept) => coverColumnStep(kept.of(LibraryOptions.artistColumns)),
      ),
    );
    final margin = coverColumnsLook(columns).margin;
    final value = ref.watch(trackGroupsProvider(TrackGroup.artist));
    final artists = value.value ?? const <TrackGroupSummary>[];
    return _LibraryPage(
      top: top,
      value: value,
      labelAt: artists.isEmpty
          ? null
          : (fraction) => sectionLetter(
              artists[(fraction * (artists.length - 1)).round()].name,
            ),
      slivers: (context, artists) => [
        if (artists.isEmpty)
          LibraryNotice(
            icon: CupertinoIcons.music_mic,
            title: tr('No artists yet'),
            message: tr('Add music to see your library here.'),
          )
        else
          SliverPadding(
            padding: EdgeInsets.fromLTRB(margin, 8, margin, 0),
            sliver: SliverGrid.builder(
              gridDelegate: _coverGrid(context, columns),
              itemCount: artists.length,
              itemBuilder: (_, index) => LibraryArtistCell(
                artist: artists[index],
                index: index,
                columns: columns,
              ),
            ),
          ),
      ],
    );
  }
}

class _GenresPage extends ConsumerWidget {
  const _GenresPage({required this.top});

  final double top;

  @override
  Widget build(BuildContext context, WidgetRef ref) => _LibraryPage(
    top: top,
    value: ref.watch(trackGroupsProvider(TrackGroup.genre)),
    slivers: (context, genres) => [
      if (genres.isEmpty)
        LibraryNotice(
          icon: CupertinoIcons.guitars,
          title: tr('No genres yet'),
          message: tr('Genres come from the tags inside your music files.'),
        )
      else
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          sliver: SliverGrid.builder(
            gridDelegate: CoverColumnsDelegate(
              columns: 2,
              across: MediaQuery.sizeOf(context).shortestSide - 32,
              gap: 12,
              height: GenreCard.heightOf(context),
            ),
            itemCount: genres.length,
            itemBuilder: (_, index) => LibraryGenreCard(genre: genres[index]),
          ),
        ),
    ],
  );
}

class _FoldersPage extends ConsumerWidget {
  const _FoldersPage({required this.top});

  final double top;

  @override
  Widget build(BuildContext context, WidgetRef ref) => _LibraryPage(
    top: top,
    value: ref.watch(trackGroupsProvider(TrackGroup.folder)),
    slivers: (context, folders) => [
      if (folders.isEmpty)
        LibraryNotice(
          icon: CupertinoIcons.folder,
          title: tr('No folders yet'),
          message: tr('Add music to see your library here.'),
        )
      else
        SliverPadding(
          padding: const EdgeInsets.only(top: 8),
          sliver: SliverList.builder(
            itemCount: folders.length,
            itemBuilder: (_, index) => TrackCardSegment.at(
              index: index,
              count: folders.length,
              child: LibraryGroupRow(
                group: TrackGroup.folder,
                summary: folders[index],
              ),
            ),
          ),
        ),
    ],
  );
}

class _PlaylistsPage extends ConsumerWidget {
  const _PlaylistsPage({
    required this.selection,
    required this.top,
    required this.onCreate,
  });

  final LibrarySelection selection;
  final double top;
  final VoidCallback onCreate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final smart = ref.watch(smartPlaylistsProvider);
    final hidden = ref.watch(libraryViewProvider.select((view) => view.hidden));
    final loved = hidden.contains(LibrarySection.favourites)
        ? const <Track>[]
        : ref.watch(favoritesProvider).value ?? const <Track>[];
    final wished = hidden.contains(LibrarySection.wishlist)
        ? 0
        : ref.watch(wishlistProvider).length;
    return _LibraryPage(
      top: top,
      value: ref.watch(sortedPlaylistsProvider),
      slivers: (context, playlists) {
        final colors = Theme.of(context).colorScheme;
        void grow(BuildContext cell, Widget page) => pushFromCard<void>(
          cell,
          cardRadius: LibraryPocketCell.radius,
          builder: (_) => page,
        );
        final specials = [
          if (loved.isNotEmpty)
            LibraryPocketCell(
              title: tr('Favourites'),
              count: songCount(loved.length),
              songs: loved.take(3).toList(),
              front: LibraryPocketGlyph(CupertinoIcons.heart, colors.primary),
              onTap: (cell) => grow(cell, const FavouritesScreen()),
            ),
          if (wished > 0)
            LibraryPocketCell(
              title: tr('Wishlist'),
              count: songCount(wished),
              songs: const [],
              front: LibraryPocketGlyph(CupertinoIcons.star, colors.tertiary),
              onTap: (cell) => grow(cell, const WishlistPage()),
            ),
        ];
        final count = specials.length + smart.length + playlists.length;
        if (count == 0) {
          return [
            LibraryNotice(
              icon: CupertinoIcons.music_note_list,
              title: tr('No playlists yet'),
              message: tr(
                'Make an album of your own: name it, pick its songs '
                'and give it a cover.',
              ),
              action: PillButton(
                icon: CupertinoIcons.add,
                label: tr('New playlist'),
                filled: true,
                onTap: onCreate,
              ),
            ),
          ];
        }
        final look = coverColumnsLook(2);
        final grid = _coverGrid(context, 2);
        return [
          SliverPadding(
            padding: EdgeInsets.fromLTRB(look.margin, 8, look.margin, 0),
            sliver: SliverGrid.builder(
              gridDelegate: CoverColumnsDelegate(
                columns: 2,
                across: grid.across,
                gap: grid.gap,
                rowGap: grid.rowGap,
                caption: grid.caption,
                headroom: pocketHeadroom,
              ),
              itemCount: count,
              itemBuilder: (_, index) {
                if (index < specials.length) return specials[index];
                final playlist = index - specials.length;
                if (playlist < playlists.length) {
                  return LibraryPlaylistCell(
                    key: ValueKey(playlists[playlist].id),
                    playlist: playlists[playlist],
                    selection: selection,
                  );
                }
                return LibrarySmartCell(
                  playlist: smart[playlist - playlists.length],
                );
              },
            ),
          ),
        ];
      },
    );
  }
}

// ------------------------------------------------------------------- Search

/// What the library holds that matches [query], each kind as a run of rows
/// under its name.
class _LibraryResults extends ConsumerWidget {
  const _LibraryResults({
    required this.query,
    required this.selection,
    required this.top,
  });

  final String query;
  final LibrarySelection selection;
  final double top;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final found = watchLibraryMatches(ref, query);
    final songs = found.songs.value ?? const <Track>[];
    final listed = LibrarySongs(ref, songs, selection);
    final playlists = [
      for (final Playlist playlist in found.playlists)
        LibraryPlaylistRow(playlist: playlist),
      for (final SmartPlaylist playlist in found.smart)
        LibraryPlaylistRow.smart(playlist: playlist),
    ];
    List<Widget> run(
      LibrarySection section,
      int count,
      Widget Function(int index) row,
    ) => [
      if (count > 0) ...[
        SliverToBoxAdapter(child: _SectionHeader(section.label)),
        SliverList.builder(
          itemCount: count,
          itemBuilder: (_, index) => TrackCardSegment.at(
            index: index,
            count: count,
            child: row(index),
          ),
        ),
      ],
    ];
    List<Widget> groups(
      LibrarySection section,
      TrackGroup group,
      List<TrackGroupSummary> summaries,
    ) => run(
      section,
      summaries.length,
      (index) => LibraryGroupRow(group: group, summary: summaries[index]),
    );
    final results = [
      ...run(
        LibrarySection.playlists,
        playlists.length,
        (index) => playlists[index],
      ),
      ...groups(LibrarySection.artists, TrackGroup.artist, found.artists),
      ...groups(LibrarySection.albums, TrackGroup.album, found.albums),
      ...groups(LibrarySection.genres, TrackGroup.genre, found.genres),
      ...run(
        LibrarySection.tracks,
        songs.length,
        (index) => LibrarySongRow(songs: listed, index: index),
      ),
    ];
    return CustomScrollView(
      primary: true,
      slivers: [
        SliverToBoxAdapter(child: SizedBox(height: top)),
        if (results.isNotEmpty)
          ...results
        else if (found.songs.hasValue)
          LibraryNotice(
            icon: CupertinoIcons.search,
            title: tr('No matches'),
            message: tr('Nothing in your library matches "{query}".', {
              'query': query,
            }),
          ),
        SliverToBoxAdapter(
          child: SizedBox(height: MediaQuery.paddingOf(context).bottom + 16),
        ),
      ],
    );
  }
}
