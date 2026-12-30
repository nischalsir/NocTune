import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/theme/mornye_text_theme.dart';
import '../../core/tr.dart';
import '../../core/widgets/noc_backdrop.dart';
import '../../core/widgets/song_artwork.dart';
import '../../data/models/track.dart';
import '../library/track_menu.dart';
import '../playback/online_plays.dart';
import '../search/online_results.dart' show showOnlineSongMenu;
import 'home_feed_picks.dart';
import 'home_mixes.dart';
import 'home_picks.dart';
import 'home_shelves.dart';
import 'taste_artists_shelf.dart' show playOnlineExtensionTrack;
import 'top_picks_shelf.dart';

/// A page opened from Home, such as the full list of one of its shelves.
class HomeShelfPage extends StatelessWidget {
  const HomeShelfPage({
    super.key,
    required this.title,
    required this.slivers,
    this.actions = const [],
  });

  final String title;

  /// Round buttons across from the one that goes back.
  final List<Widget> actions;
  final List<Widget> slivers;

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.paddingOf(context);
    return NocBackdrop(
      child: MornyeType(
        child: Material(
          type: MaterialType.transparency,
          child: Stack(
            children: [
              CustomScrollView(
                slivers: [
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(
                        homeInset,
                        inset.top + 64,
                        homeInset,
                        16,
                      ),
                      child: Semantics(
                        header: true,
                        child: Builder(
                          builder: (context) => Text(
                            title,
                            style: Theme.of(context).textTheme.headlineMedium,
                          ),
                        ),
                      ),
                    ),
                  ),
                  ...slivers,
                  // Clear of the navigation bar and mini-player over the page.
                  SliverToBoxAdapter(
                    child: SizedBox(height: inset.bottom + 24),
                  ),
                ],
              ),
              PositionedDirectional(
                top: inset.top + 8,
                start: homeInset,
                child: HomeRoundButton(
                  CupertinoIcons.back,
                  label: tr('Back'),
                  onTap: () => Navigator.of(context).maybePop(),
                  blurBackdrop: true,
                ),
              ),
              if (actions.isNotEmpty)
                PositionedDirectional(
                  top: inset.top + 8,
                  end: homeInset,
                  child: Row(spacing: 12, children: actions),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// As many columns of at least [homeCoverSize] as fit, and never fewer than
/// two; [itemBuilder] is given their width.
class _ShelfGrid extends StatelessWidget {
  const _ShelfGrid({
    required this.itemCount,
    required this.heightOf,
    required this.itemBuilder,
  });

  final int itemCount;
  final double Function(double width) heightOf;
  final Widget Function(BuildContext context, int index, double width)
  itemBuilder;

  @override
  Widget build(BuildContext context) => SliverLayoutBuilder(
    builder: (context, constraints) {
      final room = constraints.crossAxisExtent - 2 * homeInset;
      final columns = ((room + homeCoverGap) / (homeCoverSize + homeCoverGap))
          .floor()
          .clamp(2, 8);
      final width = (room - (columns - 1) * homeCoverGap) / columns;
      return SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: homeInset),
        sliver: SliverGrid.builder(
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            crossAxisSpacing: homeCoverGap,
            mainAxisSpacing: homeCoverGap,
            mainAxisExtent: heightOf(width),
          ),
          itemCount: itemCount,
          itemBuilder: (context, index) => itemBuilder(context, index, width),
        ),
      );
    },
  );
}

/// Every mix of the day, and ten albums from the library.
class TopPicksPage extends ConsumerWidget {
  const TopPicksPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mixes = [
      for (final view in ref.watch(libraryMixesProvider).value ?? const [])
        MixPick(view),
    ];
    final albums = [
      for (final album in ref.watch(homeDayAlbumsProvider).value ?? const [])
        AlbumPick(album),
    ];
    final online = ref.watch(homeFeedPicksProvider).value ?? const [];
    final playlists = [
      for (final item in online)
        if (item.isPlaylist) OnlinePick(item),
    ];
    final found = [
      for (final item in online)
        if (item.isAlbum) OnlinePick(item),
    ];

    List<Widget> group(String title, List<TopPick> picks) {
      final seeds = topPickSeeds(picks);
      return [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(top: 12),
            child: HomeSection(title: title, child: const SizedBox.shrink()),
          ),
        ),
        _ShelfGrid(
          itemCount: picks.length,
          heightOf: (width) => width / topPickAspectRatio,
          itemBuilder: (context, index, width) =>
              TopPickCard(pick: picks[index], seed: seeds[index], width: width),
        ),
        const SliverToBoxAdapter(child: SizedBox(height: 16)),
      ];
    }

    return HomeShelfPage(
      title: tr('Top Picks for You'),
      slivers: [
        if (mixes.isNotEmpty) ...group('Made for You', mixes),
        if (albums.isNotEmpty) ...group('From your Library', albums),
        if (playlists.isNotEmpty) ...group('Playlists', playlists),
        if (found.isNotEmpty) ...group('Albums', found),
      ],
    );
  }
}

/// The song at [index] of the [tracks] played lately. It plays with the others
/// from where it is from: the library, or the internet.
class RecentlyPlayedTile extends ConsumerWidget {
  const RecentlyPlayedTile({
    super.key,
    required this.tracks,
    required this.index,
    this.size = homeCoverSize,
  });

  final List<Track> tracks;
  final int index;
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final track = tracks[index];
    final online = isOnlineTrack(track);
    final alike = [
      for (final other in tracks)
        if (isOnlineTrack(other) == online) other,
    ];
    return HomeShelfTile(
      artPath: track.artPath,
      cover: SongArtwork(track, size: size, radius: homeCoverRadius),
      title: track.title,
      subtitle: track.displayArtist,
      size: size,
      onTap: () => online
          ? playOnlineExtensionTrack(
              context,
              ref,
              onlineSongOf(track),
              queue: alike.map(onlineSongOf).toList(),
            )
          : ref
                .read(audioHandlerProvider)
                .playTracks(alike, initialIndex: alike.indexOf(track)),
      onLongPress: (tile) => online
          ? showOnlineSongMenu(tile, ref, onlineSongOf(track))
          : showTrackMenu(tile, ref, track),
    );
  }
}

/// The last song played of each album, latest first.
class RecentlyPlayedPage extends ConsumerWidget {
  const RecentlyPlayedPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tracks = recentAlbumTracks(
      ref.watch(playedLatelyProvider).value ?? const [],
    );
    final scale = MediaQuery.textScalerOf(context).scale(1);
    return HomeShelfPage(
      title: tr('Recently Played'),
      slivers: [
        _ShelfGrid(
          itemCount: tracks.length,
          heightOf: (width) => width + homeCaptionHeight * scale,
          itemBuilder: (_, index, width) =>
              RecentlyPlayedTile(tracks: tracks, index: index, size: width),
        ),
      ],
    );
  }
}
