// From Mornye (lib/screens/home_tab_search_sleeves.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune: the library's own
// matches stand before what the online source found, songs play whole, and
// the last searches stand in for the pages opened last.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/format.dart';
import '../../core/kept_options.dart';
import '../../core/tr.dart';
import '../../data/models/track.dart';
import '../../data/repositories/library_repository.dart';
import '../../third_party/mornye/material/app_icon_button.dart';
import '../../third_party/mornye/material/cover_palette.dart';
import '../../third_party/mornye/material/expressive_button.dart';
import '../../third_party/mornye/material/expressive_pressable.dart';
import '../../third_party/mornye/material/field_travel.dart';
import '../../third_party/mornye/material/loaded_sliver_fade_in.dart';
import '../../third_party/mornye/material/loading_shape.dart';
import '../../third_party/mornye/material/material_layer.dart';
import '../../third_party/mornye/material/page_state.dart';
import '../../third_party/mornye/material/scroll_edge_fade.dart';
import '../../third_party/mornye/material/sleeve_button.dart';
import '../../third_party/mornye/material/sleeve_face.dart';
import '../../third_party/mornye/material/sleeve_stack.dart';
import '../../third_party/mornye/material/sleeve_tone.dart';
import '../../third_party/mornye/material/steady_page_route.dart';
import '../../third_party/mornye/search_sort.dart';
import '../extensions/download_format_picker.dart';
import '../extensions/extension_actions.dart';
import '../extensions/extension_controller.dart';
import '../extensions/extension_models.dart';
import '../home/taste_artists_shelf.dart'
    show downloadSuggestedTrack, playOnlineExtensionTrack;
import '../library/collection_actions.dart';
import '../library/collection_screen.dart';
import '../library/cover_viewer.dart';
import '../library/playlist_import.dart';
import '../library/track_menu.dart';
import '../playback/playing_track_menu.dart';
import '../settings/settings_actions.dart' show confirmSetting;
import 'material_search.dart' show SearchCategoryPills;
import 'online_results.dart';
import 'search_history.dart';
import 'search_results.dart';
import 'search_screen.dart' show SearchCategory;

/// Whether Search shows what it finds as a stack of covers in the Material
/// look.
const coverSearchOption = KeptOption('cover_search', false);

/// Whether it was said that several songs can be taken in one stroke.
const _strokeHintSeen = KeptOption('search_stroke_hint_seen', false);

/// What stands under the field while Search is in use.
enum _SleeveStage { idle, history, link, searching, answers, empty, error }

/// One thing a search found, in the stack.
class _SleeveEntry {
  const _SleeveEntry(
    this.id, {
    required this.title,
    this.subtitle = '',
    this.cover,
    this.icon = Icons.music_note,
    this.local,
    this.online,
    this.onOpen,
    this.action = SleeveAction.open,
    this.opens = true,
  });

  final String id;
  final String title;
  final String subtitle;
  final String? cover;
  final IconData icon;

  /// The song, of the library or found online.
  final Track? local;
  final ExtensionTrackResult? online;

  /// The page of an artist, an album or a playlist, or what a sleeve that
  /// stands for no single thing does.
  final VoidCallback? onOpen;
  final SleeveAction action;

  /// Whether it can stand open.
  final bool opens;

  bool get isSong => local != null || online != null;

  _SleeveEntry renamed(String id) => _SleeveEntry(
    id,
    title: title,
    subtitle: subtitle,
    cover: cover,
    icon: icon,
    local: local,
    online: online,
    onOpen: onOpen,
    action: action,
    opens: opens,
  );
}

const double _sleeveClosed = 76;
const double _sleeveOpened = 330;
const double _sleeveOpenedTyping = 206;
const double _sleeveHistory = 49;
const double _sleeveSpine = 82;

/// The narrowest pane whose sleeves stand beside each other.
const double _sleevesAcrossMinWidth = 700;

/// Whether the sleeves stand side by side, as records on a shelf. A screen
/// held upright has more room to stack them down.
bool _sleevesAcross(BuildContext context, double width) {
  if (width < _sleevesAcrossMinWidth) return false;
  final screen = MediaQuery.sizeOf(context);
  return screen.height <= screen.width && screen.height >= 600;
}

double _bottomInset(BuildContext context) =>
    MediaQuery.paddingOf(context).bottom;

/// Search as a page that opens over its feed: the field rises to the top, and
/// under it stand the last searches, or what was found.
class SearchSleeves extends ConsumerStatefulWidget {
  const SearchSleeves({
    super.key,
    required this.active,
    required this.query,
    required this.onlineQuery,
    required this.category,
    required this.source,
    required this.focus,
    required this.scroll,
    required this.idle,
    required this.field,
    required this.link,
    required this.onCategory,
    required this.onSearch,
    required this.onSource,
    required this.onPaste,
    required this.onUsed,
  });

  /// Whether Search is in use.
  final bool active;
  final String query;
  final String onlineQuery;
  final SearchCategory category;

  /// The online source to ask, or null to search the library alone.
  final String? source;
  final FocusNode focus;
  final ScrollController scroll;

  /// The slivers of the page at rest. Null stands for the field.
  final List<Widget?> idle;
  final Widget field;

  /// What a typed link leads to, as a sliver.
  final Widget? link;
  final ValueChanged<SearchCategory> onCategory;
  final ValueChanged<String> onSearch;

  /// Looks at another extension.
  final ValueChanged<String> onSource;
  final VoidCallback onPaste;

  /// Told the cover of a result when it is used.
  final ValueChanged<String?> onUsed;

  @override
  ConsumerState<SearchSleeves> createState() => _SearchSleevesState();
}

class _SearchSleevesState extends ConsumerState<SearchSleeves>
    with TickerProviderStateMixin {
  final _fieldKey = GlobalKey(debugLabel: 'search-sleeves-field');
  final _chipsKey = GlobalKey(debugLabel: 'search-sleeves-chips');
  final _finder = SearchFinder();

  /// Takes the field from where it was to where it is now.
  late final _travel = AnimationController(
    vsync: SteadyStartTicks(this),
    value: 1,
  );
  Rect? _travelFrom;
  double _fieldHeight = 56;

  /// 1 while Search is in use; falls to 0 as its page leaves.
  late final _shown = AnimationController(
    vsync: SteadyStartTicks(this),
    value: _active ? 1 : 0,
    duration: const Duration(milliseconds: 220),
  )..addStatusListener(_onShown);

  /// The sleeve that stands open; the first one until another is chosen.
  String? _open;
  int _openIndex = -1;
  Object? _batch;
  List<_SleeveEntry> _entries = const [];
  List<String> _ids = const [];

  /// How many of the sleeves are songs that can be downloaded.
  int _songs = 0;
  Object? _error;

  /// The page as it was when Search was left.
  Widget? _leaving;
  double _leavingChipHeight = 0;
  Widget? _body;

  /// What [_body] took the place of, while it fades away under it.
  Widget? _former;
  _SleeveStage? _bodyStage;
  int _bodies = 0;
  late final _swap = AnimationController(
    vsync: this,
    value: 1,
    duration: const Duration(milliseconds: 180),
  )..addStatusListener(_onSwapped);

  Timer? _hint;
  _SleeveStage _stage = _SleeveStage.idle;

  bool get _active => widget.active;
  bool get _still =>
      MaterialMotionScope.reduced(context) ||
      !TickerMode.valuesOf(context).enabled;

  @override
  void initState() {
    super.initState();
    widget.focus.addListener(_onFocus);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still = _still;
    if (_former != null && (still || !loadedFadeEnabled(context))) {
      _finishSwap();
    }
    if (!still) return;
    if (_travel.isAnimating) _travel.value = 1;
    if (_leaving != null) {
      _leaving = null;
      _shown.value = 0;
    }
  }

  /// The open sleeve makes room for the keyboard.
  void _onFocus() {
    if (!mounted || !_active) return;
    if (!widget.focus.hasFocus) _offerStroke();
    setState(() {});
  }

  @override
  void didUpdateWidget(SearchSleeves oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active == _active) return;
    if (FieldTravel.shownOf(_fieldKey) case final from?) {
      _travelFrom = from;
      _fieldHeight = from.height;
      if (_still) {
        _travel.value = 1;
      } else {
        _travel.value = 0;
        unawaited(
          _travel.animateTo(
            1,
            duration: MotionPace.duration(const Duration(milliseconds: 440)),
            curve: Curves.easeOutQuint,
          ),
        );
      }
    }
    if (_active) {
      _leaving = null;
      _shown.value = 1;
      return;
    }
    _finishSwap();
    _leaving = _body;
    _body = null;
    _batch = null;
    _songs = 0;
    _open = null;
    _hint?.cancel();
    if (_still) {
      _shown.value = 0;
      _leaving = null;
    } else {
      // Retire the controls immediately, but leave the stack where it stood.
      final chips = _chipsKey.currentContext?.findRenderObject();
      _leavingChipHeight = chips is RenderBox && chips.hasSize
          ? chips.size.height
          : 0;
      unawaited(_shown.reverse());
    }
  }

  @override
  void dispose() {
    widget.focus.removeListener(_onFocus);
    _hint?.cancel();
    _travel.dispose();
    _shown.dispose();
    _swap.dispose();
    super.dispose();
  }

  void _onShown(AnimationStatus status) {
    if (status == AnimationStatus.dismissed && _leaving != null) {
      setState(() => _leaving = null);
    }
  }

  void _onSwapped(AnimationStatus status) {
    if (status.isCompleted && _former != null && mounted) {
      setState(() => _former = null);
    }
  }

  void _finishSwap() {
    if (_former == null) return;
    _former = null;
    _swap.value = 1;
  }

  /// What one stage showed fades away as the next one comes in.
  void _followStage() {
    if (!_active) {
      _bodyStage = null;
      return;
    }
    if (_bodyStage == _stage) return;
    _bodyStage = _stage;
    _bodies++;
    _former = !_still && loadedFadeEnabled(context) ? _body : null;
    if (_former != null) {
      _swap.duration = MotionPace.duration(const Duration(milliseconds: 180));
      unawaited(_swap.forward(from: 0));
    } else {
      _swap.value = 1;
    }
  }

  // What was found.

  void _readAnswers() {
    void nothing(_SleeveStage stage) {
      _stage = stage;
      _entries = const [];
      _ids = const [];
      _songs = 0;
      _openIndex = -1;
    }

    if (!_active) return nothing(_SleeveStage.idle);
    if (widget.link != null) return nothing(_SleeveStage.link);
    if (widget.query.isEmpty) return nothing(_SleeveStage.history);
    final SearchSleeves(:query, :category, :source) = widget;
    final found = _finder.find(
      ref,
      query: query,
      onlineQuery: widget.onlineQuery,
      category: category,
      source: source,
    );
    _error = found.error;
    if (!found.hasLocal && !found.hasOnline) {
      return nothing(
        found.loading
            ? _SleeveStage.searching
            : found.error != null
            ? _SleeveStage.error
            : _SleeveStage.empty,
      );
    }
    _stage = _SleeveStage.answers;
    final seen = <String, int>{};
    _entries = [
      for (final entry in _entriesOf(found))
        // A source may list one thing twice.
        if (seen.update(entry.id, (n) => n + 1, ifAbsent: () => 0) case final n)
          n == 0 ? entry : entry.renamed('${entry.id}#$n'),
    ];
    _ids = [for (final entry in _entries) entry.id];
    _songs = _entries.where((entry) => entry.online != null).length;
    final batch = (query, category, source, _finder.sort);
    if (_batch != batch) {
      _batch = batch;
      _open = null;
      _offerStroke();
    }
    // Until one is chosen the first stays open, whatever else comes in.
    final chosen = _open == null ? -1 : _ids.indexOf(_open!);
    _openIndex = chosen >= 0
        ? chosen
        : _entries.indexWhere((entry) => entry.opens);
  }

  List<_SleeveEntry> _entriesOf(SearchFound found) {
    // The songs would push everything else out of reach.
    const first = 10;
    final others = _collectionsOf(found);
    final names = {
      for (final track in found.songs) _name(track.title, track.artist),
    };
    final songs = [
      for (final track in found.songs)
        _SleeveEntry(
          'local:${track.id}',
          title: track.title,
          subtitle: track.displayArtist,
          cover: track.artPath,
          local: track,
        ),
      for (final song in found.onlineSongs)
        // The library's own copy stands for both.
        if (!names.contains(_name(song.title, song.artist)))
          _SleeveEntry(
            'song:${song.uniqueKey}',
            title: song.title,
            subtitle: song.artist.isNotEmpty ? song.artist : song.providerName,
            cover: song.coverUrl,
            online: song,
          ),
    ];
    final short =
        others.isNotEmpty &&
        songs.length > first + 2 &&
        widget.category != SearchCategory.songs;
    return [
      ...short ? songs.take(first) : songs,
      if (short)
        _SleeveEntry(
          'songs',
          title: tr('Show all songs'),
          icon: Icons.queue_music,
          opens: false,
          onOpen: () => widget.onCategory(SearchCategory.songs),
        ),
      ...others,
      // What the library has still stands without a connection.
      if (found.error != null)
        _SleeveEntry(
          'error',
          title: tr('Search unavailable'),
          icon: Icons.cloud_off,
          action: SleeveAction.retry,
          opens: false,
          onOpen: () =>
              ref.invalidate(extensionFilteredSearchProvider(found.request)),
        ),
    ];
  }

  static String _name(String title, String? artist) =>
      '$title\n${artist ?? ''}'.toLowerCase();

  List<_SleeveEntry> _collectionsOf(SearchFound found) {
    void open(Widget page, String? cover) {
      widget.onUsed(cover);
      unawaited(
        Navigator.of(context).push(SteadyPageRoute<void>(builder: (_) => page)),
      );
    }

    _SleeveEntry group(TrackGroup group, String name, Track track) {
      final artist = group == TrackGroup.artist;
      return _SleeveEntry(
        '${group.name}:$name',
        title: name,
        subtitle: artist
            ? tr('Artist')
            : tr('Album · {displayArtist}', {
                'displayArtist': track.displayArtist,
              }),
        cover: track.artPath,
        icon: artist ? Icons.person : Icons.album,
        onOpen: () => open(
          GroupScreen(group: group, name: name, artPath: track.artPath),
          track.artPath,
        ),
      );
    }

    _SleeveEntry online(ExtensionTrackResult item) => _SleeveEntry(
      '${item.itemType}:${item.uniqueKey}',
      title: item.title,
      subtitle: [
        if (item.isArtist)
          tr('Artist')
        else ...[
          item.isPlaylist ? tr('Playlist') : tr('Album'),
          if (item.artist.isNotEmpty) item.artist,
        ],
      ].join(' · '),
      cover: item.coverUrl,
      icon: item.isArtist
          ? Icons.person
          : item.isPlaylist
          ? Icons.playlist_play
          : Icons.album,
      onOpen: () {
        widget.onUsed(item.coverUrl);
        openOnlineCollection(context, item);
      },
    );

    return [
      for (final MapEntry(key: name, value: track) in found.artists.entries)
        group(TrackGroup.artist, name, track),
      for (final MapEntry(key: name, value: track) in found.albums.entries)
        group(TrackGroup.album, name, track),
      for (final playlist in found.playlists)
        _SleeveEntry(
          'playlist:${playlist.id}',
          title: playlist.name,
          subtitle: tr('Playlist · {songCount}', {
            'songCount': songCount(playlist.trackCount),
          }),
          cover: playlist.cover,
          icon: Icons.playlist_play,
          onOpen: () =>
              open(PlaylistScreen(playlist: playlist), playlist.cover),
        ),
      for (final playlist in found.smartPlaylists)
        _SleeveEntry(
          'smart:${playlist.name}',
          title: playlist.name,
          subtitle: tr('Smart playlist'),
          icon: Icons.auto_awesome,
          onOpen: () => open(SmartPlaylistScreen(playlist: playlist), null),
        ),
      ...found.onlineArtists.map(online),
      ...found.onlineAlbums.map(online),
    ];
  }

  void _choose(int index) {
    if (index < 0 || index >= _entries.length) return;
    final entry = _entries[index];
    widget.focus.unfocus();
    if (!entry.opens || index == _openIndex) return entry.onOpen?.call();
    setState(() {
      _openIndex = index;
      _open = entry.id;
    });
  }

  bool _canTake(int index) {
    final song = _entries[index].online;
    if (song == null) return false;
    final downloads = ref.read(extensionControllerProvider);
    return !downloads.downloadingKeys.contains(song.uniqueKey) &&
        !downloads.downloadedPaths.containsKey(song.uniqueKey);
  }

  void _take(List<int> indexes) {
    final songs = [for (final i in indexes) _entries[i].online!];
    ref.read(keptOptionsProvider.notifier).set(_strokeHintSeen, true);
    widget.onUsed(songs.first.coverUrl);
    unawaited(
      songs.length == 1
          ? downloadSuggestedTrack(context, ref, songs.single)
          : _downloadAll(songs),
    );
  }

  Future<void> _downloadAll(List<ExtensionTrackResult> songs) async {
    final messenger = ScaffoldMessenger.of(context);
    final downloads = ref.read(extensionControllerProvider.notifier);
    final selection = await showExtensionDownloadPicker(
      context,
      ref,
      title: songCount(songs.length),
      artist: widget.query,
      coverUrl: songs.first.coverUrl,
      recommendedProviderId: songs.first.providerId,
    );
    if (selection == null) return;
    final saved = await Future.wait([
      for (final song in songs)
        downloads
            .downloadTrack(
              song,
              providerId: selection.providerId,
              quality: selection.qualityId,
            )
            // Its sleeve says that it failed.
            .then((path) => path != null, onError: (Object _) => false),
    ]);
    if (!messenger.mounted) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            tr('Downloaded {downloaded} of {tracks} tracks to library.', {
              'downloaded': saved.where((done) => done).length,
              'tracks': songs.length,
            }),
          ),
        ),
      );
  }

  /// Says once that several songs can be taken in one stroke.
  void _offerStroke() {
    if (_songs < 4 || ref.read(keptOptionsProvider).of(_strokeHintSeen)) {
      return;
    }
    _hint?.cancel();
    _hint = Timer(const Duration(milliseconds: 1600), () {
      if (!mounted || _stage != _SleeveStage.answers) return;
      if (widget.focus.hasFocus ||
          !TickerMode.getValuesNotifier(context).value.enabled) {
        return;
      }
      ref.read(keptOptionsProvider.notifier).set(_strokeHintSeen, true);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(tr('Hold a song and slide to download several')),
          ),
        );
    });
  }

  void _menuOf(int index) {
    final entry = _entries[index];
    if (entry.local case final track?) {
      unawaited(showTrackMenu(context, ref, track));
    } else if (entry.online case final song?) {
      unawaited(
        showOnlineSongMenu(
          context,
          ref,
          song,
          onPlayed: () => widget.onUsed(entry.cover),
        ),
      );
    } else if (entry.cover?.isNotEmpty ?? false) {
      unawaited(
        openCoverViewer(context, cover: entry.cover, title: entry.title),
      );
    }
  }

  /// Plays a song of the library, with the others that were found after it.
  void _playLocal(Track track) {
    final songs = [for (final entry in _entries) ?entry.local];
    ref
        .read(audioHandlerProvider)
        .playTracks(songs, initialIndex: songs.indexOf(track));
  }

  // The page.

  @override
  Widget build(BuildContext context) {
    _readAnswers();
    _followStage();
    ({double width, Widget page})? made;
    return LayoutBuilder(
      builder: (context, box) {
        // A keyboard on its way changes the height on every frame, which
        // asks for nothing new here.
        final width = box.maxWidth;
        if (made?.width != width) {
          made = (width: width, page: _compose(width));
        }
        return made!.page;
      },
    );
  }

  bool _across(double width) => _sleevesAcross(context, width);

  Widget _compose(double width) {
    final active = _active;
    if (active) _body = _buildBody(width);
    final body = active ? _body : _leaving;
    return Stack(
      fit: StackFit.expand,
      children: [
        ExcludeSemantics(
          excluding: active,
          child: IgnorePointer(ignoring: active, child: _buildIdle()),
        ),
        if (body != null) _buildLayer(width, body, active: active),
      ],
    );
  }

  Widget _buildIdle() {
    final active = _active;
    return CustomScrollView(
      controller: widget.scroll,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        for (final sliver in widget.idle)
          if (sliver == null)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                child: active ? SizedBox(height: _fieldHeight) : _buildField(),
              ),
            )
          else
            SliverAnimatedOpacity(
              opacity: active ? 0 : 1,
              duration: _still
                  ? Duration.zero
                  : MotionPace.duration(const Duration(milliseconds: 200)),
              // Its own motion rests while the sleeves cover it. Not the whole
              // page is kept from the focus: the field has it as it leaves.
              sliver: ExcludeFocus(
                excluding: active,
                child: TickerMode(enabled: !active, child: sliver),
              ),
            ),
      ],
    );
  }

  Widget _buildField() => FieldTravel(
    key: _fieldKey,
    from: _travelFrom,
    travel: _travel,
    child: widget.field,
  );

  /// The cover whose colour the chips take.
  String? get _openCover => _openIndex < 0 ? null : _entries[_openIndex].cover;

  /// One stage under the field. The same boxes hold it while it fades away,
  /// so its sleeves stay as they stood.
  Widget _bodyLayer(
    Widget body,
    int id, {
    required bool shown,
    bool active = false,
  }) => IgnorePointer(
    key: ValueKey(id),
    ignoring: !shown,
    child: ExcludeSemantics(
      excluding: !shown,
      child: ExcludeFocus(
        excluding: !shown,
        child: FadeTransition(
          opacity: shown ? kAlwaysCompleteAnimation : ReverseAnimation(_swap),
          child: TickerMode(enabled: active, child: body),
        ),
      ),
    ),
  );

  Widget _buildLayer(double width, Widget body, {required bool active}) {
    final top = MediaQuery.paddingOf(context).top + 8;
    final wide = _across(width);
    final side = wide ? 24.0 : 16.0;
    final field = active ? _buildField() : SizedBox(height: _fieldHeight);
    final controls = _chips;
    final chips = controls != null
        ? _FollowTone(cover: _openCover, child: controls)
        : !active && _leavingChipHeight > 0
        ? SizedBox(height: _leavingChipHeight)
        : null;
    // A row for both once the chips keep most of it.
    final beside = wide || width >= 640;
    final leaves = IgnorePointer(
      ignoring: !active,
      child: AnimatedBuilder(
        animation: _shown,
        builder: (context, child) => Opacity(
          opacity: _shown.value,
          child: Transform.translate(
            offset: Offset(0, (1 - _shown.value) * 40),
            child: child,
          ),
        ),
        child: ExcludeSemantics(
          excluding: !active,
          child: ExcludeFocus(
            excluding: !active,
            child: Stack(
              fit: StackFit.expand,
              clipBehavior: Clip.none,
              children: [
                if (_former case final former?)
                  _bodyLayer(former, _bodies - 1, shown: false),
                _bodyLayer(body, _bodies, shown: true, active: active),
              ],
            ),
          ),
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(height: top),
        if (beside)
          Padding(
            padding: EdgeInsets.symmetric(horizontal: side),
            child: Row(
              spacing: 16,
              children: [
                SizedBox(
                  width: math.min(
                    480,
                    chips != null ? width * .42 : width * .6,
                  ),
                  child: field,
                ),
                if (chips != null) Expanded(child: chips),
              ],
            ),
          )
        else ...[
          Padding(
            padding: EdgeInsets.symmetric(horizontal: side),
            child: field,
          ),
          if (chips != null) ...[const SizedBox(height: 10), chips],
        ],
        SizedBox(height: wide ? 20 : 12),
        Expanded(child: leaves),
      ],
    );
  }

  /// The kinds of result, and Sort.
  Widget? get _chips {
    if (!_active ||
        _stage == _SleeveStage.history ||
        _stage == _SleeveStage.link) {
      return null;
    }
    final sorted = _finder.sort != SearchSort.defaultOrder;
    return Row(
      key: _chipsKey,
      children: [
        // As tall as Sort, so nothing moves when that joins.
        const SizedBox(height: 48),
        Expanded(
          child: ScrollEdgeFade(
            axis: Axis.horizontal,
            size: 28,
            fadeContent: true,
            leading: true,
            child: SearchCategoryPills(
              selected: widget.category,
              onSelected: widget.onCategory,
            ),
          ),
        ),
        if (_entries.length > 1)
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 8),
            child: AppIconButton(
              icon: const Icon(Icons.sort),
              isSelected: sorted,
              tooltip: sorted ? _finder.sort.label : tr('Sort results'),
              onPressed: () async {
                if (await _finder.chooseSort(context) && mounted) {
                  setState(() {});
                }
              },
            ),
          ),
      ],
    );
  }

  Widget _buildBody(double width) => switch (_stage) {
    _SleeveStage.idle => const SizedBox.shrink(),
    _SleeveStage.link => CustomScrollView(
      slivers: [
        ?widget.link,
        SliverToBoxAdapter(child: SizedBox(height: _bottomInset(context) + 24)),
      ],
    ),
    _SleeveStage.history => _buildHistory(width),
    _SleeveStage.searching => Align(
      alignment: const Alignment(0, -.5),
      child: _Arriving(
        child: AppLoadingIndicator(
          size: _across(width) ? 168 : 132,
          color: Theme.of(context).colorScheme.primary,
          semanticLabel: tr('Searching…'),
        ),
      ),
    ),
    _SleeveStage.answers => _buildAnswers(width),
    _SleeveStage.empty => _buildEmpty(),
    _SleeveStage.error => SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(16, 8, 16, _bottomInset(context) + 16),
      child: PageState(
        icon: Icons.cloud_off,
        failure: true,
        inline: true,
        title: tr('Search unavailable'),
        message: extensionError(_error ?? ''),
        action: PageStateAction.retry(
          onPressed: () => ref.invalidate(extensionFilteredSearchProvider),
        ),
      ),
    ),
  };

  /// Nothing by that name, and the other extensions that could know it.
  Widget _buildEmpty() {
    final SearchSleeves(:query, :category, :source) = widget;
    final others = [
      if (source != null && category != SearchCategory.playlists)
        ...ref
            .read(extensionControllerProvider)
            .enabledSearchExtensions
            .where((extension) => extension.id != source)
            .take(3),
    ];
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(24, 24, 24, _bottomInset(context) + 24),
      child: _Arriving(
        child: Column(
          spacing: 20,
          children: [
            PageState(
              icon: Icons.search_off,
              title: tr('No matches'),
              message: category == SearchCategory.playlists
                  ? tr('None of your playlists matches "{query}".', {
                      'query': query,
                    })
                  : source == null
                  ? tr('Nothing in your library matches "{query}".', {
                      'query': query,
                    })
                  : tr('Nothing was found for "{query}".', {'query': query}),
            ),
            if (others.isNotEmpty)
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final extension in others)
                    ExpressiveButton(
                      tonal: true,
                      onPressed: () {
                        if (_active && _stage == _SleeveStage.empty) {
                          widget.onSource(extension.id);
                        }
                      },
                      icon: const Icon(Icons.manage_search),
                      child: Text(
                        tr('Try {name}', {'name': extension.displayName}),
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildAnswers(double width) {
    final across = _across(width);
    final media = MediaQuery.sizeOf(context);
    final scale = MediaQuery.textScalerOf(context).scale(20) / 20;
    final typing = widget.focus.hasFocus;
    final bottom = _bottomInset(context);
    final closed = across
        ? _sleeveSpine * scale.clamp(1.0, 1.6)
        : math.max(_sleeveClosed, 43 * scale + 30);
    // A phone on its side keeps the next sleeve in sight.
    final full = across
        ? (media.height * .72).clamp(440.0, 600.0)
        : (media.height * .5).clamp(190.0, _sleeveOpened) + (scale - 1) * 110;
    final opened = across
        ? math.min(full, width - 24 - 2 * closed)
        : typing
        ? math.min(full, _sleeveOpenedTyping + (scale - 1) * 110)
        : full;
    // As it leaves, the stack still builds what this search found.
    final entries = _entries;
    final open = _openIndex;
    // A finger already down when Back was tapped can still send events.
    bool current() => mounted && _active && identical(entries, _entries);
    final online = [for (final entry in entries) ?entry.online];
    final stack = SleeveStack(
      key: ValueKey(('answers', across)),
      ids: _ids,
      batch: _batch,
      axis: across ? Axis.horizontal : Axis.vertical,
      closed: closed,
      opened: opened,
      fullOpened: full,
      open: open < 0 ? null : open,
      endInset: across ? 24 : bottom,
      canPick: (index) => current() && _canTake(index),
      onPicked: (indexes) {
        if (current()) _take(indexes);
      },
      onHeld: (index, _) {
        if (current()) _menuOf(index);
      },
      itemBuilder: (context, index, view) {
        final entry = entries[index];
        if (!entry.isSong) return _buildPageSleeve(entry, view, index);
        return _SongSleeve(
          key: ValueKey(entry.id),
          entry: entry,
          view: view,
          second: index.isOdd,
          queue: online,
          onTap: index == open ? null : () => _choose(index),
          onPlayLocal: _playLocal,
          onUsed: () => widget.onUsed(entry.cover),
        );
      },
    );
    return !across
        ? stack
        : Padding(
            padding: EdgeInsetsDirectional.only(start: 24, bottom: bottom + 20),
            child: stack,
          );
  }

  /// An artist, an album or a playlist, whose one button opens it, or a
  /// sleeve that only does something.
  Widget _buildPageSleeve(_SleeveEntry entry, SleeveView view, int index) {
    final label = entry.opens
        ? '${tr('Open')}: ${entry.title}'
        : entry.action == SleeveAction.retry
        ? tr('Retry')
        : entry.title;
    return SleeveFace(
      view: view,
      title: entry.title,
      subtitle: entry.subtitle,
      cover: entry.cover,
      second: index.isOdd,
      fallbackIcon: entry.icon,
      onTap: () => _choose(index),
      closedEnd: (context, tone) => SleeveRoundButton(
        tone: tone,
        action: entry.action,
        label: label,
        onPressed: entry.onOpen,
      ),
      openFoot: !entry.opens
          ? null
          : (context, tone) => Align(
              alignment: AlignmentDirectional.centerEnd,
              child: SleevePillButton(
                tone: tone,
                action: SleeveAction.open,
                label: tr('Open'),
                semanticLabel: label,
                onPressed: entry.onOpen,
              ),
            ),
    );
  }

  Widget _buildHistory(double width) {
    final bottom = _bottomInset(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        SearchHistorySleeves(onSearch: widget.onSearch, endInset: 76 + bottom),
        Positioned(
          left: 0,
          right: 0,
          bottom: 10 + bottom,
          child: _Arriving(
            child: _HistoryActions(
              start: _across(width) ? 24 : 16,
              onPaste: widget.onPaste,
            ),
          ),
        ),
      ],
    );
  }
}

/// A song in the stack. Its one button downloads it, tries that again or
/// plays it, whichever comes next.
class _SongSleeve extends ConsumerStatefulWidget {
  const _SongSleeve({
    super.key,
    required this.entry,
    required this.view,
    required this.second,
    required this.queue,
    required this.onTap,
    required this.onPlayLocal,
    required this.onUsed,
  });

  final _SleeveEntry entry;
  final SleeveView view;
  final bool second;

  /// The songs found online, to play one after the other.
  final List<ExtensionTrackResult> queue;

  /// Null while it stands open.
  final VoidCallback? onTap;
  final ValueChanged<Track> onPlayLocal;

  /// Told when the song is played or downloaded.
  final VoidCallback onUsed;

  @override
  ConsumerState<_SongSleeve> createState() => _SongSleeveState();
}

class _SongSleeveState extends ConsumerState<_SongSleeve> {
  /// Whether the song was asked for online and has not started yet.
  bool _starting = false;

  bool get _open => widget.onTap == null;

  Future<void> _playOnline(ExtensionTrackResult song) async {
    setState(() => _starting = true);
    await playOnlineExtensionTrack(context, ref, song, queue: widget.queue);
    if (mounted) setState(() => _starting = false);
  }

  @override
  Widget build(BuildContext context) {
    final entry = widget.entry;
    final song = entry.online;
    final (downloading, saved, failed) = song == null
        ? (false, true, false)
        : ref.watch(
            extensionControllerProvider.select(
              (state) => (
                state.downloadingKeys.contains(song.uniqueKey),
                state.downloadedPaths.containsKey(song.uniqueKey),
                state.downloadQueue.any(
                  (item) =>
                      item.uniqueKey == song.uniqueKey &&
                      item.status == ExtensionDownloadStatus.failed,
                ),
              ),
            ),
          );
    final local =
        entry.local ?? (song == null ? null : watchOwnedCopy(ref, song));
    final owned = saved || local != null;
    final current = ref.watch(
      currentMediaItemProvider.select((item) {
        final playing = item.value;
        return playing != null &&
            (playing.id == local?.uri ||
                song != null &&
                    playing.title == song.title &&
                    playing.artist == song.artist);
      }),
    );
    final playing =
        current &&
        ref.watch(
          playbackStateProvider.select((s) => s.value?.playing ?? false),
        );
    void play() {
      if (current) {
        final handler = ref.read(audioHandlerProvider);
        unawaited(playing ? handler.pause() : handler.play());
        return;
      }
      widget.onUsed();
      song != null
          ? unawaited(_playOnline(song))
          : widget.onPlayLocal(entry.local!);
    }

    void download() {
      widget.onUsed();
      unawaited(downloadSuggestedTrack(context, ref, song!));
    }

    final action = downloading
        ? SleeveAction.waiting
        : !owned
        ? (failed ? SleeveAction.retry : SleeveAction.get)
        : playing
        ? SleeveAction.pause
        : SleeveAction.play;
    final label = switch (action) {
      SleeveAction.get => tr('Download'),
      SleeveAction.waiting => tr('Downloading…'),
      SleeveAction.retry => tr('Retry'),
      SleeveAction.pause => tr('Pause'),
      _ => tr('Play'),
    };
    final semantic = '$label: ${entry.title}';
    final press = downloading ? null : (owned ? play : download);
    final duration = entry.local?.duration ?? song?.duration ?? Duration.zero;
    final facts = [
      if (song != null && song.providerName.isNotEmpty) song.providerName,
      if (duration > Duration.zero) formatDuration(duration),
      if (owned) tr('In your library'),
    ].join(' · ');
    final artist = _artistPage(song, local);
    return SleeveFace(
      view: widget.view,
      title: entry.title,
      subtitle: entry.subtitle,
      cover: entry.cover,
      second: widget.second,
      semanticAction: _open ? null : tr('Open'),
      onTap: widget.onTap,
      onMenu: () => _menu(context, button: false),
      closedEnd: (context, tone) => ListenableBuilder(
        listenable: widget.view.pose.selection,
        builder: (context, _) => SleeveRoundButton(
          tone: tone,
          action: action,
          strong: widget.view.pose.picked,
          working: owned && _starting,
          label: semantic,
          // With nothing to do it opens the song.
          onPressed: press ?? widget.onTap,
        ),
      ),
      openCorner: (context, tone) => Builder(
        builder: (button) => AppIconButton(
          // The tone behind it, or it is lost on a light cover.
          icon: DecoratedBox(
            decoration: BoxDecoration(
              color: tone.fill.withValues(alpha: .72),
              shape: BoxShape.circle,
            ),
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Icon(Icons.more_vert, color: tone.ink),
            ),
          ),
          tooltip: tr('More for {title}', {'title': entry.title}),
          onPressed: () => _menu(button, button: true),
        ),
      ),
      openDetail: (context, style) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            button: artist != null,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: artist,
              child: Text(
                entry.subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: style,
              ),
            ),
          ),
          if (facts.isNotEmpty)
            Text(
              facts,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style.copyWith(fontSize: 13),
            ),
        ],
      ),
      openFoot: (context, tone) => Row(
        children: [
          if (!owned)
            SleeveRoundButton(
              tone: tone,
              size: sleeveWideButton,
              action: playing ? SleeveAction.pause : SleeveAction.play,
              quiet: true,
              working: _starting,
              label: '${playing ? tr('Pause') : tr('Play')}: ${entry.title}',
              onPressed: play,
            ),
          const SizedBox(width: 8),
          Expanded(
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: SleevePillButton(
                tone: tone,
                action: action,
                label: label,
                semanticLabel: semantic,
                onPressed: press,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Opens the page of the song's artist, where there is one.
  VoidCallback? _artistPage(ExtensionTrackResult? song, Track? local) {
    if (local != null) return openGroupOf(ref, local, TrackGroup.artist);
    final id = song?.raw['artist_id'];
    if (song == null || id is! String || id.isEmpty || song.artist.isEmpty) {
      return null;
    }
    return () => openOnlineCollection(
      context,
      ExtensionTrackResult(
        id: id,
        title: song.artist,
        artist: song.artist,
        itemType: 'artist',
        providerId: song.providerId,
        providerName: song.providerName,
      ),
    );
  }

  void _menu(BuildContext anchor, {required bool button}) {
    final entry = widget.entry;
    unawaited(
      entry.local != null
          ? showTrackMenu(anchor, ref, entry.local!, button: button)
          : showOnlineSongMenu(
              anchor,
              ref,
              entry.online!,
              button: button,
              onPlayed: widget.onUsed,
            ),
    );
  }
}

// Back keeps the last layer alive for the fade. IgnorePointer stops new
// touches, but a button pressed before Back can still receive the release.
bool _historyVisible(BuildContext context) =>
    context.mounted && TickerMode.getValuesNotifier(context).value.enabled;

/// The last searches, as narrow sleeves with a name each.
class SearchHistorySleeves extends ConsumerWidget {
  const SearchHistorySleeves({
    super.key,
    required this.onSearch,
    this.endInset = 0,
    this.standing = false,
  });

  final ValueChanged<String> onSearch;
  final double endInset;

  /// Part of a page that scrolls, at its own height.
  final bool standing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final searches = ref.watch(searchHistoryProvider);
    if (searches.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Align(
          alignment: Alignment.topCenter,
          heightFactor: standing ? 1 : null,
          child: PageState(
            inline: true,
            icon: Icons.history,
            title: tr('No recent searches'),
          ),
        ),
      );
    }
    final history = ref.read(searchHistoryProvider.notifier);
    final covers = history.covers;
    final scale = MediaQuery.textScalerOf(context).scale(18) / 18;
    final step = math.max(_sleeveHistory, 22 * scale + 24);
    return LayoutBuilder(
      builder: (context, box) {
        final across = _sleevesAcross(context, box.maxWidth);
        final spine = across
            ? math.max(
                72 * scale,
                math.min(168.0, (box.maxWidth - 48) / searches.length),
              )
            : step;
        const end = 58.0;
        final whole = across ? 340.0 : searches.length * step + end;
        final stack = SleeveStack(
          key: ValueKey(('history', across)),
          ids: searches,
          axis: across ? Axis.horizontal : Axis.vertical,
          closed: spine,
          endInset: endInset,
          lastTail: end,
          physics: standing && !across
              ? const NeverScrollableScrollPhysics()
              : null,
          itemBuilder: (context, index, view) {
            final search = searches[index];
            return SleeveFace(
              view: view,
              compact: true,
              title: search,
              subtitle: '',
              cover: covers[search],
              second: index.isOdd,
              fallbackIcon: Icons.history,
              onTap: () {
                if (_historyVisible(context)) onSearch(search);
              },
              closedEnd: (context, tone) => SizedBox.square(
                dimension: 40,
                child: AppIconButton(
                  tooltip: tr('Remove {label}', {'label': search}),
                  padding: EdgeInsets.zero,
                  // The tone behind it, or it is lost on a light cover.
                  icon: DecoratedBox(
                    decoration: BoxDecoration(
                      color: tone.fill.withValues(alpha: .72),
                      shape: BoxShape.circle,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(5),
                      child: Icon(Icons.close, size: 16, color: tone.ink),
                    ),
                  ),
                  onPressed: () {
                    if (_historyVisible(context)) history.remove(search);
                  },
                ),
              ),
            );
          },
        );
        final placed = across
            ? Padding(
                padding: EdgeInsetsDirectional.only(
                  start: 24,
                  bottom: standing ? 0 : 88 + _bottomInset(context),
                ),
                child: stack,
              )
            : stack;
        return standing ? SizedBox(height: whole, child: placed) : placed;
      },
    );
  }
}

/// The other ways in, above the keyboard, and the way to forget it all.
class _HistoryActions extends ConsumerWidget {
  const _HistoryActions({required this.start, required this.onPaste});

  final double start;
  final VoidCallback onPaste;

  Future<void> _import(BuildContext context, WidgetRef ref) async {
    final navigator = Navigator.of(context);
    final made = await importPlaylistFile(context, ref);
    if (made == null || !navigator.mounted) return;
    await navigator.push(
      SteadyPageRoute<void>(builder: (_) => PlaylistScreen(playlist: made)),
    );
  }

  Future<void> _clear(BuildContext context, WidgetRef ref) async {
    final history = ref.read(searchHistoryProvider.notifier);
    final clear = await confirmSetting(
      context,
      title: tr('Clear all'),
      message: [tr("Clear your recent searches? This can't be undone.")],
      confirm: tr('Clear all'),
    );
    if (clear) history.clear();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final any = ref.watch(
      searchHistoryProvider.select((past) => past.isNotEmpty),
    );
    Widget action(IconData icon, String label, VoidCallback onTap) =>
        ExpressivePressable(
          color: scheme.surfaceContainerHigh,
          shape: const StadiumBorder(),
          pressedShape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          onTap: () {
            if (_historyVisible(context)) onTap();
          },
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(14, 8, 18, 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 8,
                children: [
                  Icon(icon, size: 20, color: scheme.primary),
                  Text(
                    label,
                    style: Theme.of(context).textTheme.labelLarge
                        ?.copyWith(color: scheme.onSurface),
                  ),
                ],
              ),
            ),
          ),
        );
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: EdgeInsets.symmetric(horizontal: start),
      child: Row(
        spacing: 8,
        children: [
          action(Icons.content_paste, tr('Paste'), onPaste),
          action(
            Icons.file_upload_outlined,
            tr('From a playlist file'),
            () => unawaited(_import(context, ref)),
          ),
          if (any)
            action(
              Icons.delete_sweep_outlined,
              tr('Clear all'),
              () => unawaited(_clear(context, ref)),
            ),
        ],
      ),
    );
  }
}

/// Comes in as its page does: a little up, and out of nothing.
class _Arriving extends StatelessWidget {
  const _Arriving({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (MaterialMotionScope.reduced(context)) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: MotionPace.duration(const Duration(milliseconds: 420)),
      curve: Curves.easeOutBack,
      builder: (context, t, child) => Opacity(
        opacity: t.clamp(0, 1),
        child: Transform.scale(scale: .6 + .4 * t, child: child),
      ),
      child: child,
    );
  }
}

/// Gives the controls over the stack the tone of the open sleeve.
class _FollowTone extends StatelessWidget {
  const _FollowTone({required this.cover, required this.child});

  final String? cover;
  final Widget child;

  @override
  Widget build(BuildContext context) => CoverSourceColorBuilder(
    imageSource: cover,
    builder: (context, source) {
      final theme = Theme.of(context);
      final scheme = theme.colorScheme;
      final tone = cover == null || source == null
          ? null
          : SleeveTone.of(scheme, source);
      return AnimatedTheme(
        duration: MaterialMotionScope.reduced(context)
            ? Duration.zero
            : MotionPace.duration(const Duration(milliseconds: 260)),
        data: tone == null
            ? theme
            : theme.copyWith(
                colorScheme: scheme.copyWith(
                  secondaryContainer: tone.strong,
                  onSecondaryContainer: tone.onStrong,
                ),
              ),
        child: child,
      );
    },
  );
}
