import 'dart:async';
import 'dart:math' as math;

import 'package:audio_service/audio_service.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/theme/app_look.dart';
import '../../core/theme/cover_accent.dart';
import '../../core/tr.dart';
import '../../core/widgets/artwork.dart';
import '../../third_party/mornye/drag_region.dart';
import '../../third_party/mornye/glass_press.dart';
import '../../third_party/mornye/material/expressive_playback_transport.dart';
import '../../third_party/mornye/material/floating_player_card.dart';
import '../../third_party/mornye/material/holiday_snow.dart';
import '../../third_party/mornye/material/look_icon.dart';
import '../../third_party/mornye/material/mini_player_handoff.dart';
import '../../third_party/mornye/material/player_artwork_theme.dart';
import '../../third_party/mornye/material/player_morph.dart';
import '../../third_party/mornye/motion.dart';
import '../../third_party/mornye/overflow_marquee.dart';
import '../../third_party/mornye/player_track_crossfade.dart';
import '../../third_party/mornye/track_swipe.dart';
import '../../third_party/spotiflac/mornye_chrome.dart';
import '../../third_party/spotiflac/mornye_theme.dart';
import '../../third_party/spotiflac/runtime_profile_provider.dart';
import 'now_playing_route.dart';
import 'now_playing_screen.dart';
import 'playback_mapping.dart';
import 'player_cover.dart';
import 'playing_track_menu.dart';

/// Height of the mini-player while the tabs are showing. Folded, it is 52,
/// level with the round buttons on either side of it.
const kMiniPlayerHeight = 48.0;

/// The player bar that sits on top of the navigation bar while something is
/// loaded. It takes no space when the queue is empty.
///
/// A tap opens the full player, which grows out of this bar; pulled up, the
/// player follows the finger. A sideways swipe goes to the next or the
/// previous track, or, while the music is paused, puts the player away and
/// clears the queue. A hold opens a menu for the track.
///
/// Laid out as Mornye's: a glass capsule that gives under a press, with the
/// cover, a title and artist that scroll to their end and back when they
/// don't fit, play/pause and, when there is room, next.
class MiniPlayer extends ConsumerStatefulWidget {
  const MiniPlayer({super.key, this.compact = false, this.bottomPadding = 8});

  /// Squeezed between the two side buttons while the tabs are folded away.
  final bool compact;
  final double bottomPadding;

  @override
  ConsumerState<MiniPlayer> createState() => _MiniPlayerState();
}

class _MiniPlayerState extends ConsumerState<MiniPlayer>
    with SingleTickerProviderStateMixin {
  /// A flick up this fast opens the player, in pixels a second.
  static const _flick = 300.0;

  /// Pulled up this far, letting go opens it.
  static const _pull = 48.0;

  /// How far open a pull has the player.
  late final AnimationController _open = AnimationController(vsync: this)
    ..addListener(() => _pulled?.followDragUp(_open.value));
  final _haptic = SwipeCommitHaptic();
  double _dragUp = 0;

  /// The player being pulled up, shown over the app until it is let go.
  NowPlayingRoute? _pulled;
  OverlayEntry? _preview;

  /// The menu's card has taken the bar's place.
  final _lifted = ValueNotifier(false);

  /// The song the Material card goes on showing as it leaves, once the queue
  /// is cleared, and the song it showed last.
  MediaItem? _leaving;
  MediaItem? _lastShown;
  bool _builtOnce = false;

  /// Where a cover carried down from a Home card lands.
  late final MiniPlayerCoverSlot _handoffSlot = (
    bounds: () {
      final box = miniPlayerCoverKey.currentContext?.findRenderObject();
      return mounted && _leaving == null && box is RenderBox && box.hasSize
          ? box.localToGlobal(Offset.zero) & box.size
          : null;
    },
    radius: 10,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    context.isMaterialLook
        ? MiniPlayerHandoff.attachSlot(this, _handoffSlot)
        : MiniPlayerHandoff.detachSlot(this);
  }

  @override
  void dispose() {
    MiniPlayerHandoff.detachSlot(this);
    _preview?.remove();
    if (_pulled case final pulled?) Future.microtask(pulled.cancelDragUp);
    _open.dispose();
    _lifted.dispose();
    super.dispose();
  }

  void _openPlayer() {
    if (_pulled != null) return _letGo(open: true, velocity: 0);
    showNowPlaying(context);
  }

  void _startPull(DragStartDetails _) {
    _haptic.update(false);
    _open.stop();
    // One still on its way back is taken over where it is.
    _dragUp = _pulled == null ? 0 : _open.value * _pulled!.dragUpRange;
  }

  void _updatePull(DragUpdateDetails details) {
    _dragUp -= details.primaryDelta ?? 0;
    _haptic.update(_dragUp > _pull);
    if (MediaQuery.disableAnimationsOf(context)) return;
    if (_pulled == null && _dragUp > 0) {
      final route = nowPlayingRoute();
      if (!route.startDragUp(context)) return;
      _pulled = route;
      _open.value = 0;
      Overlay.of(context, rootOverlay: true).insert(
        _preview = OverlayEntry(
          builder: (_) => AnimatedBuilder(
            animation: _open,
            builder: (_, _) => route.dragUpPreview(_open.value),
          ),
        ),
      );
    }
    if (_pulled case final pulled?) {
      _open.value = (_dragUp / pulled.dragUpRange).clamp(
        0.0,
        NowPlayingRoute.maxDragUp,
      );
    }
  }

  void _endPull([DragEndDetails? details]) {
    final travel = _dragUp;
    _dragUp = 0;
    final velocity = -(details?.primaryVelocity ?? 0);
    _letGo(
      open:
          details != null &&
          (velocity > _flick || (velocity >= 0 && travel > _pull)),
      velocity: velocity,
    );
  }

  void _letGo({required bool open, required double velocity}) {
    final pulled = _pulled;
    if (open) {
      if (pulled == null) {
        showNowPlaying(context);
        return;
      }
      pulled.continueFrom(_open.value, velocity / pulled.dragUpRange);
      _removePreview();
      Navigator.of(context, rootNavigator: true).push(pulled);
    } else if (pulled != null) {
      _open
          .animateWith(
            SpringSimulation(
              MornyeMotion.standardSpring,
              _open.value,
              0,
              (velocity / pulled.dragUpRange).clamp(-6.0, 2.0),
              tolerance: const Tolerance(distance: 0.001, velocity: 0.01),
              snapToEnd: true,
            ),
          )
          .orCancel
          .then((_) {
            if (_pulled != pulled) return;
            _removePreview();
            pulled.cancelDragUp();
          }, onError: (_) {});
    }
  }

  void _removePreview() {
    _open.stop();
    _preview?.remove();
    _preview = null;
    _pulled = null;
  }

  void _swiped(DragEndDetails details, double travel) {
    final velocity = details.primaryVelocity ?? 0;
    final flicked = velocity.abs() >= 550;
    if (travel.abs() < PlayerTrackSwipe.followCommitDistance && !flicked) {
      return;
    }
    final handler = ref.read(audioHandlerProvider);
    final state = ref.read(playbackStateProvider).value;
    if (!(state?.playing ?? false)) {
      if (!_isLoading(state)) unawaited(handler.clearQueue());
      return;
    }
    (flicked ? velocity : travel) < 0
        ? handler.skipToNext()
        : handler.skipToPrevious();
  }

  static final _coverAway = Listenable.merge([
    playerCoverFlying,
    MiniPlayerHandoff.coverAway,
  ]);

  static bool _isLoading(PlaybackState? state) =>
      state?.processingState == AudioProcessingState.loading ||
      state?.processingState == AudioProcessingState.buffering;

  Rect? _bounds() {
    final box = miniPlayerSurfaceKey.currentContext?.findRenderObject();
    return box is RenderBox && box.hasSize
        ? box.localToGlobal(Offset.zero) & box.size
        : null;
  }

  @override
  Widget build(BuildContext context) {
    final live = ref.watch(currentMediaItemProvider).value;
    final material = context.isMaterialLook;
    // The Material card rises in with the first song and sinks away with the
    // last one.
    final arriving = _builtOnce && _lastShown == null;
    if (live != null) {
      _leaving = null;
    } else if (_lastShown != null &&
        material &&
        !MediaQuery.disableAnimationsOf(context)) {
      _leaving = _lastShown;
    }
    _builtOnce = true;
    _lastShown = live;
    final mediaItem = live ?? _leaving;
    if (mediaItem == null) return const SizedBox.shrink();

    final (isPlaying, isLoading) = ref.watch(
      playbackStateProvider.select(
        (state) => (state.value?.playing ?? false, _isLoading(state.value)),
      ),
    );
    final track = ref.watch(playingTrackProvider);
    // Worked out before the player opens, which would start out grey.
    ref.listen(coverToneProvider, (_, _) {});
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final compact = widget.compact;
    final coverSize = material ? 44.0 : kMiniPlayerCover;
    // A moving title re-filters the glass around it, so it rests after this.
    const marqueeCycles = 2;
    final change = MediaQuery.disableAnimationsOf(context)
        ? MotionSpec.still
        : MornyeMotion.effects;

    final cover = SizedBox.square(
      key: miniPlayerCoverKey,
      dimension: coverSize,
      child: ListenableBuilder(
        listenable: _coverAway,
        builder: (context, child) => Opacity(
          opacity:
              playerCoverFlying.value ||
                  material && MiniPlayerHandoff.coverAway.value
              ? 0
              : 1,
          child: child,
        ),
        // It fades over to the next track's.
        child: AnimatedSwitcher(
          duration: change.duration,
          switchInCurve: change.curve,
          switchOutCurve: change.leaving,
          child: Artwork(
            key: ValueKey(mediaItem.artUri),
            path: artUriToPathOrUrl(mediaItem.artUri),
            size: coverSize,
            radius: material ? 10 : 6,
          ),
        ),
      ),
    );

    // The lines follow a sideways swipe; the cover stays.
    final titles = PlayerTrackCrossfade(
      trackKey: mediaItem.id,
      child: PlayerTrackSwipeTitles(
        current: mediaItem,
        builder: (item) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            OverflowMarquee(
              resetKey: (item.id, item.title),
              maxCycles: marqueeCycles,
              playing: isPlaying,
              revealOverflowOnly: true,
              child: Text(
                item.title,
                style: (material ? textTheme.bodyLarge : textTheme.titleSmall)
                    ?.copyWith(fontWeight: FontWeight.w600),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            OverflowMarquee(
              resetKey: (item.id, item.artist),
              maxCycles: marqueeCycles,
              playing: isPlaying,
              revealOverflowOnly: true,
              child: Text(
                item.artist ?? '',
                style: material
                    ? textTheme.bodyMedium?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      )
                    : textTheme.bodySmall?.copyWith(
                        color: Color.lerp(
                          colorScheme.onSurfaceVariant,
                          colorScheme.onSurface,
                          colorScheme.brightness == Brightness.dark ? 0.7 : 0.6,
                        ),
                      ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );

    final surface = Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: _openPlayer,
        onLongPress: () => showMiniPlayerMenu(
          context,
          ref,
          item: mediaItem,
          track: track,
          anchor: _bounds(),
          cover: const PlayerCover(),
          onOpenPlayer: _openPlayer,
          onLift: (lifted) {
            if (mounted) _lifted.value = lifted;
          },
        ),
        child: material
            ? _MaterialCard(
                item: mediaItem,
                cover: cover,
                titles: KeyedSubtree(key: miniPlayerTitleKey, child: titles),
                playing: isPlaying,
                loading: isLoading,
              )
            : Padding(
                padding: EdgeInsets.symmetric(horizontal: compact ? 8 : 12),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: compact ? 52 : kMiniPlayerHeight,
                  ),
                  child: Row(
                    children: [
                      cover,
                      SizedBox(width: compact ? 8 : 12),
                      // A scrolling title only repaints the two lines.
                      Expanded(child: RepaintBoundary(child: titles)),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        textDirection: TextDirection.ltr,
                        children: [
                          IconButton(
                            color: colorScheme.onSurface,
                            tooltip: isPlaying ? tr('Pause') : tr('Play'),
                            icon: isLoading
                                ? const SizedBox.square(
                                    dimension: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.5,
                                    ),
                                  )
                                : LookIcon(
                                    isPlaying
                                        ? CupertinoIcons.pause_fill
                                        : CupertinoIcons.play_fill,
                                  ),
                            onPressed: isLoading
                                ? null
                                : () {
                                    final handler = ref.read(
                                      audioHandlerProvider,
                                    );
                                    isPlaying
                                        ? handler.pause()
                                        : handler.play();
                                  },
                          ),
                          if (!compact)
                            IconButton(
                              color: colorScheme.onSurface,
                              tooltip: tr('Next'),
                              icon: const LookIcon(CupertinoIcons.forward_fill),
                              onPressed: () =>
                                  ref.read(audioHandlerProvider).skipToNext(),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
      ),
    );

    final card = MornyeGlassPress(
      radius: material ? 20 : 32,
      child: MornyeGlass.navigation(
        key: miniPlayerSurfaceKey,
        radius: material ? 20 : 32,
        strongTint: true,
        tintOpacity: MornyeTheme.chromeOpacity(context),
        blurEnabled: ref.watch(mornyeBlurEnabledProvider),
        refracts: ref.watch(mornyeFullLiquidGlassProvider),
        child: surface,
      ),
    );

    final bar = Padding(
      padding: EdgeInsets.only(bottom: widget.bottomPadding),
      // A player dragged shut lands on the bar, which gives a little.
      child: AnimatedBuilder(
        animation: Listenable.merge([miniPlayerDip, _lifted]),
        builder: (context, child) => Transform.translate(
          offset: Offset(0, math.min(miniPlayerDip.value, 12)),
          child: Opacity(opacity: _lifted.value ? 0 : 1, child: child),
        ),
        child: PlayerTrackSwipe.follow(
          trackId: mediaItem.id,
          onRelease: _swiped,
          child: PlayerDragRegion(
            axis: Axis.vertical,
            onStart: _startPull,
            onUpdate: _updatePull,
            onEnd: _endPull,
            onCancel: () {
              if (mounted) _endPull();
            },
            child: PlayerTrackSwipeRegion(
              // Holiday snow settles on the Material card's top edge.
              child: material
                  ? SnowLedge(radius: 20, open: live != null, child: card)
                  : card,
            ),
          ),
        ),
      ),
    );
    if (!material) return bar;
    return FloatingPresence(
      shown: live != null,
      arriving: arriving,
      onGone: () {
        if (mounted) setState(() => _leaving = null);
      },
      child: bar,
    );
  }
}

/// The Material card's content once more, for the player growing out of it.
/// It keeps still, and shows what [PlayerMorphCopy] asks for.
class MiniPlayerCopy extends ConsumerWidget {
  const MiniPlayerCopy({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final item = ref.watch(currentMediaItemProvider).value;
    if (item == null) return const SizedBox.shrink();
    final (playing, loading) = ref.watch(
      playbackStateProvider.select(
        (state) => (
          state.value?.playing ?? false,
          _MiniPlayerState._isLoading(state.value),
        ),
      ),
    );
    final copy = PlayerMorphCopy.maybeOf(context);
    final held = copy?.held ?? true ? 1.0 : 0.0;
    final theme = Theme.of(context);
    Widget line(String text, TextStyle? style) => Text(
      text,
      style: style,
      maxLines: 1,
      softWrap: false,
      overflow: TextOverflow.clip,
    );
    return Material(
      type: MaterialType.transparency,
      child: _MaterialCard(
        item: item,
        controls: copy?.fading ?? 1,
        cover: Opacity(
          opacity: held,
          child: Artwork(
            path: artUriToPathOrUrl(item.artUri),
            size: 44,
            radius: 10,
          ),
        ),
        titles: Opacity(
          opacity: held,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              line(
                item.title,
                theme.textTheme.bodyLarge?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              line(
                item.artist ?? '',
                theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        playing: playing,
        loading: loading,
      ),
    );
  }
}

/// The Material card: the player's boxed pair in the colours of the cover,
/// and how far the song is along the lower edge.
class _MaterialCard extends ConsumerWidget {
  const _MaterialCard({
    required this.item,
    required this.cover,
    required this.titles,
    required this.playing,
    required this.loading,
    this.controls = 1,
  });

  final MediaItem item;
  final Widget cover;
  final Widget titles;
  final bool playing;
  final bool loading;

  /// How much the buttons and the progress show.
  final double controls;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final art = artUriToPathOrUrl(item.artUri);
    final handler = ref.read(audioHandlerProvider);
    return Stack(
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 64),
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(10, 8, 4, 8),
            child: Row(
              children: [
                cover,
                const SizedBox(width: 12),
                Expanded(child: RepaintBoundary(child: titles)),
                const SizedBox(width: 4),
                // Inset as far from the card's end as the cover is from its
                // start. The pair alone follows the cover.
                Padding(
                  padding: const EdgeInsetsDirectional.only(start: 4, end: 6),
                  child: Opacity(
                    opacity: controls,
                    child: PlayerArtworkTheme(
                      artUri: art,
                      child: Builder(
                        builder: (context) => ExpressivePlaybackTransport(
                          colorScheme: Theme.of(context).colorScheme,
                          playing: playing,
                          loading: loading,
                          mini: true,
                          playTooltip: playing ? tr('Pause') : tr('Play'),
                          previousTooltip: '',
                          nextTooltip: tr('Next'),
                          onPlayPause: () =>
                              playing ? handler.pause() : handler.play(),
                          onPrevious: null,
                          onNext: handler.skipToNext,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: Opacity(
            opacity: controls,
            child: PlayerArtworkTheme(
              artUri: art,
              child: FloatingProgress(
                media: item.id,
                duration: item.duration ?? Duration.zero,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
