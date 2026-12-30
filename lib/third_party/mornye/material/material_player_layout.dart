// From Mornye (lib/widgets/material_player_layout.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder's parent. Changed for NocTune:
// only the Material look, and songs only.

import 'dart:math' as math;

import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart' hide playbackPositionProvider;
import '../../../core/tr.dart';
import '../../../data/repositories/library_repository.dart' show TrackGroup;
import '../../../features/lyrics/lyrics_settings.dart';
import '../../../features/playback/playback_mapping.dart';
import '../../../features/playback/player_host.dart';
import '../../../features/playback/playing_track_menu.dart';
import '../../../features/settings/settings_controller.dart';
import '../../spotiflac/runtime_profile_provider.dart';
import '../player_lyric_preview.dart';
import 'lyrics_room_above.dart';
import 'material_layer.dart';
import 'player_artwork.dart';
import 'player_compact_bar.dart';
import 'player_controls.dart';
import 'player_fitted_pane.dart';
import 'player_gesture_regions.dart';
import 'player_lyrics_controls.dart';
import 'player_morph.dart';
import 'player_title_shade.dart';
import 'player_track_crossfade.dart';
import 'player_volume_control.dart';
import 'top_bar_frost.dart';
import 'up_next_stage.dart';

/// Shortest side of a window that is a phone, held either way.
const double _phoneShortestSide = 600;

/// Height of the upright player column below which the volume row drops:
/// the controls with it take about 370 at the default text size, and the
/// cover or lyrics keep a strip. Larger text needs a taller column.
const double _volumeMinColumnHeight = 420;

/// Height of the upright column below which the compact player takes it:
/// the controls without the volume row take about 306 and keep a strip.
const double _fullColumnMinHeight = 350;

/// Whether this is a phone, held either way.
bool materialPhone(BuildContext context) =>
    MediaQuery.sizeOf(context).shortestSide < _phoneShortestSide;

/// Whether the Material player takes its phone form, on a [materialPhone]
/// held upright: plain transport and footer, a header without a title.
bool materialPhonePlayer(BuildContext context) =>
    materialPhone(context) && !playerLandscape(MediaQuery.sizeOf(context));

class MaterialPlayerLayout extends StatelessWidget {
  const MaterialPlayerLayout({
    super.key,
    required this.mediaItem,
    required this.seekPreview,
    required this.colorScheme,
    required this.showLyrics,
    required this.lyricsBuilder,
    required this.onOpenQueue,
    this.onOpenLyrics,
    this.fullScreenArtwork = false,
    this.titleTop,
    this.above = 0,
    this.landscapeLyricsArtwork = false,
    this.barHeight = 0,
    this.immersive = false,
    this.compactPlayer = false,
    this.onCompactPlayerTouch,
  });

  final MediaItem mediaItem;
  final ValueNotifier<Duration?> seekPreview;
  final ColorScheme colorScheme;
  final bool showLyrics;
  final WidgetBuilder lyricsBuilder;
  final VoidCallback onOpenQueue;
  final VoidCallback? onOpenLyrics;

  /// The page backdrop paints the cover; this area only keeps its gestures.
  final bool fullScreenArtwork;

  /// Told where the title starts on the page, for the shade behind it on a
  /// [fullScreenArtwork] cover.
  final ValueNotifier<double?>? titleTop;

  /// How far below the top of the page this layout starts.
  final double above;

  /// How much of the top the page's own bar covers. The lyrics pass under
  /// it to the top of the screen; everything else stays below.
  final double barHeight;

  /// Replaces landscape track details with artwork alongside the lyrics.
  final bool landscapeLyricsArtwork;

  /// Lyrics left idle while playing: the title and controls fold away so
  /// the lyrics fill the column.
  final bool immersive;

  /// Immersive portrait lyrics shrink the title and controls to a smaller
  /// player instead of folding them away entirely.
  final bool compactPlayer;

  /// A touch landed on the compact player, before the page's own listener
  /// sees it.
  final VoidCallback? onCompactPlayerTouch;

  @override
  Widget build(BuildContext context) => MediaQuery.removePadding(
    context: context,
    removeTop: barHeight > 0,
    child: Builder(builder: _build),
  );

  Widget _belowBar(Widget child) => Padding(
    padding: EdgeInsets.only(top: barHeight),
    child: child,
  );

  /// [lyrics] running on under the page's bar, softened there by the same
  /// frost as other pages' bars, or fading out behind it without blur. Once
  /// the bar's buttons hide, the lines stay clear up to the status bar,
  /// which keeps a thin blur.
  Widget _underBar(Widget lyrics) => Consumer(
    builder: (context, ref, lyrics) {
      final blur = ref.watch(backdropBlurEnabledProvider);
      // In step with the buttons it is there for.
      final motion = PlayerLyricsControlsVisibility.motion(context);
      return TweenAnimationBuilder<double>(
        tween: Tween(end: immersive ? 1 : 0),
        duration: motion.duration,
        curve: motion.curve,
        child: lyrics,
        builder: (context, progress, lyrics) {
          final hidden = progress.clamp(0.0, 1.0);
          final bar = barHeight - kToolbarHeight * hidden;
          double toward(double shown, double thin) =>
              shown + (thin - shown) * hidden;
          return LyricsRoomAbove(
            height: barHeight,
            fade: blur
                ? LyricsRoomAbove.noFade
                // Nearly gone where they reach the bar's buttons.
                : (clear: toward(barHeight - 36, 0), whole: bar),
            child: Stack(
              fit: StackFit.expand,
              children: [
                lyrics!,
                if (blur)
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    height: bar,
                    child: TopBarFrost(
                      color: Colors.transparent,
                      sigma: toward(TopBarFrost.blurSigma, 5),
                      feather: toward(TopBarFrost.featherBelow, 8),
                    ),
                  ),
              ],
            ),
          );
        },
      );
    },
    child: lyrics,
  );

  Widget _build(BuildContext context) {
    // The footer folds away one frame at a time. Let the lyrics take that
    // room without rebuilding the lyrics, title and transport at each height.
    final plainLyrics = Builder(builder: lyricsBuilder);
    final lyrics = barHeight > 0 ? _underBar(plainLyrics) : plainLyrics;
    final landscape = playerLandscape(MediaQuery.sizeOf(context));
    final artworkBesideLyrics = landscapeLyricsArtwork && landscape;
    final landscapeHeader = artworkBesideLyrics
        ? _metadataAndControls(context, compact: true, showControls: false)
        : const <Widget>[];
    Widget column({required bool showVolume}) => Builder(
      builder: (context) => Column(
        mainAxisSize: MainAxisSize.min,
        children: _metadataAndControls(context, showVolume: showVolume),
      ),
    );
    final withVolume = column(showVolume: true);
    final withoutVolume = column(showVolume: false);
    late final compactBar = PlayerCompactBar(
      mediaItem: mediaItem,
      seekPreview: seekPreview,
      colorScheme: colorScheme,
      onOpenQueue: onOpenQueue,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final height = constraints.maxHeight - barHeight;
        final dpr = MediaQuery.devicePixelRatioOf(context);
        int decodeWidth(double size) => math.max(1, (size * dpr).round());
        late final change = playerTrackChangeMotion(context);
        late final scale = AppMotion.spatialSlow(context, change);
        Widget picture(
          MediaItem item,
          double side,
          double? decodeSize,
        ) => SizedBox(
          width: side,
          height: side,
          // A track change keeps the old cover until the new one has a frame.
          child: PlayerArtwork(
            artUri: item.artUri?.toString(),
            trackAnimation: item.extras?[kOwnCoverMovesExtra] as String?,
            colorScheme: colorScheme,
            cacheWidth: decodeWidth(decodeSize ?? side),
            crossfade: change,
            crossfadeScale: scale,
          ),
        );

        Widget artworkAt(double artSize, {double? decodeSize}) =>
            fullScreenArtwork
            ? const PlayerArtworkDragRegion(
                child: ColoredBox(
                  color: Colors.transparent,
                  child: SizedBox.expand(),
                ),
              )
            : Center(
                child: PlayerArtworkDragRegion(
                  child: Consumer(
                    builder: (context, ref, artwork) {
                      final resting =
                          !ref.watch(playbackPlayingProvider) &&
                          !ref.watch(playbackLoadingProvider);
                      // The small cover of a short window keeps a corner in
                      // proportion.
                      final radius = artSize < 96
                          ? (resting ? 16.0 : 12.0)
                          : (resting ? 40.0 : 20.0);
                      // The panel-sized cover follows the slow spatial
                      // spring.
                      final motion = AppMotion.spatialSlow(
                        context,
                        const AppMotionSpec(Duration.zero, Curves.linear),
                      );
                      return AnimatedScale(
                        scale: resting ? 0.9 : 1,
                        duration: motion.duration,
                        curve: motion.curve,
                        // A phone's cover grows out of the mini player's in
                        // place, under the title.
                        child: UpNextPart(
                          role: UpNextPartRole.cover,
                          corner: radius,
                          pictureWidth: decodeWidth(decodeSize ?? artSize),
                          child: PlayerMorphPart(
                            role: PlayerMorphRole.cover,
                            child: TweenAnimationBuilder<double>(
                              tween: Tween(end: radius),
                              duration: motion.duration,
                              curve: motion.curve,
                              builder: (context, radius, artwork) => ClipRRect(
                                borderRadius: BorderRadius.circular(radius),
                                child: artwork,
                              ),
                              child: RepaintBoundary(child: artwork),
                            ),
                          ),
                        ),
                      );
                    },
                    child: picture(mediaItem, artSize, decodeSize),
                  ),
                ),
              );

        Widget cover() => LayoutBuilder(
          key: const ValueKey('material-player-cover'),
          builder: (context, area) => Consumer(
            builder: (context, ref, _) {
              final scale = ref.watch(
                settingsProvider.select((s) => s.coverSize),
              );
              final width = math.min(
                playerCoverMaxSize(context),
                area.maxWidth - 64,
              );
              final side = math.max(0.0, math.min(width, area.maxHeight - 24));
              // Beside the lyrics the cover grows as the bars fold. Share
              // one decode at its widest size through the whole motion.
              return artworkAt(
                side * scale,
                decodeSize: artworkBesideLyrics ? width * scale : null,
              );
            },
          ),
        );

        Widget visual() => _PlayerPanels(
          mediaId: mediaItem.id,
          lyrics: showLyrics,
          child: showLyrics
              ? KeyedSubtree(
                  key: const ValueKey('material-player-lyrics'),
                  child: lyrics,
                )
              : _belowBar(cover()),
        );

        // Tablet/landscape: artwork pane left, metadata and controls right,
        // instead of one narrow column in a sea of empty space.
        // A phone on its side: the pane's controls shrink to fit and leave
        // the volume to the hardware buttons, as a short portrait phone does.
        final short = isShortWindow(MediaQuery.sizeOf(context));
        final twoPane =
            landscape ||
            (constraints.maxWidth >= 720 && constraints.maxWidth > height);
        if (twoPane) {
          if (artworkBesideLyrics) {
            return Row(
              key: const ValueKey('material-landscape-artwork-lyrics'),
              children: [
                Expanded(child: cover()),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    child: Column(
                      children: [
                        ...landscapeHeader,
                        Expanded(
                          child: _PlayerPanels(
                            mediaId: mediaItem.id,
                            lyrics: showLyrics,
                            child: showLyrics
                                ? KeyedSubtree(
                                    key: const ValueKey('landscape-lyrics'),
                                    child: lyrics,
                                  )
                                : short
                                ? PlayerFittedPane(
                                    key: const ValueKey('landscape-controls'),
                                    children: _metadataAndControls(
                                      context,
                                      compact: true,
                                      showMetadata: false,
                                      showVolume: false,
                                    ),
                                  )
                                : LayoutBuilder(
                                    key: const ValueKey('landscape-controls'),
                                    builder: (context, area) =>
                                        SingleChildScrollView(
                                          child: ConstrainedBox(
                                            constraints: BoxConstraints(
                                              minHeight: area.maxHeight,
                                            ),
                                            child: Column(
                                              mainAxisAlignment:
                                                  MainAxisAlignment.center,
                                              children: _metadataAndControls(
                                                context,
                                                compact: true,
                                                showMetadata: false,
                                              ),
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
              ],
            );
          }
          return Row(
            children: [
              Expanded(child: visual()),
              if (short)
                Expanded(
                  child: _belowBar(
                    PlayerFittedPane(
                      children: _metadataAndControls(
                        context,
                        compact: true,
                        showVolume: false,
                      ),
                    ),
                  ),
                )
              else
                Expanded(
                  child: _belowBar(
                    SingleChildScrollView(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(minHeight: height - 32),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: _metadataAndControls(
                            context,
                            compact: true,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          );
        }

        // A short window, as a flip phone's cover screen, has no room for a
        // cover over the controls: the compact player with a small cover
        // fills it, and the lyrics take all of it.
        if (materialPlayerShort(context) || height < _fullColumnMinHeight) {
          return _PlayerPanels(
            mediaId: mediaItem.id,
            lyrics: showLyrics,
            child: showLyrics
                ? KeyedSubtree(
                    key: const ValueKey('material-player-lyrics'),
                    child: lyrics,
                  )
                // Larger text than the window holds scrolls.
                : _belowBar(
                    SingleChildScrollView(
                      key: const ValueKey('material-player-short'),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(minHeight: height),
                        // Not centred: the bar spreads spare height between
                        // its parts rather than above and below them.
                        child: PlayerQueueSwipeRegion(
                          onOpenQueue: onOpenQueue,
                          child: PlayerCompactBar(
                            mediaItem: mediaItem,
                            seekPreview: seekPreview,
                            colorScheme: colorScheme,
                            leading: SizedBox.square(
                              dimension: 48,
                              child: artworkAt(48),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
          );
        }

        // Every upright phone keeps the volume row at any Interface size.
        // Only a column too short for it leaves it to the keys.
        final showVolume =
            height >=
            MediaQuery.textScalerOf(context).scale(_volumeMinColumnHeight);
        const titleGap = 12.0;
        final titleTop = fullScreenArtwork ? this.titleTop : null;
        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Column(
            children: [
              Expanded(
                child: titleTop == null
                    ? visual()
                    : PlayerTitleTopFinder(
                        titleTop: titleTop,
                        above: above,
                        gap: titleGap,
                        child: visual(),
                      ),
              ),
              PlayerLyricsControlsCollapse(
                hidden: immersive && showLyrics,
                child: Padding(
                  padding: const EdgeInsets.only(top: titleGap),
                  child: PlayerQueueSwipeRegion(
                    onOpenQueue: onOpenQueue,
                    child: showVolume ? withVolume : withoutVolume,
                  ),
                ),
              ),
              // Unfolds as the full controls fold, in the same motion. Its
              // timeline rests while folded, and touches on it keep it
              // compact instead of restoring the full player.
              if (compactPlayer)
                PlayerLyricsControlsCollapse(
                  hidden: !(immersive && showLyrics),
                  child: TickerMode(
                    enabled: immersive && showLyrics,
                    child: Listener(
                      onPointerDown: (_) => onCompactPlayerTouch?.call(),
                      child: PlayerQueueSwipeRegion(
                        onOpenQueue: onOpenQueue,
                        child: compactBar,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  /// [child] changing size on [motion]. Reduced motion takes no time, which
  /// `AnimatedSize` cannot lay out, so the child then resizes by itself.
  /// A phone's title, drawn at [fontSize], travels in from the mini player.
  static Widget _resized(
    AppMotionSpec motion,
    Widget child, {
    required double fontSize,
  }) => PlayerMorphPart(
    role: PlayerMorphRole.title,
    fontSize: fontSize,
    child: RepaintBoundary(
      child: motion.duration == Duration.zero
          ? child
          : AnimatedSize(
              duration: motion.duration,
              curve: motion.curve,
              alignment: AlignmentDirectional.topStart,
              child: child,
            ),
    ),
  );

  /// Title/artist, seek slider, transport buttons and volume, shared by the
  /// portrait column and the landscape right pane.
  List<Widget> _metadataAndControls(
    BuildContext context, {
    bool compact = false,
    bool showVolume = true,
    bool showMetadata = true,
    bool showControls = true,
  }) {
    final titleResize = AppMotion.spatialSlow(
      context,
      AppMotionSpec(
        MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 300),
        Curves.easeInOutCubic,
      ),
    );
    final phone = materialPhonePlayer(context);
    // A phone's artist line stays quiet under the bold title.
    final subtitleStyle =
        (phone
                ? Theme.of(context).textTheme.bodyLarge
                : Theme.of(context).textTheme.titleMedium)
            ?.copyWith(color: colorScheme.onSurfaceVariant);
    final titleSize = MediaQuery.textScalerOf(context).scale(
      (compact
                  ? Theme.of(context).textTheme.titleLarge
                  : Theme.of(context).textTheme.headlineSmall)
              ?.fontSize ??
          24,
    );
    final subtitleSize = MediaQuery.textScalerOf(context)
        .scale(subtitleStyle?.fontSize ?? 16);
    return [
      if (showMetadata) ...[
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // A skip the app started crossfades in place. When the next
              // title takes another number of lines, the block resizes
              // on the slow spatial spring as the old title leaves.
              _resized(
                titleResize,
                QueuedTrackCrossfade(
                  trackKey: mediaItem.id,
                  alignment: AlignmentDirectional.topStart,
                  child: SizedBox(
                    width: double.infinity,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        UpNextPart(
                          role: UpNextPartRole.title,
                          fontSize: titleSize,
                          child: _GroupLink(
                            mediaItem: mediaItem,
                            group: TrackGroup.album,
                            child: Text(
                              mediaItem.title,
                              style:
                                  (compact
                                          ? Theme.of(context)
                                                .textTheme
                                                .titleLarge
                                          : Theme.of(context)
                                                .textTheme
                                                .headlineSmall)
                                      ?.copyWith(
                                        fontWeight: FontWeight.bold,
                                        color: colorScheme.onSurface,
                                      ),
                              maxLines: compact ? 1 : 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                        SizedBox(height: compact ? 4 : 6),
                        UpNextPart(
                          role: UpNextPartRole.artist,
                          fontSize: subtitleSize,
                          child: _GroupLink(
                            mediaItem: mediaItem,
                            group: TrackGroup.artist,
                            child: Text(
                              mediaItem.artist ?? tr('Unknown artist'),
                              style: subtitleStyle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                fontSize: titleSize,
              ),
              // Outside the crossfade: the line keeps its row from one
              // song to the next, so a skip moves nothing around it.
              if (!showLyrics && !compact)
                _band(
                  Consumer(
                    builder: (context, ref, _) {
                      final track = ref.watch(playingTrackProvider);
                      if (track == null ||
                          !ref.watch(
                            lyricsSettingsProvider.select(
                              (s) => s.playerShowLyricSnippet,
                            ),
                          )) {
                        return const SizedBox.shrink();
                      }
                      return PlayerLyricPreview(
                        track: track,
                        seekPreview: seekPreview,
                        onTap: onOpenLyrics ?? () {},
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
        SizedBox(height: compact ? 12 : 24),
      ],
      // They rise with a phone's surface as it opens.
      if (showControls)
        ...[
          // Unkeyed: a skip keeps the pressed button, and the line glides
          // back from where it was.
          PlayerPlaybackControls(
            mediaId: mediaItem.id,
            duration: mediaItem.duration ?? Duration.zero,
            seekPreview: seekPreview,
            colorScheme: colorScheme,
            compact: compact,
            phoneLayout: phone && !compact,
          ),
          if (showVolume)
            // The player menu can hide it; the hardware buttons still apply.
            // The gap stays so the transport keeps its room above the
            // footer. A phone shows it only once chosen.
            Consumer(
              builder: (context, ref, _) => Padding(
                padding: EdgeInsets.only(top: compact ? 8 : 12),
                child: ref.watch(playerShowsVolumeProvider)
                    ? const PlayerVolumeControl()
                    : null,
              ),
            )
          else if (compact)
            // A phone on its side: the wide transport ends right over the
            // footer's buttons.
            const SizedBox(height: 12),
        ].map(_band),
    ];
  }

  /// A part of the controls, which rise with a phone's surface. Its picture
  /// only moves, so the buttons are not painted again on every frame.
  static Widget _band(Widget child) => PlayerMorphPart(
    role: PlayerMorphRole.band,
    child: RepaintBoundary(child: child),
  );
}

/// A tap leads to the playing song's album or artist, where it has one.
class _GroupLink extends ConsumerWidget {
  const _GroupLink({
    required this.mediaItem,
    required this.group,
    required this.child,
  });

  final MediaItem mediaItem;
  final TrackGroup group;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The song before keeps its line for a moment, not its links.
    final current =
        ref.watch(currentMediaItemProvider.select((item) => item.value?.id)) ==
        mediaItem.id;
    final open = current
        ? openGroupOf(ref, ref.watch(playingTrackProvider), group)
        : null;
    return GestureDetector(
      onTap: open == null
          ? null
          : () {
              Navigator.of(context).pop();
              open();
            },
      child: child,
    );
  }
}

/// The player has just two panels. Reversing their fade can keep the same
/// lyric scroll position and artwork, even through several quick taps.
class _PlayerPanels extends StatefulWidget {
  const _PlayerPanels({
    required this.mediaId,
    required this.lyrics,
    required this.child,
  });

  final String mediaId;
  final bool lyrics;
  final Widget child;

  @override
  State<_PlayerPanels> createState() => _PlayerPanelsState();
}

class _PlayerPanelsState extends State<_PlayerPanels>
    with SingleTickerProviderStateMixin {
  late final _lyrics = AnimationController(
    vsync: this,
    value: widget.lyrics ? 1 : 0,
  )..addStatusListener(_settled);
  late final _other = ReverseAnimation(_lyrics);
  Widget? _leaving;
  bool _lyricsOnTop = false;

  bool get _moves =>
      MaterialMotionScope.allows(context, MaterialMotionTier.mid) &&
      TickerMode.valuesOf(context).enabled;

  void _settled(AnimationStatus status) {
    if (_leaving != null && !status.isAnimating) {
      setState(() => _leaving = null);
    }
  }

  void _finish() {
    _leaving = null;
    _lyrics.value = widget.lyrics ? 1 : 0;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_leaving != null && !_moves) _finish();
  }

  @override
  void didUpdateWidget(_PlayerPanels oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.mediaId != widget.mediaId) {
      if (_leaving != null || oldWidget.lyrics != widget.lyrics) _finish();
      return;
    }
    if (oldWidget.lyrics == widget.lyrics) return;
    if (!_moves) return _finish();
    final fade = AppMotion.effects(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    // Keep the paint order through a reversal. Even with unchanged opacity,
    // putting the other translucent layer in front would flash for a frame.
    if (_leaving == null) _lyricsOnTop = widget.lyrics;
    _leaving = oldWidget.child;
    _lyrics.duration = fade.duration;
    if (widget.lyrics) {
      _lyrics.animateTo(1, curve: fade.curve);
    } else {
      _lyrics.animateBack(0, curve: fade.curve);
    }
  }

  @override
  void dispose() {
    _lyrics.dispose();
    super.dispose();
  }

  // Both sides are still visible. Muting the outgoing side before it has
  // faded would replace a live cover with its poster and hide lyric dots.
  // Only the incoming side can receive input.
  Widget _panel(bool lyrics, Widget child) {
    final active = widget.lyrics == lyrics;
    return FadeTransition(
      key: ValueKey(lyrics),
      opacity: lyrics ? _lyrics : _other,
      child: ExcludeFocus(
        excluding: !active,
        child: ExcludeSemantics(
          excluding: !active,
          child: IgnorePointer(ignoring: !active, child: child),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final current = _panel(widget.lyrics, widget.child);
    final old = _leaving;
    final leaving = old == null ? null : _panel(!widget.lyrics, old);
    return Stack(
      alignment: Alignment.center,
      children: leaving == null
          ? [current]
          : _lyricsOnTop == widget.lyrics
          ? [leaving, current]
          : [current, leaving],
    );
  }
}
