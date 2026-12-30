// The sections, shelves and tiles of Home as Mornye's glass style draws them
// (lib/screens/home_tab_intro.dart and home_tab_quick.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune's tracks and player.

import 'package:audio_service/audio_service.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/theme/app_look.dart';
import '../../core/tr.dart';
import '../../core/widgets/artwork.dart';
import '../../core/widgets/glass_circle.dart';
import '../../core/widgets/glass_tap.dart';
import '../../core/widgets/play_pause_icon.dart';
import '../../core/widgets/song_artwork.dart';
import '../../data/models/track.dart';
import '../../third_party/mornye/material/app_icon_button.dart';
import '../../third_party/mornye/material/bar_back_button.dart';
import '../../third_party/mornye/material/look_icon.dart';
import '../../third_party/mornye/opening/opening_places.dart';
import '../playback/now_playing_screen.dart';

/// From the screen's edge to Home's title, headings and cards.
const homeInset = 20.0;

/// Covers of a shelf, and the space between them.
const homeCoverSize = 160.0;
const homeCoverGap = 16.0;

/// The room under a cover for its two lines, at the usual text size.
const homeCaptionHeight = 52.0;
const homeCoverRadius = 10.0;

/// A heading over [child], which runs from edge to edge and pads its own
/// items. With [onShowAll] the heading opens the full list.
class HomeSection extends StatelessWidget {
  const HomeSection({
    super.key,
    required this.title,
    required this.child,
    this.onShowAll,
  });

  final String title;
  final Widget child;
  final VoidCallback? onShowAll;

  @override
  Widget build(BuildContext context) {
    final heading = Text(
      title,
      style: Theme.of(context).textTheme.titleMedium
          ?.copyWith(fontWeight: FontWeight.w600),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(homeInset, 0, homeInset, 12),
          child: Semantics(
            header: true,
            button: onShowAll != null,
            child: onShowAll == null
                ? heading
                : GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: onShowAll,
                    child: Row(
                      children: [
                        Flexible(child: heading),
                        const SizedBox(width: 4),
                        LookIcon(
                          CupertinoIcons.forward,
                          size: 13,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ],
                    ),
                  ),
          ),
        ),
        child,
      ],
    );
  }
}

/// A round glass button that swells and lights up under the finger.
class HomeRoundButton extends StatelessWidget {
  const HomeRoundButton(
    this.icon, {
    super.key,
    required this.label,
    required this.onTap,
    this.blurBackdrop = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool blurBackdrop;

  @override
  Widget build(BuildContext context) => context.isMaterialLook
      ? AppIconButton.filledTonal(
          tooltip: label,
          icon: LookIcon(icon),
          style: barControlStyle(Theme.of(context).colorScheme),
          onPressed: onTap,
        )
      : GlassTap(
          label: label,
          onTap: onTap,
          child: GlassCircle(icon, blurBackdrop: blurBackdrop),
        );
}

/// A row of tiles that scrolls sideways.
class HomeShelf extends StatelessWidget {
  const HomeShelf({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
  });

  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;

  static double heightOf(BuildContext context) =>
      homeCoverSize +
      homeCaptionHeight * MediaQuery.textScalerOf(context).scale(1);

  @override
  Widget build(BuildContext context) => SizedBox(
    height: heightOf(context),
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: homeInset),
      itemCount: itemCount,
      separatorBuilder: (_, _) => const SizedBox(width: homeCoverGap),
      itemBuilder: itemBuilder,
    ),
  );
}

/// A cover with two small lines under it.
class HomeShelfTile extends StatelessWidget {
  const HomeShelfTile({
    super.key,
    required this.artPath,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.onLongPress,
    this.cover,
    this.coverAction,
    this.size = homeCoverSize,
  });

  final String? artPath;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  /// Given the tile's own context, for a menu to open from.
  final ValueChanged<BuildContext>? onLongPress;

  /// Drawn in place of the picture at [artPath].
  final Widget? cover;

  /// A button in the cover's bottom end corner, its own target beside the
  /// tile's.
  final Widget? coverAction;
  final double size;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final tile = Semantics(
      button: true,
      label: subtitle.isEmpty ? title : '$title, $subtitle',
      excludeSemantics: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress == null ? null : () => onLongPress!(context),
          borderRadius: BorderRadius.circular(homeCoverRadius),
          child: SizedBox(
            width: size,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                cover ??
                    Artwork(path: artPath, size: size, radius: homeCoverRadius),
                const SizedBox(height: 8),
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.labelLarge?.copyWith(
                    fontSize: 13,
                    fontWeight: FontWeight.w400,
                  ),
                ),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    final coverAction = this.coverAction;
    if (coverAction == null) return tile;
    return Stack(
      children: [
        tile,
        PositionedDirectional(
          start: 0,
          top: 0,
          width: size,
          height: size,
          child: Align(
            alignment: AlignmentDirectional.bottomEnd,
            child: coverAction,
          ),
        ),
      ],
    );
  }
}

/// The end of the Recently added shelf: a way into the library.
class HomeLibraryTile extends StatelessWidget {
  const HomeLibraryTile({
    super.key,
    required this.trackCount,
    required this.onTap,
  });

  final int trackCount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Align(
      alignment: Alignment.topCenter,
      child: SizedBox.square(
        dimension: homeCoverSize,
        child: Material(
          color: colors.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(homeCoverRadius),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: colors.surface,
                      shape: BoxShape.circle,
                    ),
                    child: SizedBox.square(
                      dimension: 40,
                      child: LookIcon(
                        CupertinoIcons.music_note_list,
                        size: 20,
                        color: colors.onSurface,
                      ),
                    ),
                  ),
                  // The words shrink rather than overflow at the largest
                  // text sizes.
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: AlignmentDirectional.bottomStart,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(tr('Library'), style: textTheme.labelLarge),
                          Text(
                            tr(
                              '{count, plural, =1{1 track} other{{count} tracks}}',
                              {'count': trackCount},
                            ),
                            style: textTheme.bodySmall,
                          ),
                        ],
                      ),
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

/// Nine songs one tap from playing, three across. A tap plays the song with
/// the others after it.
class HomeQuickPlay extends StatelessWidget {
  const HomeQuickPlay({super.key, required this.tracks, required this.onPlay});

  final List<Track> tracks;
  final ValueChanged<int> onPlay;

  static const _gap = 4.0;

  /// The widest a tile gets, so the grid stays a grid on a tablet.
  static const _maxTile = 200.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final size = ((constraints.maxWidth - 2 * homeInset - 2 * _gap) / 3)
          .floorToDouble()
          .clamp(0.0, _maxTile);
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: homeInset),
        child: SizedBox(
          width: 3 * size + 2 * _gap,
          child: Wrap(
            spacing: _gap,
            runSpacing: _gap,
            children: [
              for (final (index, track) in tracks.indexed)
                _QuickTile(
                  key: ValueKey('home-quick-play-${track.id}'),
                  track: track,
                  size: size,
                  onTap: () => onPlay(index),
                ),
            ],
          ),
        ),
      );
    },
  );
}

class _QuickTile extends StatelessWidget {
  const _QuickTile({
    super.key,
    required this.track,
    required this.size,
    required this.onTap,
  });

  final Track track;
  final double size;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(homeCoverRadius);
    return Semantics(
      button: true,
      label: '${track.title}, ${track.displayArtist}',
      excludeSemantics: true,
      child: OpeningCard(
        corner: homeCoverRadius,
        child: ClipRRect(
          borderRadius: radius,
          child: SizedBox.square(
            dimension: size,
            child: Stack(
              fit: StackFit.expand,
              children: [
                SongArtwork(track, size: size, radius: 0),
                // The title sits on artwork; dim its lower edge.
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0x00000000), Color(0x99000000)],
                      stops: [0.45, 1],
                    ),
                  ),
                ),
                PositionedDirectional(
                  start: 8,
                  end: 8,
                  bottom: 7,
                  child: Text(
                    track.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      color: Colors.white,
                      fontSize: 13,
                      height: 1.2,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Material(
                  type: MaterialType.transparency,
                  child: InkWell(onTap: onTap, borderRadius: radius),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The song in the player, playing or left where it was, with how far it is
/// and its play button. A tap opens the player.
class HomeContinueListening extends ConsumerWidget {
  const HomeContinueListening({super.key, required this.track});

  final Track track;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final (playing, loading) = ref.watch(
      playbackStateProvider.select(
        (state) => (
          state.value?.playing ?? false,
          switch (state.value?.processingState) {
            AudioProcessingState.loading ||
            AudioProcessingState.buffering => true,
            _ => false,
          },
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: homeInset),
      child: Material(
        color: colors.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(28),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => showNowPlaying(context),
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(12, 12, 16, 12),
            child: Row(
              children: [
                SongArtwork(track, size: 96, radius: 20),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        track.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.titleLarge,
                      ),
                      if (track.artist case final artist?)
                        Text(
                          artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.bodyMedium?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      const SizedBox(height: 12),
                      _Progress(duration: track.duration),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Tooltip(
                  message: playing ? tr('Pause') : tr('Play'),
                  child: Material(
                    color: colors.primary,
                    shape: const CircleBorder(),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () {
                        final handler = ref.read(audioHandlerProvider);
                        playing ? handler.pause() : handler.play();
                      },
                      child: SizedBox.square(
                        dimension: 56,
                        child: Center(
                          child: playing && loading
                              ? SizedBox.square(
                                  dimension: 24,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.5,
                                    color: colors.onPrimary,
                                  ),
                                )
                              : PlayPauseIcon(
                                  playing: playing,
                                  size: 28,
                                  color: colors.onPrimary,
                                ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Progress extends ConsumerWidget {
  const _Progress({required this.duration});

  final Duration duration;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Held still while another tab or page hides it.
    final position = TickerMode.valuesOf(context).enabled
        ? ref.watch(playbackPositionProvider).value
        : ref.read(playbackPositionProvider).value;
    final total = duration.inMilliseconds;
    final color = Theme.of(context).colorScheme.onSurface;
    // Repaints on every position tick without repainting the page.
    return RepaintBoundary(
      child: ExcludeSemantics(
        child: LinearProgressIndicator(
          value: total > 0
              ? ((position?.inMilliseconds ?? 0) / total).clamp(0.0, 1.0)
              : 0,
          minHeight: 4,
          color: color,
          backgroundColor: color.withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(2),
        ),
      ),
    );
  }
}
