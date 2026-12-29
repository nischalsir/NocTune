// The Search tab, laid out as Mornye's glass style lays it out
// (lib/screens/home_tab.dart and its parts), https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune's sources, library
// and player.

import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoButton, CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/theme/mornye_text_theme.dart';
import '../../core/widgets/noc_backdrop.dart';
import '../../core/widgets/status_bar_shade.dart';
import '../../third_party/mornye/context_menu.dart';
import '../../third_party/mornye/search_rows.dart';
import '../../third_party/mornye/settings_rows.dart';
import '../../third_party/spotiflac/mornye_chrome.dart';
import '../extensions/extension_controller.dart';
import '../extensions/extension_downloads_screen.dart';
import '../extensions/extension_models.dart';
import '../extensions/extension_provider_icon.dart';
import '../home/home_shelves.dart';
import '../home/taste_artists_shelf.dart';
import '../profile/profile_avatar.dart';
import '../recognition/song_recognition_page.dart';
import 'link_results.dart';
import 'online_results.dart';
import 'search_history.dart';
import 'search_results.dart';

/// Mornye-style search categories.
enum SearchCategory {
  all('All', 'all'),
  songs('Songs', 'tracks'),
  albums('Albums', 'albums'),
  artists('Artists', 'artists'),

  /// Only the library has these.
  playlists('Playlists', 'playlists');

  const SearchCategory(this.label, this.filterId);

  final String label;
  final String filterId;
}

/// Special source selector values alongside individual extension IDs.
const kSearchLibraryOnly = '__library__';
const kSearchYtMusicOnline = 'ytmusic';

/// The source searched until another is chosen: YouTube Music's extension while
/// it is on, then the first extension that can search, then YouTube Music as
/// the app reaches it by itself, and with nothing online the library alone.
String automaticSearchSource(
  List<InstalledExtension> searchExtensions, {
  required bool onlineSupported,
}) =>
    (searchExtensions.where((e) => e.id == 'ytmusic-spotiflac').firstOrNull ??
            searchExtensions.firstOrNull)
        ?.id ??
    (onlineSupported ? kSearchYtMusicOnline : kSearchLibraryOnly);

/// Persistent SharedPreferences key storing the user's last selected search provider.
const kSelectedSearchProviderPrefKey = 'selected_search_provider_id';

/// Persists and restores the user's selected search engine across app launches
/// and screen navigation.
final selectedSearchProviderIdProvider =
    NotifierProvider<SelectedSearchProviderController, String?>(
      SelectedSearchProviderController.new,
    );

class SelectedSearchProviderController extends Notifier<String?> {
  @override
  String? build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    final saved = prefs.getString(kSelectedSearchProviderPrefKey)?.trim();
    return (saved != null && saved.isNotEmpty) ? saved : null;
  }

  Future<void> select(String sourceId) async {
    final trimmed = sourceId.trim();
    if (trimmed.isEmpty) return;
    state = trimmed;
    await ref
        .read(sharedPreferencesProvider)
        .setString(kSelectedSearchProviderPrefKey, trimmed);
  }

  /// Back to [automaticSearchSource].
  Future<void> selectAutomatic() async {
    state = null;
    await ref
        .read(sharedPreferencesProvider)
        .remove(kSelectedSearchProviderPrefKey);
  }
}

/// Looks through the library and one online source at once.
///
/// Before anything is typed the page shows music to start from, when there is
/// an online source to get it from. A tap on the field brings up the last
/// searches in its place.
class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key, required this.onOpenSettings});

  final VoidCallback onOpenSettings;

  @override
  ConsumerState<SearchScreen> createState() => SearchScreenState();
}

class SearchScreenState extends ConsumerState<SearchScreen> {
  final _field = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();
  String _query = '';
  String _onlineQuery = '';
  Timer? _debounce;
  bool _wasShowing = false;
  SearchCategory _category = SearchCategory.all;

  /// Whether the last searches are shown in place of music to start from.
  bool _recents = false;

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (_focus.hasFocus && !_recents) setState(() => _recents = true);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final showing = TickerMode.valuesOf(context).enabled;
    if (showing && !_wasShowing) {
      _recents = false;
      WidgetsBinding.instance.addPostFrameCallback((_) => _retryFeed());
    }
    _wasShowing = showing;
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _field.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// Puts the keyboard up, as a second tap on the tab does.
  void focusField() {
    if (_scroll.hasClients) _scroll.jumpTo(0);
    _focus.requestFocus();
  }

  /// Asks again for music to start from if there was none the last time,
  /// such as while there was no connection.
  void _retryFeed() {
    if (!mounted || _source == kSearchLibraryOnly) return;
    final feed = ref.read(homeDiscoveryFeedProvider);
    if (!feed.isLoading && _shelvesOf(feed.value).isEmpty) _refreshFeed();
  }

  void _refreshFeed() => ref.read(discoveryRefreshProvider.notifier).bump();

  void _onQueryChanged(String value) {
    final query = value.trim();
    final first = _query.trim().isEmpty;
    _debounce?.cancel();
    setState(() {
      _query = value;
      // The first letter is looked up at once, the next ones once the typing
      // pauses.
      if (query.isEmpty || first) _onlineQuery = query;
    });
    if (query.isEmpty || first) return;
    _debounce = Timer(const Duration(milliseconds: 260), () {
      if (mounted) setState(() => _onlineQuery = query);
    });
  }

  void _flushQuery() {
    _debounce?.cancel();
    final query = _query.trim();
    if (_onlineQuery != query) setState(() => _onlineQuery = query);
  }

  /// A search counts as made once it is sent from the keyboard or one of its
  /// results is used, not on every letter typed.
  void _remember() {
    _flushQuery();
    if (linkOf(_query) != null) return;
    ref.read(searchHistoryProvider.notifier).add(_query);
  }

  void _searchAgain(String search) {
    _focus.unfocus();
    _field.value = TextEditingValue(
      text: search,
      selection: TextSelection.collapsed(offset: search.length),
    );
    setState(() => _query = search);
    _remember();
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted) return;
    final search = searchFromClipboard(data?.text ?? '');
    if (search.isEmpty) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('Nothing to paste')));
      return;
    }
    _searchAgain(search);
  }

  Future<void> _identify() async {
    _focus.unfocus();
    final search = await openSongRecognition(context);
    if (mounted && search != null) _searchAgain(search);
  }

  /// Searches for [query], as another page asks.
  void lookFor(String query) => _searchAgain(query);

  /// Back to the page as it opens.
  void _reset() {
    _focus.unfocus();
    _field.clear();
    _onQueryChanged('');
    setState(() => _recents = false);
  }

  /// Where a search looks beside the library.
  String get _source {
    final extensions = ref
        .read(extensionControllerProvider)
        .enabledSearchExtensions;
    final online = ref.read(extensionChannelProvider).isSupported;
    final saved = ref.read(selectedSearchProviderIdProvider);
    if (saved == kSearchLibraryOnly ||
        saved == kSearchYtMusicOnline ||
        extensions.any((e) => e.id == saved)) {
      return saved!;
    }
    // YouTube Music without its extension.
    if (saved == 'ytmusic-spotiflac' && online) return kSearchYtMusicOnline;
    return automaticSearchSource(extensions, onlineSupported: online);
  }

  String _hint(String source, List<InstalledExtension> extensions) {
    if (source == kSearchYtMusicOnline) {
      return 'Search YouTube Music & library…';
    }
    final extension = extensions.where((e) => e.id == source).firstOrNull;
    if (extension == null) return 'Search tracks, artists, albums…';
    final own = extension.searchPlaceholder.trim();
    return own.isNotEmpty ? own : 'Search ${extension.displayName} & library…';
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: _query.isEmpty && !_recents,
    // Back leaves the search before it leaves the page.
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _reset();
    },
    child: NocBackdrop(
      child: MornyeType(
        child: Material(
          type: MaterialType.transparency,
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            // A tap beside the rows puts the last searches away.
            onTap: () {
              _focus.unfocus();
              if (_query.trim().isEmpty && _recents) {
                setState(() => _recents = false);
              }
            },
            child: Builder(builder: _page),
          ),
        ),
      ),
    ),
  );

  Widget _page(BuildContext context) {
    final inset = MediaQuery.paddingOf(context);
    ref.watch(extensionControllerProvider.select((s) => s.extensions));
    final extensions = ref
        .read(extensionControllerProvider)
        .enabledSearchExtensions;
    ref.watch(selectedSearchProviderIdProvider);
    final supported = ref.watch(extensionChannelProvider).isSupported;
    final source = _source;
    final online = source != kSearchLibraryOnly;
    final feed = online ? ref.watch(homeDiscoveryFeedProvider) : null;
    final shelves = _shelvesOf(feed?.value);
    final query = _query.trim();
    final link = linkOf(query);
    final browsing =
        query.isEmpty &&
        !_recents &&
        feed != null &&
        (shelves.isNotEmpty || feed.isLoading);
    return Stack(
      children: [
        RefreshIndicator.adaptive(
          edgeOffset: inset.top,
          // Only the music to start from has anything new to show.
          notificationPredicate: (scroll) => browsing && scroll.depth == 0,
          onRefresh: () {
            _refreshFeed();
            return ref.read(homeDiscoveryFeedProvider.future);
          },
          child: CustomScrollView(
            controller: _scroll,
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverToBoxAdapter(child: _titleRow(context, inset.top)),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    homeInset,
                    0,
                    homeInset,
                    8,
                  ),
                  child: SettingsSearchField(
                    controller: _field,
                    focusNode: _focus,
                    hint: _hint(source, extensions),
                    onChanged: _onQueryChanged,
                    onSubmitted: (_) => _remember(),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _FieldButton(
                          icon: CupertinoIcons.doc_on_clipboard,
                          label: 'Paste',
                          onPressed: _paste,
                        ),
                        if (supported)
                          _FieldButton(
                            icon: CupertinoIcons.mic,
                            label: 'Identify a song playing nearby',
                            onPressed: _identify,
                          ),
                        const SizedBox(width: 8),
                      ],
                    ),
                    leading: extensions.isEmpty && !supported
                        ? null
                        : _SourceButton(
                            source: source,
                            extensions: extensions,
                            onSelected: (source) {
                              unawaited(
                                ref
                                    .read(
                                      selectedSearchProviderIdProvider.notifier,
                                    )
                                    .select(source),
                              );
                              _flushQuery();
                            },
                          ),
                  ),
                ),
              ),
              if (link != null)
                online
                    ? LinkResults(link: link)
                    : const MornyeSearchMessage(
                        icon: CupertinoIcons.link,
                        title: 'Links open online',
                        message:
                            'Only your library is searched now. Choose '
                            'another source to open this link.',
                      )
              else if (query.isNotEmpty) ...[
                SliverToBoxAdapter(child: _categories()),
                SearchResults(
                  query: query,
                  onlineQuery: _onlineQuery.isEmpty ? query : _onlineQuery,
                  category: _category,
                  source: online ? source : null,
                  onPlayed: _remember,
                ),
              ] else if (!browsing)
                _RecentSearches(onSearch: _searchAgain)
              else if (shelves.isEmpty)
                const SliverToBoxAdapter(
                  child: MornyeSearchSkeleton(label: 'Finding music for you'),
                )
              else
                _Feed(shelves: shelves),
              SliverToBoxAdapter(child: SizedBox(height: inset.bottom + 24)),
            ],
          ),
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
                'Search',
                key: const ValueKey('search-title'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.headlineMedium
                    ?.copyWith(letterSpacing: -0.7),
              ),
            ),
          ),
          // Only while there is something in it; the Library keeps the way
          // to it.
          if (ref.watch(
            extensionControllerProvider.select(
              (state) => state.downloadQueue.isNotEmpty,
            ),
          ))
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: HomeRoundButton(
                CupertinoIcons.arrow_down,
                label: 'Download queue',
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const ExtensionDownloadsScreen(),
                  ),
                ),
              ),
            ),
          HomeProfileButton(onTap: widget.onOpenSettings),
        ],
      ),
    ),
  );

  Widget _categories() => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    padding: const EdgeInsets.symmetric(horizontal: homeInset, vertical: 8),
    child: Row(
      spacing: 8,
      children: [
        for (final category in SearchCategory.values)
          MornyeFilterChip(
            key: ValueKey('search-category-${category.name}'),
            label: category.label,
            selected: category == _category,
            onTap: () {
              setState(() => _category = category);
              _flushQuery();
            },
          ),
      ],
    ),
  );
}

class _FieldButton extends StatelessWidget {
  const _FieldButton({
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
    child: CupertinoButton(
      padding: EdgeInsets.zero,
      minimumSize: const Size(40, 48),
      onPressed: onPressed,
      child: Icon(
        icon,
        size: 20,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    ),
  );
}

/// The field's first button: the source that is asked, and a menu of the
/// others.
class _SourceButton extends StatelessWidget {
  const _SourceButton({
    required this.source,
    required this.extensions,
    required this.onSelected,
  });

  final String source;
  final List<InstalledExtension> extensions;
  final ValueChanged<String> onSelected;

  Widget _icon(BuildContext context, String id) => id == kSearchLibraryOnly
      ? Icon(
          CupertinoIcons.music_albums,
          size: 22,
          color: Theme.of(context).colorScheme.primary,
        )
      : ExtensionProviderIcon(
          extensionId: id,
          iconPath:
              extensions.where((e) => e.id == id).firstOrNull?.iconPath ?? '',
          size: 22,
        );

  Future<void> _choose(BuildContext context) async {
    final chosen = await showMornyeContextMenu<String>(
      context: context,
      builder: (menu) {
        MornyeMenuAction choice(String id, String name, {String? key}) =>
            MornyeMenuAction(
              key: ValueKey('search-source-${key ?? id}'),
              icon: null,
              leading: _icon(context, id),
              label: name,
              selected: id == source,
              onPressed: () => Navigator.of(menu).pop(id),
            );
        return MornyeContextMenu(
          dense: true,
          groups: [
            [
              for (final extension in extensions)
                choice(extension.id, extension.displayName),
              if (source == kSearchYtMusicOnline ||
                  !extensions.any(
                    (e) => e.id == 'ytmusic-spotiflac' || e.id == 'ytmusic',
                  ))
                choice(
                  kSearchYtMusicOnline,
                  'YouTube Music (Online)',
                  key: 'ytmusic-online',
                ),
            ],
            [choice(kSearchLibraryOnly, 'Library only', key: 'library')],
          ],
        );
      },
    );
    if (chosen != null) onSelected(chosen);
  }

  @override
  Widget build(BuildContext context) => MornyeMenuReturn(
    child: Builder(
      builder: (button) => Tooltip(
        message: 'Change search provider',
        child: CupertinoButton(
          key: const ValueKey('search-provider-dropdown'),
          padding: const EdgeInsetsDirectional.only(start: 16, end: 10),
          minimumSize: const Size(48, 48),
          onPressed: () => _choose(button),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _icon(context, source),
              const SizedBox(width: 4),
              Icon(
                CupertinoIcons.chevron_down,
                size: 11,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// The last searches, or what the page is for when there are none.
class _RecentSearches extends ConsumerWidget {
  const _RecentSearches({required this.onSearch});

  final ValueChanged<String> onSearch;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final searches = ref.watch(searchHistoryProvider);
    if (searches.isEmpty) {
      return const MornyeSearchMessage(
        icon: CupertinoIcons.search,
        title: 'Search your library',
        message: 'Find tracks, artists and albums.',
      );
    }
    final history = ref.read(searchHistoryProvider.notifier);
    return SliverList.list(
      children: [
        MornyeResultHeading(
          'Recent searches',
          action: 'Clear',
          onAction: history.clear,
        ),
        for (final search in searches)
          MornyeRecentRow(
            key: ValueKey(search),
            label: search,
            onTap: () => onSearch(search),
            onRemove: () => history.remove(search),
          ),
      ],
    );
  }
}

/// A shelf of music to start from.
typedef _Shelf = ({String title, List<ExtensionTrackResult> tracks});

/// The shelves of [feed], each song only in the first that has it.
List<_Shelf> _shelvesOf(ExtensionHomeFeed? feed) {
  if (feed == null) return const [];
  final artist = feed.becauseArtist;
  final seen = <String>{};
  final shelves = <_Shelf>[];
  for (final (title, tracks) in [
    ('Quick picks', feed.forYou),
    (
      artist.isEmpty ? 'More like this' : 'Because you listen to $artist',
      feed.becauseYouListenTo,
    ),
    ('Trending now', feed.trending),
    ('Fresh finds', feed.freshFinds),
  ]) {
    final fresh = [
      for (final track in tracks)
        if (track.isTrack && seen.add(track.uniqueKey)) track,
    ];
    if (fresh.isNotEmpty) shelves.add((title: title, tracks: fresh));
  }
  return shelves;
}

/// The first shelf as pages of rows, the others as covers side by side.
class _Feed extends ConsumerWidget {
  const _Feed({required this.shelves});

  final List<_Shelf> shelves;

  @override
  Widget build(BuildContext context, WidgetRef ref) => SliverList.builder(
    itemCount: shelves.length,
    itemBuilder: (context, index) {
      final (:title, :tracks) = shelves[index];
      return Padding(
        padding: const EdgeInsets.only(top: 16),
        child: HomeSection(
          title: title,
          child: index == 0
              ? MornyeQuickPicks(
                  itemCount: tracks.length,
                  itemBuilder: (context, index) => OnlineSongRow(
                    result: tracks[index],
                    queue: tracks,
                    margin: homeInset,
                  ),
                )
              : HomeShelf(
                  itemCount: tracks.length,
                  itemBuilder: (context, index) {
                    final track = tracks[index];
                    return HomeShelfTile(
                      artPath: track.coverUrl,
                      title: track.title,
                      subtitle: track.artist,
                      onTap: () => playOnlineExtensionTrack(
                        context,
                        ref,
                        track,
                        queue: tracks,
                      ),
                      onLongPress: (tile) =>
                          showOnlineSongMenu(tile, ref, track),
                    );
                  },
                ),
        ),
      );
    },
  );
}
