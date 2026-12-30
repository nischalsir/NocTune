// The Search tab, laid out as Mornye's two looks lay it out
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
import '../../core/kept_options.dart';
import '../../core/theme/app_look.dart';
import '../../core/theme/mornye_text_theme.dart';
import '../../core/tr.dart';
import '../../core/widgets/noc_backdrop.dart';
import '../../core/widgets/status_bar_shade.dart';
import '../../third_party/mornye/context_menu.dart';
import '../../third_party/mornye/material/app_icon_button.dart';
import '../../third_party/mornye/material/app_search_field.dart';
import '../../third_party/mornye/material/app_sliver_header.dart';
import '../../third_party/mornye/material/collection_tint.dart';
import '../../third_party/mornye/material/glyph_swap.dart';
import '../../third_party/mornye/material/loaded_sliver_fade_in.dart';
import '../../third_party/mornye/material/look_icon.dart';
import '../../third_party/mornye/material/page_state.dart';
import '../../third_party/mornye/material/steady_page_route.dart';
import '../../third_party/mornye/material/step_swap.dart';
import '../../third_party/mornye/search_rows.dart';
import '../../third_party/mornye/settings_rows.dart';
import '../../third_party/spotiflac/mornye_chrome.dart';
import '../extensions/download_options.dart';
import '../extensions/extension_controller.dart';
import '../extensions/extension_downloads_screen.dart';
import '../extensions/extension_models.dart';
import '../extensions/extension_provider_icon.dart';
import '../home/home_shelves.dart';
import '../home/taste_artists_shelf.dart';
import '../profile/profile_avatar.dart';
import '../recognition/song_recognition_page.dart';
import 'feed/explore.dart';
import 'feed/explore_host.dart';
import 'feed/feed_sections.dart';
import 'feed/feed_skeleton.dart';
import 'feed/feed_tone.dart' show feedCoverOf;
import 'link_results.dart';
import 'material_search.dart';
import 'online_results.dart';
import 'search_history.dart';
import 'search_results.dart';
import 'search_sleeves.dart';

/// Mornye-style search categories.
enum SearchCategory {
  all('All', 'all'),
  songs('Songs', 'tracks'),
  albums('Albums', 'albums'),
  artists('Artists', 'artists'),

  /// Only the library has these.
  playlists('Playlists', 'playlists');

  const SearchCategory(this._label, this.filterId);

  final String _label;
  String get label => tr(_label);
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
  late SearchCategory _category = ref
      .read(keptOptionsProvider)
      .named(DownloadOptions.searchTab, SearchCategory.values);

  /// Whether the last searches are shown in place of music to start from.
  bool _recents = false;

  /// The picture in front of the Material page, which colours all of it.
  final _front = ValueNotifier<String?>(null);
  late final _feedHost = ExploreHost(ref);

  /// The app's own suggestions as last laid out, and what they were made of.
  List<ExploreSection> _suggested = const [];
  Object? _suggestedFrom;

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
    _front.dispose();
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
    if (context.isMaterialLook && ref.read(feedSourceProvider) != null) {
      unawaited(ref.read(exploreProvider.notifier).fetch());
      return;
    }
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
  void _remember([String? cover]) {
    _flushQuery();
    if (linkOf(_query) != null) return;
    ref.read(searchHistoryProvider.notifier).add(_query, cover: cover);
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
        ..showSnackBar(SnackBar(content: Text(tr('Nothing to paste'))));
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
      return tr('Search YouTube Music & library…');
    }
    final extension = extensions.where((e) => e.id == source).firstOrNull;
    if (extension == null) return tr('Search tracks, artists, albums…');
    final own = extension.searchPlaceholder.trim();
    return own.isNotEmpty
        ? own
        : tr('Search {displayName} & library…', {
            'displayName': extension.displayName,
          });
  }

  @override
  Widget build(BuildContext context) {
    // Another extension's front page is read as soon as it is chosen.
    ref.listen(
      feedSourceProvider.select((source) => source?.id),
      (_, _) => _retryFeed(),
    );
    return _host(context);
  }

  Widget _host(BuildContext context) => PopScope(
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
            child: Builder(
              builder: context.isMaterialLook ? _materialPage : _page,
            ),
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
                          label: tr('Paste'),
                          onPressed: _paste,
                        ),
                        if (supported)
                          _FieldButton(
                            icon: CupertinoIcons.mic,
                            label: tr('Identify a song playing nearby'),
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
                            onSelected: _setSource,
                          ),
                  ),
                ),
              ),
              if (link != null)
                _linkResults(link, online: online)
              else if (query.isNotEmpty) ...[
                SliverToBoxAdapter(child: _categories()),
                _results(query, online ? source : null),
              ] else if (!browsing)
                _RecentSearches(onSearch: _searchAgain)
              else if (shelves.isEmpty)
                SliverToBoxAdapter(
                  child: MornyeSearchSkeleton(
                    label: tr('Finding music for you'),
                  ),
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

  /// The same page in the Material look: the front page of an extension, or
  /// the app's own suggestions, coloured by the picture in front of it.
  Widget _materialPage(BuildContext context) {
    ref.watch(extensionControllerProvider.select((s) => s.extensions));
    final extensions = ref
        .read(extensionControllerProvider)
        .enabledSearchExtensions;
    ref.watch(selectedSearchProviderIdProvider);
    final supported = ref.watch(extensionChannelProvider).isSupported;
    final source = _source;
    final online = source != kSearchLibraryOnly;
    final hasPage = online && ref.watch(feedSourceProvider) != null;
    final explore = hasPage ? ref.watch(exploreProvider) : const ExploreState();
    var sections = explore.sections;
    var loading =
        hasPage &&
        sections.isEmpty &&
        (explore.isLoading || (!explore.failed && explore.fetched == null));
    if (online && sections.isEmpty && !loading) {
      final suggested = ref.watch(homeDiscoveryFeedProvider);
      final from = (suggested.value, appLanguage);
      if (_suggestedFrom != from) {
        _suggestedFrom = from;
        _suggested = suggestedSections(suggested.value);
      }
      sections = _suggested;
      loading = sections.isEmpty && suggested.isLoading;
    }
    final query = _query.trim();
    final link = linkOf(query);
    final sleeves = ref.watch(
      keptOptionsProvider.select((options) => options.of(coverSearchOption)),
    );
    final using = query.isNotEmpty || _recents;
    // Under the sleeves the page stays as it rests.
    final resting = sleeves || !using;
    final failed = resting && explore.failed && sections.isEmpty && !loading;
    final showsFeed = resting && sections.isNotEmpty;
    final showsLoading = resting && loading;
    final field = _materialField(
      source,
      extensions,
      supported: supported,
      sleeves: sleeves,
      using: using,
    );
    final slivers = <Widget?>[
      AppSliverHeader.tabRoot(
        title: tr('Search'),
        actions: [
          if (ref.watch(
            extensionControllerProvider.select(
              (state) => state.downloadQueue.isNotEmpty,
            ),
          ))
            AppIconButton(
              icon: const LookIcon(Icons.download),
              tooltip: tr('Download queue'),
              onPressed: _openDownloads,
            ),
        ],
        titleTrailing: HomeProfileButton(onTap: widget.onOpenSettings),
      ),
      // The field.
      null,
      // The page dissolves between its pictures, the last searches and
      // the results.
      LoadedSliverFadeIn(
        key: const ValueKey('search-stage'),
        loading: false,
        stage: (resting, showsFeed, showsLoading, link != null),
        sliver: SliverMainAxisGroup(
          slivers: [
            if (failed)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.all(feedEdge),
                  child: PageState(
                    inline: true,
                    failure: true,
                    icon: Icons.error_outline,
                    title: tr("Couldn't load the feed"),
                    action: PageStateAction.retry(
                      onPressed: () => unawaited(_readFeedAgain()),
                    ),
                  ),
                ),
              ),
            if (!resting && link != null)
              _linkResults(link, online: online)
            else if (!resting && query.isNotEmpty) ...[
              SliverToBoxAdapter(
                child: SearchCategoryPills(
                  selected: _category,
                  onSelected: _setCategory,
                ),
              ),
              _results(query, online ? source : null),
            ] else if (showsFeed)
              FeedSectionsSliver(
                sections: sections,
                host: _feedHost,
                edge: feedEdge,
                onFront: (item) =>
                    _front.value = item == null ? null : feedCoverOf(item),
              )
            else if (showsLoading)
              SliverToBoxAdapter(
                child: Semantics(
                  label: tr('Finding music for you'),
                  child: const FeedSkeleton(edge: feedEdge),
                ),
              )
            else if (_recents ||
                ref.watch(
                  searchHistoryProvider.select((past) => past.isNotEmpty),
                ))
              sleeves
                  ? SliverToBoxAdapter(
                      child: SearchHistorySleeves(
                        onSearch: _searchAgain,
                        standing: true,
                      ),
                    )
                  : RecentSearchRows(onSearch: _searchAgain)
            else if (!failed)
              MornyeSearchMessage(
                icon: Icons.search,
                title: tr('Search your library'),
                message: tr('Find tracks, artists and albums.'),
              ),
          ],
        ),
      ),
      SliverToBoxAdapter(
        child: SizedBox(height: MediaQuery.paddingOf(context).bottom + 24),
      ),
    ];
    final page = RefreshIndicator(
      edgeOffset: MediaQuery.paddingOf(context).top + kToolbarHeight,
      // Only the front page has anything new to show.
      notificationPredicate: (scroll) =>
          (showsFeed || failed) && !(sleeves && using) && scroll.depth == 0,
      onRefresh: _readFeedAgain,
      child: sleeves
          ? SearchSleeves(
              active: using,
              query: query,
              onlineQuery: _onlineQuery.isEmpty ? query : _onlineQuery,
              category: _category,
              source: online ? source : null,
              focus: _focus,
              scroll: _scroll,
              idle: slivers,
              field: field,
              link: link == null ? null : _linkResults(link, online: online),
              onCategory: _setCategory,
              onSearch: _searchAgain,
              onSource: _setSource,
              onPaste: _paste,
              onUsed: _remember,
            )
          : CustomScrollView(
              controller: _scroll,
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                for (final sliver in slivers)
                  sliver ??
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: feedEdge,
                            vertical: 8,
                          ),
                          child: field,
                        ),
                      ),
              ],
            ),
    );
    return ValueListenableBuilder(
      valueListenable: _front,
      child: page,
      builder: (context, cover, child) =>
          CollectionTint(
            source: showsFeed && !(sleeves && using) ? cover : null,
            child: child!,
          ),
    );
  }

  Future<void> _readFeedAgain() async {
    if (ref.read(feedSourceProvider) != null) {
      await ref.read(exploreProvider.notifier).fetch(again: true);
      if (!mounted || ref.read(exploreProvider).sections.isNotEmpty) return;
    }
    _refreshFeed();
    await ref.read(homeDiscoveryFeedProvider.future);
  }

  Widget _materialField(
    String source,
    List<InstalledExtension> extensions, {
    required bool supported,
    required bool sleeves,
    required bool using,
  }) => ListenableBuilder(
    listenable: _focus,
    builder: (context, _) {
      final hasText = _query.isNotEmpty;
      final focused = _focus.hasFocus;
      final sources = extensions.isEmpty && !supported
          ? null
          : _SourceButton(
              source: source,
              extensions: extensions,
              onSelected: _setSource,
            );
      return AppSearchField(
        controller: _field,
        focusNode: _focus,
        hintText: _hint(source, extensions),
        clearTooltip: tr('Clear'),
        onClear: _clearField,
        onChanged: _onQueryChanged,
        onSubmitted: (_) => _remember(),
        prefixIcon: !sleeves
            ? sources
            : GlyphSwap(
                value: using,
                child: using
                    ? AppIconButton(
                        icon: const LookIcon(Icons.arrow_back),
                        tooltip: MaterialLocalizations.of(
                          context,
                        ).backButtonTooltip,
                        onPressed: _reset,
                      )
                    : const LookIcon(Icons.search),
              ),
        suffixIcon: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Focus and typing trade the buttons in place.
            StepSwap(
              value: (hasText, focused),
              step: 0,
              alignment: AlignmentDirectional.centerEnd,
              child: hasText
                  ? const SizedBox.shrink()
                  // The sleeves have Paste under them.
                  : using && sleeves
                  ? const SizedBox.shrink()
                  : focused
                  ? AppIconButton(
                      icon: const LookIcon(Icons.paste),
                      tooltip: tr('Paste'),
                      onPressed: _paste,
                    )
                  : const FeedSourceButton(),
            ),
            GlyphSwap(
              value: hasText,
              child: hasText
                  ? AppIconButton(
                      icon: const LookIcon(Icons.clear),
                      tooltip: tr('Clear'),
                      onPressed: _clearField,
                    )
                  : supported
                  ? AppIconButton(
                      icon: const LookIcon(Icons.mic),
                      tooltip: tr('Identify a song playing nearby'),
                      onPressed: _identify,
                    )
                  : const SizedBox.shrink(),
            ),
            if (sleeves) ?sources,
          ],
        ),
      );
    },
  );

  void _clearField() {
    _field.clear();
    _onQueryChanged('');
    // An empty field, ready for other words.
    if (ref.read(keptOptionsProvider).of(coverSearchOption)) {
      _focus.requestFocus();
      setState(() => _recents = true);
    }
  }

  void _setSource(String source) {
    unawaited(
      ref.read(selectedSearchProviderIdProvider.notifier).select(source),
    );
    _flushQuery();
  }

  void _setCategory(SearchCategory category) {
    setState(() => _category = category);
    _flushQuery();
  }

  void _openDownloads() => Navigator.of(context).push(
    SteadyPageRoute<void>(builder: (_) => const ExtensionDownloadsScreen()),
  );

  Widget _linkResults(String link, {required bool online}) => online
      ? LinkResults(link: link)
      : MornyeSearchMessage(
          icon: CupertinoIcons.link,
          title: tr('Links open online'),
          message: tr(
            'Only your library is searched now. Choose '
            'another source to open this link.',
          ),
        );

  Widget _results(String query, String? source) => SearchResults(
    query: query,
    onlineQuery: _onlineQuery.isEmpty ? query : _onlineQuery,
    category: _category,
    source: source,
    onPlayed: _remember,
  );

  Widget _titleRow(BuildContext context, double top) => Padding(
    // The picture has 6 of its own around it.
    padding: EdgeInsetsDirectional.fromSTEB(
      homeInset,
      top + 6,
      homeInset - 6,
      16,
    ),
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                tr('Search'),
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
              padding: const EdgeInsetsDirectional.only(end: 6),
              child: HomeRoundButton(
                CupertinoIcons.arrow_down,
                label: tr('Download queue'),
                onTap: _openDownloads,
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
            onTap: () => _setCategory(category),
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
      child: LookIcon(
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
      ? LookIcon(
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
                  tr('YouTube Music (Online)'),
                  key: 'ytmusic-online',
                ),
            ],
            [choice(kSearchLibraryOnly, tr('Library only'), key: 'library')],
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
        message: tr('Change search provider'),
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
              LookIcon(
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
      return MornyeSearchMessage(
        icon: CupertinoIcons.search,
        title: tr('Search your library'),
        message: tr('Find tracks, artists and albums.'),
      );
    }
    final history = ref.read(searchHistoryProvider.notifier);
    return SliverList.list(
      children: [
        MornyeResultHeading(
          tr('Recent searches'),
          action: tr('Clear'),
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
    (tr('Quick picks'), feed.forYou),
    (
      artist.isEmpty
          ? tr('More like this')
          : tr('Because you listen to {artist}', {'artist': artist}),
      feed.becauseYouListenTo,
    ),
    (tr('Trending now'), feed.trending),
    (tr('Fresh finds'), feed.freshFinds),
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
