import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/motion.dart';
import '../../core/theme/mornye_text_theme.dart';
import '../../core/widgets/empty_state.dart';
import '../../core/widgets/pill_button.dart';
import '../../core/widgets/status_bar_shade.dart';
import '../../data/models/track.dart';
import '../../third_party/mornye/home_layout.dart';
import '../library/scan/add_music_actions.dart';
import '../library/scan/scan_banner.dart';
import '../library/track_menu.dart';
import '../playback/playback_mapping.dart';
import '../profile/profile_avatar.dart';
import '../settings/settings_controller.dart';
import 'home_layout_page.dart';
import 'home_mixes.dart';
import 'home_picks.dart';
import 'home_pins.dart';
import 'home_pins_shelf.dart';
import 'home_shelf_page.dart';
import 'home_shelves.dart';
import 'recommended_page.dart';
import 'top_picks_shelf.dart';

/// The home screen, laid out as Mornye's glass style: the day's mixes and
/// albums, what was played last, nine songs one tap from playing, the newest
/// songs, and the way to what is recommended online. The listener chooses
/// which sections show and in what order; one with nothing to show is left
/// out. The profile picture at the top opens Settings.
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({
    super.key,
    required this.onOpenSettings,
    required this.onOpenLibrary,
  });

  final VoidCallback onOpenSettings;
  final VoidCallback onOpenLibrary;

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  /// Library albums among the Top Picks.
  static const _pickedAlbums = 3;

  void _open(Widget page) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

  /// The track in the player: the library's record of it, or what the player
  /// says of a song that is not in the library.
  Track? _currentTrack() {
    final id = ref.watch(currentTrackIdProvider);
    final item = ref.watch(currentMediaItemProvider).value;
    final track = ref.watch(currentTrackProvider).value;
    if (id != null) return track?.id == id ? track : null;
    if (item == null) return null;
    return track != null && track.id == 0 && track.uri == item.id
        ? track
        : mediaItemToTrack(item);
  }

  @override
  Widget build(BuildContext context) => MornyeType(
    child: Material(
      type: MaterialType.transparency,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 860),
          child: Builder(builder: _content),
        ),
      ),
    ),
  );

  Widget _content(BuildContext context) {
    final stats = ref.watch(libraryStatsProvider);
    final count = stats.value?.trackCount ?? 0;
    if (count == 0) {
      final current = _currentTrack();
      final loading = stats.isLoading && !stats.hasValue;
      return CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: _TitleRow(onOpenSettings: widget.onOpenSettings),
          ),
          if (!loading) ...[
            const SliverToBoxAdapter(child: _ScanStatus()),
            if (current != null)
              SliverToBoxAdapter(child: HomeContinueListening(track: current)),
            if (ref.watch(hasRecommendationsProvider))
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: _recommended(),
                ),
              ),
          ],
          SliverFillRemaining(
            hasScrollBody: false,
            child: loading
                ? const Center(child: CircularProgressIndicator())
                : EmptyState(
                    icon: Icons.graphic_eq_rounded,
                    title: 'Welcome to NocTune',
                    message:
                        Theme.of(context).platform == TargetPlatform.android
                        ? 'Scan this device to build your library. Your music '
                              'stays on the device.'
                        : 'Import audio files, or copy them into the NocTune '
                              'folder in the Files app, to build your library.',
                    action: const AddMusicActions(),
                  ),
          ),
        ],
      );
    }
    return _feed(count);
  }

  /// A shelf of songs. A tap plays the shelf from there, and a long press
  /// opens the song's menu.
  Widget _songShelf(List<Track> tracks, {Widget? end}) => HomeShelf(
    itemCount: tracks.length + (end == null ? 0 : 1),
    itemBuilder: (_, index) => index == tracks.length
        ? end!
        : HomeShelfTile(
            artPath: tracks[index].artPath,
            title: tracks[index].title,
            subtitle: tracks[index].displayArtist,
            onTap: () => _play(tracks, index),
            onLongPress: (tile) => showTrackMenu(tile, ref, tracks[index]),
          ),
  );

  Widget _recommended() =>
      RecommendedEntry(onTap: () => _open(const RecommendedPage()));

  void _editHome() => _open(const HomeLayoutPage());

  void _play(List<Track> tracks, int index) =>
      ref.read(audioHandlerProvider).playTracks(tracks, initialIndex: index);

  /// What [part] of Home has to show now: null for nothing. [loading] is
  /// told when that isn't known yet.
  Widget? _part(HomePart part, int count, {required VoidCallback loading}) {
    T? latest<T>(AsyncValue<T> value) {
      if (value.isLoading && !value.hasValue) loading();
      return value.value;
    }

    switch (part) {
      case HomePart.topPicks:
        final mixes = latest(ref.watch(libraryMixesProvider)) ?? const [];
        final albums = latest(ref.watch(homeDayAlbumsProvider)) ?? const [];
        final picks = takeByTurns<TopPick>([
          [for (final view in mixes) MixPick(view)],
          [for (final album in albums.take(_pickedAlbums)) AlbumPick(album)],
        ]);
        if (picks.isEmpty) return null;
        return HomeSection(
          key: const ValueKey('home-top-picks'),
          title: 'Top Picks for You',
          onShowAll: () => _open(const TopPicksPage()),
          child: TopPicksShelf(picks: picks),
        );
      case HomePart.recentlyPlayed:
        final played = recentAlbumTracks(
          latest(ref.watch(playedLatelyProvider)) ?? const [],
        ).take(homeShelfLimit).toList();
        if (played.isNotEmpty) {
          return HomeSection(
            key: const ValueKey('home-recently-played'),
            title: 'Recently Played',
            onShowAll: () => _open(const RecentlyPlayedPage()),
            child: HomeShelf(
              itemCount: played.length,
              itemBuilder: (_, index) =>
                  RecentlyPlayedTile(tracks: played, index: index),
            ),
          );
        }
        final current = _currentTrack();
        if (current == null) return null;
        return HomeSection(
          key: const ValueKey('home-continue-listening'),
          title: 'Continue listening',
          child: HomeContinueListening(track: current),
        );
      case HomePart.quickPlay:
        final quick = latest(ref.watch(homeQuickPicksProvider)) ?? const [];
        if (quick.isEmpty) return null;
        return HomeSection(
          key: const ValueKey('home-quick-play'),
          title: 'Quick play',
          child: HomeQuickPlay(
            tracks: quick,
            onPlay: (index) => _play(quick, index),
          ),
        );
      case HomePart.pins:
        final pins = ref.watch(homePinsProvider);
        if (pins.isEmpty) return null;
        return HomeSection(
          key: const ValueKey('home-pins'),
          title: 'Pinned',
          child: HomePinsShelf(pins: pins),
        );
      case HomePart.recentlyAdded:
        final added = (latest(ref.watch(recentlyAddedProvider)) ?? const [])
            .take(homeShelfLimit)
            .toList();
        if (added.isEmpty) return null;
        return HomeSection(
          key: const ValueKey('home-recently-added'),
          title: 'Recently added',
          child: _songShelf(
            added,
            end: HomeLibraryTile(
              trackCount: count,
              onTap: widget.onOpenLibrary,
            ),
          ),
        );
      case HomePart.recommended:
        return ref.watch(hasRecommendationsProvider) ? _recommended() : null;
    }
  }

  Widget _feed(int count) {
    final inset = MediaQuery.paddingOf(context);
    final layout = ref.watch(settingsProvider.select((s) => s.homeLayout));
    var loading = false;
    // Every section keeps its place in the list, so one that comes or goes
    // opens or closes its space. A hidden one looks nothing up.
    final sections = [
      for (final part in layout.parts)
        (
          part: part,
          child: layout.shows(part)
              ? _part(part, count, loading: () => loading = true)
              : null,
        ),
    ];
    final first = sections.indexWhere((section) => section.child != null);
    // The first sections of the library to arrive show at their full height,
    // and what is there without a wait doesn't come ahead of them.
    final started =
        !loading ||
        sections.any(
          (section) =>
              section.child != null && section.part != HomePart.recommended,
        );

    return Stack(
      children: [
        CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: _TitleRow(onOpenSettings: widget.onOpenSettings),
            ),
            const SliverToBoxAdapter(child: _ScanStatus()),
            if (started && first < 0)
              SliverFillRemaining(
                hasScrollBody: false,
                child: EmptyState(
                  icon: Icons.dashboard_customize_rounded,
                  title: 'Nothing to show here',
                  message:
                      'Choose the sections you want on Home, and their order.',
                  action: PillButton(
                    label: 'Edit Home',
                    filled: true,
                    onTap: _editHome,
                  ),
                ),
              )
            else if (started) ...[
              for (final (index, (:part, :child)) in sections.indexed)
                SliverToBoxAdapter(
                  key: ValueKey(part),
                  child: _FoldingSection(
                    child: child == null
                        ? null
                        : Padding(
                            padding: EdgeInsets.only(
                              top: index == first ? 8 : 28,
                            ),
                            child: child,
                          ),
                  ),
                ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.only(top: 24),
                  child: Center(
                    child: PillButton(
                      icon: Icons.tune_rounded,
                      label: 'Edit Home',
                      onTap: _editHome,
                    ),
                  ),
                ),
              ),
            ],
            SliverToBoxAdapter(child: SizedBox(height: inset.bottom + 24)),
          ],
        ),
        const StatusBarShade(),
      ],
    );
  }
}

/// Opens or closes the space a section takes, on a spring that does not
/// overshoot. With reduced motion on it does so at once.
class _FoldingSection extends StatelessWidget {
  const _FoldingSection({required this.child});

  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final child = this.child ?? const SizedBox(width: double.infinity);
    if (MediaQuery.disableAnimationsOf(context)) return child;
    return AnimatedSize(
      alignment: AlignmentDirectional.topStart,
      duration: const Duration(milliseconds: 500),
      curve: const SpringCurve(frequency: 17.95, seconds: 0.5),
      child: child,
    );
  }
}

/// The scan's progress or what it needs, in line with Home's sections.
class _ScanStatus extends StatelessWidget {
  const _ScanStatus();

  @override
  Widget build(BuildContext context) => const Padding(
    // The banner brings 16 of its own.
    padding: EdgeInsets.symmetric(horizontal: homeInset - 16),
    child: ScanBanner(),
  );
}

/// The page's name with the profile picture at the end.
class _TitleRow extends StatelessWidget {
  const _TitleRow({required this.onOpenSettings});

  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        homeInset,
        MediaQuery.paddingOf(context).top + 6,
        // The picture has 6 of its own around it.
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
                  'Home',
                  key: const ValueKey('home-title'),
                  style: Theme.of(context).textTheme.headlineMedium
                      ?.copyWith(letterSpacing: -0.7),
                ),
              ),
            ),
            HomeProfileButton(onTap: onOpenSettings),
          ],
        ),
      ),
    );
  }
}
