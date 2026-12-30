// Home's first shelf as Mornye's glass style draws it
// (lib/screens/home_tab_intro.dart), https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune: its own pages,
// albums and motion settings.

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../core/tr.dart';
import '../../core/widgets/cover_surface.dart';
import '../../core/widgets/light_effects.dart';
import '../../core/widgets/page_in_front.dart';
import '../../data/models/playlist.dart';
import '../../data/models/track.dart';
import '../../data/repositories/library_repository.dart';
import '../../third_party/mornye/decorative_phase.dart';
import '../../third_party/mornye/library_mixes.dart';
import '../../third_party/mornye/mornye_album_pick.dart';
import '../../third_party/mornye/mornye_mix_banner.dart';
import '../../third_party/mornye/mornye_radio_pick.dart';
import '../../third_party/mornye/opening/opening_places.dart';
import '../../third_party/mornye/zoom_route.dart';
import '../extensions/extension_models.dart';
import '../library/collection_screen.dart';
import '../search/online_results.dart';
import 'home_mixes.dart';
import 'home_picks.dart';
import 'home_shelves.dart';

/// Width over height of the cards.
const topPickAspectRatio = MornyeMixBanner.aspectRatio;

/// One card of Top Picks.
sealed class TopPick {
  const TopPick();
}

final class MixPick extends TopPick {
  const MixPick(this.view);

  final LibraryMixView view;
}

final class AlbumPick extends TopPick {
  const AlbumPick(this.album);

  final TrackGroupSummary album;
}

/// A playlist or an album from the front page of an online source.
final class OnlinePick extends TopPick {
  const OnlinePick(this.item);

  final ExtensionTrackResult item;
}

/// Library albums among the Top Picks.
const _pickedAlbums = 3;

/// The day's cards: a mix, an album and an online playlist by turns, the
/// albums the library's and the source's by turns.
List<TopPick> topPicksOf({
  required List<LibraryMixView> mixes,
  required List<TrackGroupSummary> albums,
  required List<ExtensionTrackResult> online,
}) => takeByTurns<TopPick>([
  [for (final view in mixes) MixPick(view)],
  takeByTurns<TopPick>([
    takeByTurns<TopPick>([
      [for (final album in albums.take(_pickedAlbums)) AlbumPick(album)],
      [
        for (final item in online)
          if (item.isAlbum) OnlinePick(item),
      ],
    ]),
    [
      for (final item in online)
        if (item.isPlaylist) OnlinePick(item),
    ],
  ]),
]);

/// The colours of each banner of [picks]; an album has none. Banners beside
/// each other never share a palette, with or without an album between them.
List<int?> topPickSeeds(List<TopPick> picks) {
  final seeds = mornyeBannerSeeds([
    for (final pick in picks)
      if (pick case MixPick(:final view))
        '${view.mix.kind.name}/${view.mix.key}'
      else if (pick case OnlinePick(:final item) when item.isPlaylist)
        'playlist/${item.uniqueKey}',
  ]);
  var banners = 0;
  return [
    for (final pick in picks)
      switch (pick) {
        MixPick() => seeds[banners++],
        OnlinePick(:final item) when item.isPlaylist => seeds[banners++],
        _ => null,
      },
  ];
}

/// A card of Top Picks: its art under a round clip, pressed as a whole. It
/// opens the mix, the album or the playlist.
class TopPickCard extends StatelessWidget {
  const TopPickCard({
    super.key,
    required this.pick,
    required this.seed,
    required this.width,
    this.drift,
  });

  final TopPick pick;

  /// The colours of a banner, from [topPickSeeds].
  final int? seed;
  final double width;
  final ValueListenable<double>? drift;

  @override
  Widget build(BuildContext context) {
    final (String label, Widget art, Widget page) = switch (pick) {
      MixPick(view: (:final mix, :final tracks)) => _mix(mix, tracks),
      OnlinePick(:final item) => (
        '${item.isPlaylist ? tr('Playlist') : tr('Album')} ${item.title}',
        item.isPlaylist
            ? MornyeMixBanner(
                seed: seed!,
                title: item.title,
                eyebrow: tr('Playlist'),
                subtitle: item.artist.isNotEmpty
                    ? item.artist
                    : (item.raw['description'] as String?) ?? '',
                width: width,
                drift: drift,
              )
            : MornyeAlbumPick(
                artPath: item.coverUrl,
                title: item.title,
                eyebrow: tr('Album'),
                subtitle: item.artist,
                width: width,
              ),
        OnlineAlbumPage(album: item),
      ),
      AlbumPick(:final album) => (
        tr('Album {album}', {'album': album.name}),
        MornyeAlbumPick(
          artPath: album.artPath,
          title: album.name,
          eyebrow: tr('From your Library'),
          subtitle: album.artist ?? '',
          width: width,
        ),
        GroupScreen(
          group: TrackGroup.album,
          name: album.name,
          artPath: album.artPath,
        ),
      ),
    };
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: OpeningCard(
        corner: 12,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Stack(
            children: [
              art,
              Positioned.fill(
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    // The page has its colour by the time it opens.
                    onTapDown: (_) => CoverSurface.warm(switch (pick) {
                      MixPick(:final view) => _firstCover(view.tracks),
                      AlbumPick(:final album) => album.artPath,
                      OnlinePick(:final item) => item.coverUrl,
                    }),
                    onTap: () => pushFromCard<void>(
                      context,
                      cardRadius: 12,
                      builder: (_) => page,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static String? _firstCover(List<Track> tracks) =>
      tracks.map((track) => track.artPath).nonNulls.firstOrNull;

  (String, Widget, Widget) _mix(LibraryMix mix, List<Track> tracks) {
    final title = libraryMixTitle(mix);
    final subtitle = libraryMixSubtitle(mix);
    return (
      subtitle.isEmpty ? title : '$title, $subtitle',
      // A station shows its artists instead of its name set large.
      mix.kind == LibraryMixKind.artistRadio
          ? MornyeRadioPick(
              seed: seed!,
              title: title,
              subtitle: subtitle,
              artists: mix.artists,
              items: tracks,
              width: width,
              drift: drift,
            )
          : MornyeMixBanner(
              seed: seed!,
              title: title,
              eyebrow: tr('Made for You'),
              subtitle: subtitle,
              width: width,
              drift: drift,
            ),
      MixScreen(
        title: title,
        trackIds: [for (final track in tracks) track.id],
        subtitle: subtitle.isEmpty ? null : subtitle,
        artPath: _firstCover(tracks),
      ),
    );
  }
}

/// Tall cards, one and a good part of the next on screen. Mixes and online
/// playlists are banners whose colour fields move; albums show their cover.
class TopPicksShelf extends StatefulWidget {
  const TopPicksShelf({super.key, required this.picks});

  final List<TopPick> picks;

  @override
  State<TopPicksShelf> createState() => TopPicksShelfState();
}

class TopPicksShelfState extends State<TopPicksShelf> {
  static const _gap = 16.0;

  /// One loop that every banner's field flows through.
  final _drift = DecorativePhase(const Duration(seconds: 22));
  bool _motion = false;
  bool _onScreen = true;
  bool _bannerInView = false;
  double _shelfOffset = 0;
  ScrollPosition? _page;

  /// Whether the banners are moving.
  @visibleForTesting
  bool get drifting => _drift.isRunning;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _motion =
        !MediaQuery.disableAnimationsOf(context) &&
        !LightEffects.of(context) &&
        isPageInFront(context) &&
        TickerMode.valuesOf(context).enabled;
    final page = Scrollable.maybeOf(context, axis: Axis.vertical)?.position;
    if (page != _page) {
      _page?.removeListener(_checkOnScreen);
      _page = page?..addListener(_checkOnScreen);
    }
    _syncDrift();
  }

  /// The page has scrolled: the shelf may have left it, or be back. Its
  /// place comes from the layout, since the frame showing the new offset is
  /// yet to be drawn.
  void _checkOnScreen() {
    final page = _page;
    final shelf = context.findRenderObject();
    if (page == null || shelf is! RenderBox || !shelf.hasSize) return;
    final top = RenderAbstractViewport.of(shelf)
        .getOffsetToReveal(shelf, 0)
        .offset;
    final onScreen =
        top < page.pixels + page.viewportDimension &&
        top + shelf.size.height > page.pixels;
    if (onScreen == _onScreen) return;
    _onScreen = onScreen;
    _syncDrift();
  }

  /// The fields stand still on another tab, with reduced motion or lighter
  /// effects, and while no banner is in view.
  void _syncDrift() {
    if (_motion && _onScreen && _bannerInView) {
      _drift.start();
    } else {
      _drift.stop();
    }
  }

  @override
  void dispose() {
    _page?.removeListener(_checkOnScreen);
    _drift.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final picks = widget.picks;
    final seedOf = topPickSeeds(picks);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = math.min(constraints.maxWidth * 0.61, 280.0);
        // The list keeps neighbouring cards in its cache. Run the clock only
        // while some part of a moving card is actually visible.
        void updateBanners(double offset) {
          _shelfOffset = offset;
          final start = offset - homeInset;
          const gap = _gap;
          final stride = width + gap;
          final first = ((start + gap) / stride).floor().clamp(
            0,
            seedOf.length,
          );
          final end = ((start + constraints.maxWidth) / stride).ceil().clamp(
            first,
            seedOf.length,
          );
          _bannerInView = seedOf
              .getRange(first, end)
              .any((seed) => seed != null);
          _syncDrift();
        }

        updateBanners(_shelfOffset);
        return SizedBox(
          height: width / topPickAspectRatio,
          child: NotificationListener<Notification>(
            onNotification: (notification) {
              switch (notification) {
                case ScrollUpdateNotification(depth: 0, :final metrics):
                case ScrollMetricsNotification(depth: 0, :final metrics):
                  updateBanners(metrics.pixels);
              }
              return false;
            },
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: homeInset),
              itemCount: picks.length,
              separatorBuilder: (_, _) => const SizedBox(width: _gap),
              itemBuilder: (context, index) => TopPickCard(
                pick: picks[index],
                seed: seedOf[index],
                width: width,
                drift: _drift,
              ),
            ),
          ),
        );
      },
    );
  }
}
