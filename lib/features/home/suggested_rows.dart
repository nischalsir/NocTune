// From Mornye (lib/screens/home_tab_recommended.dart and
// lib/widgets/home_feed/feed_songs.dart), https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune: its own sources,
// player and downloads.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/tr.dart';
import '../../core/widgets/artwork.dart';
import '../../third_party/mornye/material/app_icon_button.dart';
import '../../third_party/mornye/material/expressive_pressable.dart';
import '../../third_party/mornye/material/glyph_swap.dart';
import '../../third_party/mornye/material/look_icon.dart';
import '../../third_party/mornye/material/material_layer.dart'
    hide playbackPositionProvider;
import '../../third_party/mornye/material/picks_rows.dart';
import '../../third_party/mornye/now_playing_indicator.dart';
import '../extensions/extension_controller.dart';
import '../extensions/extension_models.dart';
import '../search/online_results.dart' show showOnlineSongMenu;
import 'material_home_sections.dart';
import 'taste_artists_shelf.dart'
    show downloadSuggestedTrack, playOnlineExtensionTrack;

/// The day's songs from the internet as pages of joined rows; boxes hold
/// their places while there are none.
class SuggestedRows extends StatelessWidget {
  const SuggestedRows({super.key, required this.tracks});

  final List<ExtensionTrackResult> tracks;

  static const _padding = EdgeInsetsDirectional.symmetric(
    horizontal: materialHomeInset,
  );

  @override
  Widget build(BuildContext context) => tracks.isEmpty
      ? const PicksRowsSkeleton(padding: _padding)
      : PicksRows(
          count: tracks.length,
          padding: _padding,
          rowBuilder: (context, index, corners) => SuggestedSongRow(
            key: ValueKey(tracks[index].uniqueKey),
            track: tracks[index],
            among: tracks,
            corners: corners,
          ),
        );
}

/// A song of an online source: a tap plays it, its button downloads it. The
/// one on air turns into a pill in the accent's colours.
class SuggestedSongRow extends ConsumerWidget {
  const SuggestedSongRow({
    super.key,
    required this.track,
    required this.among,
    required this.corners,
  });

  final ExtensionTrackResult track;

  /// What plays on after it.
  final List<ExtensionTrackResult> among;
  final BorderRadius corners;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final on = ref.watch(
      currentMediaItemProvider.select(
        (item) =>
            item.value != null &&
            item.value!.title == track.title &&
            item.value!.artist == track.artist,
      ),
    );
    final playing =
        on &&
        ref.watch(
          playbackStateProvider.select((s) => s.value?.playing ?? false),
        );
    final ink = on ? scheme.onPrimaryContainer : scheme.onSurface;
    final quiet = on
        ? scheme.onPrimaryContainer.withValues(alpha: 0.8)
        : scheme.onSurfaceVariant;
    final motion = AppMotion.surface(context);
    void toggle() {
      final handler = ref.read(audioHandlerProvider);
      unawaited(playing ? handler.pause() : handler.play());
    }

    return LayoutBuilder(
      builder: (context, box) {
        final cover = (box.maxHeight - 12).clamp(0.0, 52.0);
        return ExpressivePressable.builder(
          builder: (context, onPress) => AnimatedContainer(
            duration: motion.duration,
            curve: Curves.easeOutCubic,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: on ? scheme.primaryContainer : scheme.surfaceContainerLow,
              borderRadius: on
                  ? BorderRadius.circular(box.maxHeight / 2.4)
                  : corners,
            ),
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                onHighlightChanged: onPress,
                onTap: on
                    ? toggle
                    : () => playOnlineExtensionTrack(
                        context,
                        ref,
                        track,
                        queue: among,
                      ),
                onLongPress: () => showOnlineSongMenu(context, ref, track),
                child: Row(
                  children: [
                    const SizedBox(width: 6),
                    Stack(
                      alignment: Alignment.center,
                      children: [
                        Artwork(path: track.coverUrl, size: cover, radius: 12),
                        if (on)
                          SizedBox.square(
                            dimension: cover,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: Colors.black54,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Center(
                                child: NowPlayingIndicator(
                                  playing: playing,
                                  size: 20,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            track.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyLarge?.copyWith(
                              fontWeight: FontWeight.w600,
                              height: 1.25,
                              color: ink,
                            ),
                          ),
                          Text(
                            track.artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              height: 1.25,
                              color: quiet,
                            ),
                          ),
                        ],
                      ),
                    ),
                    _DownloadButton(track: track, ink: quiet),
                    const SizedBox(width: 4),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _DownloadButton extends ConsumerWidget {
  const _DownloadButton({required this.track, required this.ink});

  final ExtensionTrackResult track;
  final Color ink;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (loading, done) = ref.watch(
      extensionControllerProvider.select(
        (state) => (
          state.downloadingKeys.contains(track.uniqueKey),
          state.downloadedPaths.containsKey(track.uniqueKey),
        ),
      ),
    );
    return AppIconButton(
      tooltip: done
          ? tr('Downloaded')
          : tr('Download {track}', {'track': track.title}),
      onPressed: loading || done
          ? null
          : () => downloadSuggestedTrack(context, ref, track),
      icon: GlyphSwap(
        value: (loading, done),
        child: loading
            ? SizedBox.square(
                dimension: 24,
                child: CircularProgressIndicator(
                  strokeWidth: 2.6,
                  color: ink,
                  backgroundColor: ink.withValues(alpha: 0.24),
                ),
              )
            : LookIcon(
                done ? Icons.check : Icons.download_outlined,
                color: ink,
              ),
      ),
    );
  }
}
