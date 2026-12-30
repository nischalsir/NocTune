// From Mornye (lib/widgets/player_compact_bar.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder's parent. Changed for NocTune:
// its own names and imports.

import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/tr.dart';
import '../../../features/playback/player_host.dart';
import 'app_icon_button.dart';
import 'expressive_playback_transport.dart';
import 'material_layer.dart';
import 'player_controls.dart';
import 'slider_hold.dart';

/// Material's compact player: idle lyrics shrink the full player to this
/// smaller one (title, timeline and transport, with the times beside the
/// transport) instead of hiding it, so the lyrics take the room the full
/// player leaves while skipping and seeking stay at hand. A tap elsewhere
/// brings the full player back.
/// The compact transport at rest: previous, play and next with their gaps.
const double _transportWidth = 56 + 80 + 56 + 2 * 8;

class PlayerCompactBar extends ConsumerWidget {
  const PlayerCompactBar({
    super.key,
    required this.mediaItem,
    required this.seekPreview,
    required this.colorScheme,
    this.onOpenQueue,
    this.leading,
  });

  final MediaItem mediaItem;
  final ValueNotifier<Duration?> seekPreview;
  final ColorScheme colorScheme;

  /// The app bar's queue button fades with the full player, so the compact
  /// one carries its own. Null where the app bar stays, in a short window.
  final VoidCallback? onOpenQueue;

  /// The small cover before the title, where this is the whole player.
  final Widget? leading;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.read(musicPlayerControllerProvider);
    final playing = ref.watch(playbackPlayingProvider);
    final loading = ref.watch(playbackLoadingProvider);
    final textTheme = Theme.of(context).textTheme;
    final duration = mediaItem.duration ?? Duration.zero;
    final timeStyle = textTheme.bodySmall?.copyWith(
      color: colorScheme.onSurfaceVariant,
    );
    final playTooltip = playing
        ? tr('Pause')
        : tr('Play');
    final transport = ExpressivePlaybackTransport(
            colorScheme: colorScheme,
            playing: playing,
            loading: loading,
            compact: true,
            playTooltip: playTooltip,
            previousTooltip: tr('Previous track'),
            nextTooltip: tr('Next track'),
            onPlayPause: () => controller.togglePlayPause(playing),
            onPrevious: controller.previous,
            onNext: controller.next,
          );
    final elapsed = RepaintBoundary(
      child: ValueListenableBuilder<Duration?>(
        valueListenable: seekPreview,
        builder: (context, preview, _) => Consumer(
          builder: (context, ref, _) {
            final visible = TickerMode.valuesOf(context).enabled;
            final seconds = preview != null
                ? preview.inSeconds
                : visible
                ? ref.watch(playerSecondsProvider)
                : ref.read(playerSecondsProvider);
            return ScrubTime(
              formatPlayerClock(seconds),
              style: timeStyle,
              scrubbing: preview != null,
              alignment: Alignment.centerLeft,
            );
          },
        ),
      ),
    );
    final totalText = formatPlayerClock(duration.inSeconds);
    final total = ValueListenableBuilder<Duration?>(
      valueListenable: seekPreview,
      builder: (context, preview, _) => ScrubTime(
        totalText,
        style: timeStyle,
        scrubbing: preview != null,
        alignment: Alignment.centerRight,
      ),
    );
    final label = TextPainter(
      text: TextSpan(text: totalText, style: timeStyle),
      textScaler: MediaQuery.textScalerOf(context),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    final labelWidth = label.width;
    label.dispose();
    // The title keeps the page's direction inside the left-to-right times.
    final titleRow = Directionality(
      textDirection: Directionality.of(context),
      child: Padding(
        padding: const EdgeInsetsDirectional.only(start: 28, end: 16),
        child: Row(
          children: [
            if (leading case final leading?) ...[
              leading,
              const SizedBox(width: 16),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    mediaItem.title,
                    style: textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: colorScheme.onSurface,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    mediaItem.artist ?? '',
                    style: textTheme.bodyMedium?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            // The full player's format row folds away with it.
            PlayerTempoPill(colorScheme: colorScheme),
            if (onOpenQueue != null)
              AppIconButton(
                tooltip: tr('Up next'),
                color: colorScheme.onSurfaceVariant,
                icon: const AppIcon(Icons.queue_music),
                onPressed: onOpenQueue,
              ),
          ],
        ),
      ),
    );
    // Position ticks repaint only the timeline and the elapsed time.
    final slider = RepaintBoundary(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: SliderTheme(
          data: SliderThemeData(
            trackHeight: 4,
            activeTrackColor: colorScheme.primary,
            inactiveTrackColor: colorScheme.secondaryContainer,
            thumbColor: colorScheme.primary,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8),
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 20),
          ),
          child: playerSeekSlider(
            mediaId: mediaItem.id,
            duration: duration,
            preview: seekPreview,
          ),
        ),
      ),
    );
    const timesInset = EdgeInsets.symmetric(horizontal: 28);
    // Time runs left to right in every language, as in the full player.
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Padding(
        padding: const EdgeInsets.only(top: 8),
        child: LayoutBuilder(
          builder: (context, bar) {
            // A narrow window sets the times under the timeline, as the
            // full player does, instead of squeezing them beside the
            // transport.
            final narrow =
                bar.maxWidth - timesInset.horizontal <
                _transportWidth + 2 * (labelWidth + 8);
            return Column(
              mainAxisSize: MainAxisSize.min,
              // A parent's minimum height spreads between the parts.
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                titleRow,
                if (narrow)
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      slider,
                      Padding(
                        padding: timesInset,
                        child: Row(children: [elapsed, const Spacer(), total]),
                      ),
                      SizedBox(height: context.tokens.gapSm),
                    ],
                  )
                else
                  slider,
                Padding(
                  padding: timesInset,
                  child: narrow
                      ? transport
                      : Row(
                          children: [
                            Expanded(
                              child: Align(
                                alignment: Alignment.centerLeft,
                                child: elapsed,
                              ),
                            ),
                            transport,
                            Expanded(
                              child: Align(
                                alignment: Alignment.centerRight,
                                child: total,
                              ),
                            ),
                          ],
                        ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
