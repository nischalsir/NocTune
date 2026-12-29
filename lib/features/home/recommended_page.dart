import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/widgets/artwork.dart';
import '../../core/widgets/empty_state.dart';
import '../../core/widgets/pill_button.dart';
import '../../third_party/mornye/motion.dart';
import '../extensions/extension_controller.dart';
import '../extensions/extension_models.dart';
import 'home_shelf_page.dart';
import 'home_shelves.dart';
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
      ? 'Play or like some songs, and these follow your taste'
      : feed.becauseArtist.isEmpty
      ? 'From what you play and like'
      : 'Because you listen to ${feed.becauseArtist}';
  final title = personal ? 'Based on what you play' : 'Popular picks';
  final picked = [...forYou, ...because, ...finds];

  if (trending.isEmpty && picked.length > 1) {
    final split = forYou.isEmpty || forYou.length == picked.length
        ? (picked.length / 2).ceil()
        : forYou.length;
    return [
      (title: title, reason: reason, tracks: picked.sublist(0, split)),
      (
        title: 'More to discover',
        reason: 'A few more in the same spirit',
        tracks: picked.sublist(split),
      ),
    ];
  }
  return [
    if (picked.isNotEmpty) (title: title, reason: reason, tracks: picked),
    if (trending.isNotEmpty)
      (
        title: 'Trending now',
        reason: 'What people are listening to today',
        tracks: trending,
      ),
  ];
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
                    child: Icon(
                      Icons.auto_awesome_rounded,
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
                        'Recommended for You',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: text.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        "New songs from what you play, and what's trending",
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
                Icon(
                  Icons.chevron_right_rounded,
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

  static const _title = 'Recommended for You';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final loaded = ref.watch(homeDiscoveryFeedProvider);
    final hasLibrary = ref.watch(
      libraryStatsProvider.select(
        (stats) => (stats.value?.trackCount ?? 0) > 0,
      ),
    );
    final cards = recommendationCards(
      loaded.value ?? const ExtensionHomeFeed(),
      personal: hasLibrary || ref.watch(tasteArtistsProvider).isNotEmpty,
    );
    void refresh() => ref.read(discoveryRefreshProvider.notifier).bump();

    if (cards.isEmpty && !loaded.isLoading) {
      return HomeShelfPage(
        title: _title,
        slivers: [
          SliverFillRemaining(
            hasScrollBody: false,
            child: EmptyState(
              icon: Icons.cloud_off_rounded,
              title: 'No recommendations right now',
              message: 'Check your connection and try again.',
              action: PillButton(
                label: 'Try again',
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
          Icons.tune_rounded,
          label: 'Tune taste & artists',
          onTap: () => showTasteArtistPickerDialog(context, ref),
          blurBackdrop: true,
        ),
        HomeRoundButton(
          Icons.refresh_rounded,
          label: 'Refresh suggestions',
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
                  message: 'Play $title',
                  child: Material(
                    color: colors.primary,
                    shape: const CircleBorder(),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => play(tracks.first),
                      child: SizedBox.square(
                        dimension: 56,
                        child: Icon(
                          Icons.play_arrow_rounded,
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
                label: _all ? 'Show less' : 'Show all ${tracks.length}',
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
    final (downloading, downloaded) = ref.watch(
      extensionControllerProvider.select(
        (state) => (
          state.downloadingKeys.contains(track.uniqueKey),
          state.downloadedPaths.containsKey(track.uniqueKey),
        ),
      ),
    );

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
            tooltip: downloaded ? 'Downloaded' : 'Download ${track.title}',
            onPressed: downloading || downloaded
                ? null
                : () => downloadSuggestedTrack(context, ref, track),
            icon: downloading
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Icon(
                    downloaded ? Icons.check_rounded : Icons.download_rounded,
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
      label: 'Finding songs for you',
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
