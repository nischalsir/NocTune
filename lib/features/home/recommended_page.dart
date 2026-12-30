import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/theme/app_look.dart';
import '../../core/tr.dart';
import '../../core/widgets/artwork.dart';
import '../../core/widgets/empty_state.dart';
import '../../core/widgets/pill_button.dart';
import '../../third_party/mornye/material/look_icon.dart';
import '../../third_party/mornye/motion.dart';
import '../../third_party/mornye/search_rows.dart';
import '../extensions/extension_controller.dart';
import '../extensions/extension_models.dart';
import '../search/online_results.dart';
import 'home_shelf_page.dart';
import 'home_shelves.dart';
import 'material_home_sections.dart';
import 'material_recommended.dart';
import 'suggested_rows.dart';
import 'taste_artists_shelf.dart';

/// Whether there is anything online to recommend songs from.
final hasRecommendationsProvider = Provider<bool>(
  (ref) =>
      ref.watch(extensionChannelProvider).isSupported ||
      ref.watch(
        extensionControllerProvider.select(
          (state) => state.hasActiveSearchOrDownload,
        ),
      ) ||
      ref.watch(tasteArtistsProvider).isNotEmpty,
);

/// A card of the page: its name, why these songs, and the songs.
typedef Recommendations = ({
  String title,
  String reason,
  List<ExtensionTrackResult> tracks,
});

/// The two cards [feed] is told in: the songs picked for the listener, and
/// what is popular at the moment. No song is in both.
///
/// Without anything popular the picks fill both cards. [personal] is whether
/// there was something to pick by.
List<Recommendations> recommendationCards(
  ExtensionHomeFeed feed, {
  required bool personal,
}) {
  final seen = <String>{};
  List<ExtensionTrackResult> fresh(List<ExtensionTrackResult> tracks) => [
    for (final track in tracks)
      if (track.isTrack &&
          seen.add(
            '${track.title.trim()}\n${track.artist.trim()}'.toLowerCase(),
          ) &&
          seen.add(track.uniqueKey))
        track,
  ];
  final forYou = fresh(feed.forYou);
  final because = fresh(feed.becauseYouListenTo);
  final finds = fresh(feed.freshFinds);
  final trending = fresh(feed.trending);

  final reason = !personal
      ? tr('Play or like some songs, and these follow your taste')
      : feed.becauseArtist.isEmpty
      ? tr('From what you play and like')
      : tr('Because you listen to {becauseArtist}', {
          'becauseArtist': feed.becauseArtist,
        });
  final title = personal ? tr('Based on what you play') : tr('Popular picks');
  final picked = [...forYou, ...because, ...finds];

  if (trending.isEmpty && picked.length > 1) {
    final split = forYou.isEmpty || forYou.length == picked.length
        ? (picked.length / 2).ceil()
        : forYou.length;
    return [
      (title: title, reason: reason, tracks: picked.sublist(0, split)),
      (
        title: tr('More to discover'),
        reason: tr('A few more in the same spirit'),
        tracks: picked.sublist(split),
      ),
    ];
  }
  return [
    if (picked.isNotEmpty) (title: title, reason: reason, tracks: picked),
    if (trending.isNotEmpty)
      (
        title: tr('Trending now'),
        reason: tr('What people are listening to today'),
        tracks: trending,
      ),
  ];
}

/// The day's songs from the internet, as many as Mornye's shelf has.
({List<ExtensionTrackResult> songs, bool loading}) watchRecommendedSongs(
  WidgetRef ref,
) {
  final loaded = ref.watch(homeDiscoveryFeedProvider);
  return (
    songs: [
      for (final card in recommendationCards(
        loaded.value ?? const ExtensionHomeFeed(),
        personal: true,
      ))
        ...card.tracks,
    ].take(20).toList(),
    loading: loaded.isLoading,
  );
}

/// Songs from the internet on Home, as covers to slide through: the ones
/// picked for the listener first. A tap plays them from there, a long press
/// opens the song's menu, and the heading opens [RecommendedPage]. Where
/// nothing could be looked up only the way to that page is left.
class RecommendedShelf extends ConsumerWidget {
  const RecommendedShelf({super.key, required this.onShowAll});

  final VoidCallback onShowAll;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (songs: tracks, :loading) = watchRecommendedSongs(ref);
    if (tracks.isEmpty && !loading) {
      return RecommendedEntry(onTap: onShowAll);
    }
    if (context.isMaterialLook) {
      return MaterialHomeSection(
        title: tr('Recommended for You'),
        onShowAll: onShowAll,
        child: SuggestedRows(tracks: tracks),
      );
    }
    return HomeSection(
      title: tr('Recommended for You'),
      onShowAll: onShowAll,
      child: tracks.isEmpty
          ? SizedBox(
              height: HomeShelf.heightOf(context),
              child: MornyeShelfSkeleton(
                label: tr('Finding songs for you'),
                coverSize: homeCoverSize,
                gap: homeCoverGap,
                inset: homeInset,
                radius: homeCoverRadius,
              ),
            )
          : HomeShelf(
              itemCount: tracks.length,
              itemBuilder: (context, index) {
                final track = tracks[index];
                return HomeShelfTile(
                  key: ValueKey(track.uniqueKey),
                  artPath: track.coverUrl.isNotEmpty ? track.coverUrl : null,
                  title: track.title,
                  subtitle: _by(track),
                  coverAction: _DownloadOnCover(track: track),
                  onTap: () => playOnlineExtensionTrack(
                    context,
                    ref,
                    track,
                    queue: tracks,
                  ),
                  onLongPress: (tile) => showOnlineSongMenu(tile, ref, track),
                );
              },
            ),
    );
  }
}

/// The button on a cover that downloads its song.
class _DownloadOnCover extends ConsumerWidget {
  const _DownloadOnCover({required this.track});

  final ExtensionTrackResult track;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final downloading = ref.watch(
      extensionControllerProvider.select(
        (state) => state.downloadingKeys.contains(track.uniqueKey),
      ),
    );
    final downloaded = watchOwnsSong(ref, track);
    return IconButton(
      tooltip: downloaded
          ? tr('Downloaded')
          : tr('Download {track}', {'track': track.title}),
      onPressed: downloading || downloaded
          ? null
          : () => downloadSuggestedTrack(context, ref, track),
      icon: DecoratedBox(
        decoration: const BoxDecoration(
          color: Color(0x80000000),
          shape: BoxShape.circle,
        ),
        child: SizedBox.square(
          dimension: 28,
          child: downloading
              ? const Padding(
                  padding: EdgeInsets.all(7),
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : LookIcon(
                  downloaded
                      ? CupertinoIcons.checkmark
                      : CupertinoIcons.arrow_down,
                  size: 16,
                  color: Colors.white,
                ),
        ),
      ),
    );
  }
}

/// Home's way to [RecommendedPage]. It looks nothing up by itself.
class RecommendedEntry extends StatelessWidget {
  const RecommendedEntry({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: homeInset),
      child: Material(
        color: colors.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(28),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.primary,
                    shape: BoxShape.circle,
                  ),
                  child: SizedBox.square(
                    dimension: 48,
                    child: LookIcon(
                      CupertinoIcons.wand_stars,
                      size: 22,
                      color: colors.onPrimary,
                    ),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr('Recommended for You'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: text.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        tr("New songs from what you play, and what's trending"),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: text.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                LookIcon(
                  CupertinoIcons.forward,
                  color: colors.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Songs from the internet for the listener, in two cards.
class RecommendedPage extends ConsumerWidget {
  const RecommendedPage({super.key});

  static String get _title => tr('Recommended for You');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final loaded = ref.watch(homeDiscoveryFeedProvider);
    final hasLibrary = ref.watch(
      libraryStatsProvider.select(
        (stats) => (stats.value?.trackCount ?? 0) > 0,
      ),
    );
    final personal = hasLibrary || ref.watch(tasteArtistsProvider).isNotEmpty;
    final cards = recommendationCards(
      loaded.value ?? const ExtensionHomeFeed(),
      personal: personal,
    );
    if (context.isMaterialLook && cards.isNotEmpty) {
      return MaterialRecommendedPage(
        feed: loaded.value!,
        songs: watchRecommendedSongs(ref).songs,
        personal: personal,
      );
    }
    void refresh() => ref.read(discoveryRefreshProvider.notifier).bump();

    if (cards.isEmpty && !loaded.isLoading) {
      return HomeShelfPage(
        title: _title,
        slivers: [
          SliverFillRemaining(
            hasScrollBody: false,
            child: EmptyState(
              icon: CupertinoIcons.wifi_slash,
              title: tr('No recommendations right now'),
              message: tr('Check your connection and try again.'),
              action: PillButton(
                label: tr('Try again'),
                filled: true,
                onTap: refresh,
              ),
            ),
          ),
        ],
      );
    }

    final fade = _motion(context).duration;
    return HomeShelfPage(
      title: _title,
      actions: [
        HomeRoundButton(
          CupertinoIcons.slider_horizontal_3,
          label: tr('Tune taste & artists'),
          onTap: () => showTasteArtistPickerDialog(context, ref),
          blurBackdrop: true,
        ),
        HomeRoundButton(
          CupertinoIcons.arrow_clockwise,
          label: tr('Refresh suggestions'),
          onTap: loaded.isLoading ? () {} : refresh,
          blurBackdrop: true,
        ),
      ],
      slivers: [
        SliverToBoxAdapter(
          child: AnimatedOpacity(
            // The old songs stay, dimmed, until the new ones are there.
            opacity: loaded.isLoading && cards.isNotEmpty ? 0.5 : 1,
            duration: fade,
            child: AnimatedSwitcher(
              duration: fade,
              layoutBuilder: (current, previous) => Stack(
                alignment: Alignment.topCenter,
                children: [...previous, ?current],
              ),
              child: cards.isEmpty
                  ? const _Cards(
                      key: ValueKey('loading'),
                      children: [_LoadingCard(), _LoadingCard()],
                    )
                  : _Cards(
                      key: const ValueKey('cards'),
                      children: [for (final card in cards) _Card(card: card)],
                    ),
            ),
          ),
        ),
      ],
    );
  }
}

MotionSpec _motion(BuildContext context) =>
    MediaQuery.disableAnimationsOf(context)
    ? MotionSpec.still
    : MornyeMotion.effects;

/// The cards one under the other, or side by side where there is room.
class _Cards extends StatelessWidget {
  const _Cards({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: homeInset),
    child: LayoutBuilder(
      builder: (context, constraints) => constraints.maxWidth >= 640
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 16,
              children: [for (final child in children) Expanded(child: child)],
            )
          : Column(spacing: 16, children: children),
    ),
  );
}

/// The plate both kinds of card are drawn on.
class _Plate extends StatelessWidget {
  const _Plate({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: Material(
      color: Theme.of(context).colorScheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(28),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: child,
      ),
    ),
  );
}

class _Card extends ConsumerStatefulWidget {
  const _Card({required this.card});

  final Recommendations card;

  @override
  ConsumerState<_Card> createState() => _CardState();
}

class _CardState extends ConsumerState<_Card> {
  /// Songs shown until the card is opened.
  static const _few = 5;

  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final (:title, :reason, :tracks) = widget.card;
    final colors = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final current = ref.watch(
      currentMediaItemProvider.select(
        (item) => (
          item.value?.title.toLowerCase(),
          item.value?.artist?.toLowerCase(),
        ),
      ),
    );
    void play(ExtensionTrackResult track) =>
        playOnlineExtensionTrack(context, ref, track, queue: tracks);

    final songs = Column(
      children: [
        for (final track in _all ? tracks : tracks.take(_few))
          _SongRow(
            key: ValueKey(track.uniqueKey),
            track: track,
            playing:
                current ==
                (track.title.toLowerCase(), _by(track).toLowerCase()),
            onTap: () => play(track),
          ),
      ],
    );

    return _Plate(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Semantics(
                        header: true,
                        child: Text(
                          title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: text.titleLarge,
                        ),
                      ),
                      Text(
                        reason,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: text.bodyMedium?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Tooltip(
                  message: tr('Play {title}', {'title': title}),
                  child: Material(
                    color: colors.primary,
                    shape: const CircleBorder(),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => play(tracks.first),
                      child: SizedBox.square(
                        dimension: 56,
                        child: LookIcon(
                          CupertinoIcons.play_fill,
                          size: 28,
                          color: colors.onPrimary,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (MediaQuery.disableAnimationsOf(context))
            songs
          else
            AnimatedSize(
              alignment: Alignment.topCenter,
              duration: MornyeMotion.standard.duration,
              curve: MornyeMotion.standard.curve,
              child: songs,
            ),
          if (tracks.length > _few)
            Align(
              child: PillButton(
                label: _all
                    ? tr('Show less')
                    : tr('Show all {tracks}', {'tracks': tracks.length}),
                onTap: () => setState(() => _all = !_all),
              ),
            ),
        ],
      ),
    );
  }
}

String _by(ExtensionTrackResult track) =>
    track.artist.isNotEmpty ? track.artist : track.providerName;

class _SongRow extends ConsumerWidget {
  const _SongRow({
    super.key,
    required this.track,
    required this.playing,
    required this.onTap,
  });

  final ExtensionTrackResult track;

  /// Whether it is the song in the player.
  final bool playing;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final downloading = ref.watch(
      extensionControllerProvider.select(
        (state) => state.downloadingKeys.contains(track.uniqueKey),
      ),
    );
    final downloaded = watchOwnsSong(ref, track);

    return Row(
      children: [
        Expanded(
          child: Semantics(
            button: true,
            selected: playing,
            label: '${track.title}, ${_by(track)}',
            excludeSemantics: true,
            onTap: onTap,
            child: InkWell(
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(16, 6, 0, 6),
                child: Row(
                  children: [
                    Artwork(
                      path: track.coverUrl.isNotEmpty ? track.coverUrl : null,
                      size: 48,
                      radius: 8,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            track.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: text.bodyLarge?.copyWith(
                              color: playing ? colors.primary : null,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          Text(
                            _by(track),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: text.bodySmall?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: IconButton(
            tooltip: downloaded
                ? tr('Downloaded')
                : tr('Download {track}', {'track': track.title}),
            onPressed: downloading || downloaded
                ? null
                : () => downloadSuggestedTrack(context, ref, track),
            icon: downloading
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : LookIcon(
                    downloaded
                        ? CupertinoIcons.checkmark
                        : CupertinoIcons.arrow_down,
                    size: 22,
                    color: downloaded
                        ? colors.primary
                        : colors.onSurfaceVariant,
                  ),
          ),
        ),
      ],
    );
  }
}

/// The shape of a card while its songs are looked up.
class _LoadingCard extends StatelessWidget {
  const _LoadingCard();

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurface
        .withValues(alpha: 0.08);
    Widget bar(double width, double height, double radius) => DecoratedBox(
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(radius),
      ),
      child: SizedBox(width: width, height: height),
    );
    return Semantics(
      label: tr('Finding songs for you'),
      child: _Plate(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 10),
              bar(180, 20, 6),
              const SizedBox(height: 8),
              bar(120, 14, 5),
              const SizedBox(height: 14),
              for (var row = 0; row < _CardState._few; row++)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    children: [
                      bar(48, 48, 8),
                      const SizedBox(width: 12),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          bar(150 - 14.0 * (row % 3), 14, 5),
                          const SizedBox(height: 6),
                          bar(90, 12, 5),
                        ],
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
