import 'dart:async';
import 'dart:math' as math;

import 'package:audio_service/audio_service.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/device_profile.dart';
import '../../app/providers.dart';
import '../../core/audio_format.dart';
import '../../core/theme/app_look.dart';
import '../../core/theme/cover_accent.dart';
import '../../core/theme/mornye_text_theme.dart';
import '../../core/theme/noc_theme.dart';
import '../../core/tr.dart';
import '../../core/widgets/artwork.dart';
import '../../core/widgets/still_when_covered.dart';
import '../../data/models/track.dart';
import '../../data/repositories/library_repository.dart';
import '../../third_party/mornye/context_menu.dart';
import '../../third_party/mornye/lossless_mark.dart';
import '../../third_party/mornye/material/look_icon.dart';
import '../../third_party/mornye/motion.dart';
import '../../third_party/mornye/moving_backdrop.dart';
import '../../third_party/mornye/overflow_marquee.dart';
import '../../third_party/mornye/player_background.dart';
import '../../third_party/mornye/player_controls.dart';
import '../../third_party/mornye/player_layout.dart';
import '../../third_party/mornye/player_lyric_preview.dart';
import '../../third_party/mornye/player_queue.dart';
import '../../third_party/mornye/track_artwork_thumbnail.dart';
import '../../third_party/mornye/track_swipe.dart';
import '../extensions/extension_controller.dart';
import '../library/playlist_dialogs.dart';
import '../lyrics/lyrics_screen_awake.dart';
import '../lyrics/lyrics_settings.dart';
import '../lyrics/lyrics_source.dart';
import '../lyrics/lyrics_view.dart';
import '../settings/settings_actions.dart';
import '../settings/settings_controller.dart';
import 'audio_capabilities.dart';
import 'audio_info_sheet.dart';
import 'noc_audio_handler.dart';
import 'like_button.dart';
import 'material_now_playing_screen.dart';
import 'mini_player.dart' show MiniPlayerCopy;
import 'now_playing_route.dart';
import 'playback_mapping.dart';
import 'player_cover.dart';
import 'playback_options.dart';
import 'player_seek_bar.dart';
import 'playing_download.dart';
import 'playing_format.dart';
import 'playing_track_menu.dart';
import 'system_volume.dart';
import 'tempo_sheet.dart';

/// The full player, for a gesture that opens it by hand.
NowPlayingRoute nowPlayingRoute() => NowPlayingRoute(
  cover: const PlayerCover(),
  miniPlayer: const MiniPlayerCopy(),
  child: const NowPlayingScreen(),
);

/// Opens the full player over the whole app.
Future<void> showNowPlaying(BuildContext context) =>
    Navigator.of(context, rootNavigator: true).push(nowPlayingRoute());

enum _Page { player, lyrics, queue }

/// The full-screen player, laid out as in Mornye: the cover as a card on a
/// background mixed from its own colour, the title beside the favourite and
/// menu buttons, the seek bar, previous / play / next, the volume, and along
/// the foot the lyrics, the audio output and the queue.
///
/// Lyrics and queue open in place: the cover and the title shrink to a
/// header and the controls stay where they are. While lyrics are read
/// untouched, the controls fade away. A sideways swipe on the cover or the
/// title changes the track.
///
/// The Material look has a page of its own.
class NowPlayingScreen extends StatelessWidget {
  const NowPlayingScreen({super.key});

  @override
  Widget build(BuildContext context) => context.isMaterialLook
      ? const MaterialNowPlayingScreen()
      : const _GlassNowPlayingScreen();
}

class _GlassNowPlayingScreen extends ConsumerStatefulWidget {
  const _GlassNowPlayingScreen();

  @override
  ConsumerState<_GlassNowPlayingScreen> createState() =>
      _GlassNowPlayingScreenState();
}

class _GlassNowPlayingScreenState
    extends ConsumerState<_GlassNowPlayingScreen> {
  _Page _page = _Page.player;

  /// Whether the lyrics have the screen, with the controls out of the way.
  bool _lyricsFullscreen = false;
  Timer? _idle;

  /// Whether the lyrics page has nothing to read: the controls stay then.
  bool _wordless = false;

  /// Where the seek bar is held, for the lyric line under the artist.
  final _seekPreview = ValueNotifier<Duration?>(null);

  // The fingers on the player, where each went down, and whether any moved.
  final _fingers = <int, Offset>{};
  bool _fingerMoved = false;
  // How far the lyrics were just scrolled one way.
  double _scrolled = 0;

  void _show(_Page page) {
    setState(() {
      _page = page;
      _lyricsFullscreen = false;
    });
    _hideWhenIdle();
  }

  void _setFullscreen(bool fullscreen) {
    if (fullscreen != _lyricsFullscreen) {
      setState(() => _lyricsFullscreen = fullscreen);
    }
    _hideWhenIdle();
  }

  bool get _sideways {
    final size = MediaQuery.sizeOf(context);
    return size.width > size.height;
  }

  /// Whether the controls may go by themselves. With a screen reader or the
  /// like they stay, and beside sideways lyrics they are in nobody's way.
  bool get _mayHide =>
      _page == _Page.lyrics &&
      !_sideways &&
      !MediaQuery.accessibleNavigationOf(context) &&
      ref.read(settingsProvider).autoHideLyricsControls;

  /// Hides the controls once the lyrics have been left alone for a while.
  void _hideWhenIdle() {
    _idle?.cancel();
    if (_lyricsFullscreen || !_mayHide || _fingers.isNotEmpty) return;
    _idle = Timer(const Duration(seconds: 5), () {
      if (!mounted || !_mayHide) return;
      final playing = ref.read(playbackStateProvider).value?.playing ?? false;
      if (!playing) return;
      // The next song may have lyrics.
      if (_wordless) return _hideWhenIdle();
      // Something is open over the player: not yet.
      if (ModalRoute.of(context)?.isCurrent == false) return _hideWhenIdle();
      _setFullscreen(true);
    });
  }

  void _onFingerUp(int pointer, {required bool lifted}) {
    if (_fingers.remove(pointer) == null || _fingers.isNotEmpty) return;
    // A tap brings the controls back. Sideways, only the options do.
    final tapped = lifted && !_fingerMoved && !_sideways;
    if (tapped && _lyricsFullscreen) return _setFullscreen(false);
    _hideWhenIdle();
  }

  /// Reading on by hand hides the controls, and going back shows them.
  bool _onScroll(ScrollUpdateNotification notification) {
    if (notification.dragDetails == null ||
        notification.metrics.axis != Axis.vertical ||
        !_mayHide) {
      return false;
    }
    final delta = notification.scrollDelta ?? 0;
    if (delta.sign != _scrolled.sign) _scrolled = 0;
    _scrolled += delta;
    if (_scrolled.abs() >= 16) {
      _setFullscreen(_scrolled > 0);
      _scrolled = 0;
    }
    return false;
  }

  @override
  void dispose() {
    _idle?.cancel();
    _seekPreview.dispose();
    super.dispose();
  }

  void _toggle(_Page page) => _show(_page == page ? _Page.player : page);

  @override
  Widget build(BuildContext context) {
    final item = ref.watch(currentMediaItemProvider).value;
    final track = ref.watch(playingTrackProvider);
    final settings = ref.watch(settingsProvider);
    final coverAccent = settings.accentFromCover
        ? ref.watch(coverAccentProvider).dark
        : null;
    final sideways = _sideways;
    ref
      ..listen(
        playbackStateProvider.select((state) => state.value?.playing ?? false),
        (_, playing) =>
            playing || _sideways ? _hideWhenIdle() : _setFullscreen(false),
      )
      ..listen(
        settingsProvider.select((s) => s.autoHideLyricsControls),
        (_, _) => _hideWhenIdle(),
      );
    final wordless =
        _page == _Page.lyrics &&
        track != null &&
        ref.watch(noLyricsProvider(track));
    if (wordless && !_wordless && _lyricsFullscreen) {
      _lyricsFullscreen = false;
      _hideWhenIdle();
    }
    _wordless = wordless;
    // Lyrics belong to a track: with none known yet, the cover stays.
    final page = _page == _Page.lyrics && track == null ? _Page.player : _page;

    final coverFills =
        settings.fullScreenCover &&
        page == _Page.player &&
        item != null &&
        !sideways;

    // Always dark, whatever the app's theme: everything here is drawn in
    // white over a background that is never bright.
    return Theme(
      data: mornyeGlassTheme(
        buildNocTheme(
          Brightness.dark,
          settings.accent,
          coverAccent: coverAccent,
        ),
        glassClarity: settings.navigationGlassClarity,
      ),
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light.copyWith(
          statusBarColor: Colors.transparent,
          systemNavigationBarColor: Colors.transparent,
        ),
        child: Scaffold(
          backgroundColor: Colors.black,
          resizeToAvoidBottomInset: false,
          body: Stack(
            fit: StackFit.expand,
            children: [
              MornyePlayerBackground(
                key: playerBackgroundKey,
                sourceColor: ref.watch(coverToneProvider),
                artworkHeight: settings.wholeCover
                    ? null
                    : math.max(
                        MediaQuery.sizeOf(context).width,
                        MediaQuery.sizeOf(context).height * 0.56,
                      ),
                fadeStart:
                    1 -
                    (1 - MornyePlayerBackground.defaultFadeStart) *
                        settings.coverFade.reach,
                backdrop: settings.movingBackground && item != null
                    ? _MovingBackground(visible: !coverFills)
                    : null,
                artwork: coverFills
                    ? ValueListenableBuilder<double>(
                        valueListenable: playerFullCoverOpacity,
                        builder: (context, opacity, cover) =>
                            Opacity(opacity: opacity, child: cover),
                        child: const PlayerCover(),
                      )
                    : null,
              ),
              SafeArea(
                child: Column(
                  children: [
                    const _Grabber(),
                    Expanded(
                      child: item == null
                          ? const _NothingPlaying()
                          : _content(
                              item,
                              track,
                              page,
                              sideways: sideways,
                              fullBleed: settings.fullScreenCover,
                              roomBelow: MediaQuery.paddingOf(context).bottom,
                            ),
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

  Widget _content(
    MediaItem item,
    Track? track,
    _Page page, {
    required bool sideways,
    required bool fullBleed,
    required double roomBelow,
  }) {
    final playing = ref.watch(
      playbackStateProvider.select((state) => state.value?.playing ?? false),
    );
    final volume = ref.watch(systemVolumeProvider);
    final fineVolume = ref.watch(fineVolumeProvider);
    final (loudFrom, coverSize) = ref.watch(
      settingsProvider.select(
        (s) =>
            (s.confirmLoudVolume ? s.loudVolumeLevel / 100 : null, s.coverSize),
      ),
    );
    final (:order, :at) = ref.watch(playOrderProvider);
    final queue = ref.watch(queueProvider).value ?? const <MediaItem>[];
    // In the order they play, so a swipe shows the track it goes to.
    final inOrder = [for (final index in order) queue[index]];

    Widget header(double progress) => StillWhenCovered(
      child: MornyePlayerHeader(
        progress: progress,
        titles: (compact) =>
            _Titles(item: item, track: track, compact: compact),
        buttons: (iconSize) => [
          if (playsOnline(item, track)) _DownloadButton(item, track, iconSize),
          if (track != null && track.id != 0)
            LikeButton(track: track, iconSize: iconSize),
          if (track != null) _MoreButton(track, iconSize),
        ],
        below:
            track == null ||
                sideways ||
                !ref.watch(
                  lyricsSettingsProvider.select((s) => s.playerShowLyricSnippet),
                )
            ? null
            : PlayerLyricPreview(
                track: track,
                seekPreview: _seekPreview,
                onTap: () => _show(_Page.lyrics),
              ),
      ),
    );

    final controls = StillWhenCovered(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 28),
            child: PlayerSeekBar(
              duration: item.duration ?? Duration.zero,
              wave: ref.watch(settingsProvider.select((s) => s.waveSeekBar)),
              // Smaller rather than cut off where there is no room for both.
              badge: const FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.topCenter,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [_QualityBadge(), TempoBadge()],
                ),
              ),
              preview: _seekPreview,
            ),
          ),
          const _Transport(),
        ],
      ),
    );
    final volumeRow = volume.hasValue
        ? MornyeVolumeRow(
            volume: fineVolume == null ? volume.value : fineVolume / 100,
            label: fineVolume == null ? tr('Volume') : tr('Fine player volume'),
            onChanged: fineVolume == null
                ? setSystemVolume
                : (value) => ref
                      .read(fineVolumeProvider.notifier)
                      .set((value * 100).round()),
            loudFrom: loudFrom,
            confirmLoud: () => confirmLoudVolume(context, loudFrom!),
          )
        : null;
    final footer = FractionallySizedBox(
      widthFactor: 0.72,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          MornyeFooterButton(
            icon: CupertinoIcons.quote_bubble,
            tooltip: page == _Page.lyrics ? tr('Hide lyrics') : tr('Show lyrics'),
            selected: page == _Page.lyrics,
            onPressed: track == null ? null : () => _toggle(_Page.lyrics),
          ),
          // Only Android reports its volume and has a picker to open.
          if (volume.hasValue)
            MornyeFooterButton(
              icon: CupertinoIcons.hifispeaker,
              tooltip: tr('Audio output'),
              onPressed: showAudioOutputPicker,
            ),
          MornyeFooterButton(
            icon: CupertinoIcons.list_bullet,
            tooltip: page == _Page.queue ? tr('Hide queue') : tr('Queue'),
            selected: page == _Page.queue,
            onPressed: () => _toggle(_Page.queue),
          ),
        ],
      ),
    );
    final panel = switch (page) {
      _Page.player => null,
      _Page.lyrics => LyricsScreenAwake(child: LyricsPanel(track: track!)),
      _Page.queue => const _QueuePanel(),
    };
    final options = page == _Page.lyrics
        ? LyricsOptions(
            key: const ValueKey('lyrics-options'),
            track: track!,
            visible:
                !_lyricsFullscreen ||
                sideways ||
                MediaQuery.accessibleNavigationOf(context),
            isFullscreen: _lyricsFullscreen,
            onToggleFullscreen: () => _setFullscreen(!_lyricsFullscreen),
          )
        : null;

    final player = PlayerTrackSwipe(
      queue: inOrder,
      currentIndex: at,
      onSelected: (chosen) async {
        final place = inOrder.indexWhere((item) => identical(item, chosen));
        if (place >= 0) {
          await ref.read(audioHandlerProvider).skipToQueueItem(order[place]);
        }
      },
      child: sideways
          ? _Sideways(
              cover: const PlayerCover(),
              panel: panel,
              panelOptions: options,
              fullscreen: _lyricsFullscreen,
              controls: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 28),
                  child: header(0),
                ),
                const SizedBox(height: 8),
                controls,
                ?volumeRow,
                footer,
              ],
            )
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: MornyePlayerLayout(
                  page: page.index,
                  playing: playing,
                  coverScale: coverSize,
                  fullBleed: fullBleed,
                  immersive: _lyricsFullscreen,
                  panelRunsUnder: page == _Page.lyrics,
                  roomBelow: roomBelow,
                  cover: const PlayerCover(),
                  coverKey: playerCoverKey,
                  coverFlying: playerCoverFlying,
                  header: header,
                  panel: panel,
                  panelOptions: options,
                  controls: controls,
                  volume: volumeRow,
                  footer: footer,
                  onShowPlayer: () => _show(_Page.player),
                ),
              ),
            ),
    );
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (event) {
        if (_fingers.isEmpty) {
          _fingerMoved = false;
          _scrolled = 0;
        }
        _fingers[event.pointer] = event.position;
        _idle?.cancel();
      },
      onPointerMove: (event) {
        final from = _fingers[event.pointer];
        if (from != null && (event.position - from).distance > 12) {
          _fingerMoved = true;
        }
      },
      onPointerUp: (event) => _onFingerUp(event.pointer, lifted: true),
      onPointerCancel: (event) => _onFingerUp(event.pointer, lifted: false),
      child: NotificationListener<ScrollUpdateNotification>(
        onNotification: _onScroll,
        child: player,
      ),
    );
  }
}

/// The cover's colours drifting behind the player, while music plays.
class _MovingBackground extends ConsumerWidget {
  const _MovingBackground({required this.visible});

  final bool visible;

  @override
  Widget build(BuildContext context, WidgetRef ref) => StillWhenCovered(
    child: MornyeMovingBackdrop(
      cover: playerCoverImage(
        ref.watch(
          currentMediaItemProvider.select((item) => item.value?.artUri),
        ),
      ),
      visible: visible,
      moving:
          !ref.watch(lightEffectsProvider) &&
          ref.watch(
            playbackStateProvider.select(
              (state) => state.value?.playing ?? false,
            ),
          ),
    ),
  );
}

/// The bar at the top that says the page can be pulled down. A tap closes
/// the player.
class _Grabber extends StatelessWidget {
  const _Grabber();

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: tr('Close player'),
    style: IconButton.styleFrom(minimumSize: const Size(88, 44)),
    icon: Container(
      width: 36,
      height: 5,
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.4),
        borderRadius: BorderRadius.circular(3),
      ),
    ),
    onPressed: () => Navigator.of(context).pop(),
  );
}

class _NothingPlaying extends StatelessWidget {
  const _NothingPlaying();

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const LookIcon(
              CupertinoIcons.music_note_2,
              size: 42,
              color: Colors.white,
            ),
            const SizedBox(height: 14),
            Text(
              tr('Nothing is playing'),
              textAlign: TextAlign.center,
              style: text.headlineSmall?.copyWith(color: Colors.white),
            ),
            const SizedBox(height: 8),
            Text(
              tr('Pick a track from your library to start.'),
              textAlign: TextAlign.center,
              style: text.bodyMedium?.copyWith(
                color: Colors.white.withValues(alpha: 0.70),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A screen wider than it is tall: the cover or the open page on the left,
/// everything else beside it.
class _Sideways extends StatelessWidget {
  const _Sideways({
    required this.cover,
    required this.panel,
    required this.panelOptions,
    required this.fullscreen,
    required this.controls,
  });

  final Widget cover;
  final Widget? panel;
  final Widget? panelOptions;
  final bool fullscreen;
  final List<Widget> controls;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: panel != null
            ? Stack(
                fit: StackFit.expand,
                children: [
                  panel!,
                  if (panelOptions case final options?)
                    PositionedDirectional(end: 12, bottom: 8, child: options),
                ],
              )
            : Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(28, 0, 12, 16),
                child: Center(
                  child: AspectRatio(
                    aspectRatio: 1,
                    child: ValueListenableBuilder<bool>(
                      key: playerCoverKey,
                      valueListenable: playerCoverFlying,
                      builder: (context, flying, child) =>
                          Opacity(opacity: flying ? 0 : 1, child: child),
                      child: PlayerTrackSwipeRegion(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: cover,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
      ),
      if (!fullscreen)
        Expanded(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: controls,
                ),
              ),
            ),
          ),
        ),
    ],
  );
}

/// The title over the artist. They follow a sideways swipe, scroll when they
/// don't fit, and lead to the album and the artist.
class _Titles extends ConsumerWidget {
  const _Titles({
    required this.item,
    required this.track,
    required this.compact,
  });

  final MediaItem item;
  final Track? track;
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Widget line(
      MediaItem item,
      String text,
      TrackGroup group, {
      required double size,
      FontWeight weight = FontWeight.w400,
      double alpha = 1,
    }) {
      final open = openGroupOf(ref, track, group);
      final marquee = OverflowMarquee(
        resetKey: (item.id, text),
        child: Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontFamily: nocFontFamily,
            fontSize: size,
            height: MornyePlayerHeader.lineHeight,
            letterSpacing: -0.4,
            fontWeight: weight,
            color: Colors.white.withValues(alpha: alpha),
          ),
        ),
      );
      return Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: open == null
              ? null
              : () {
                  Navigator.of(context).pop();
                  open();
                },
          child: marquee,
        ),
      );
    }

    return PlayerTrackSwipeTitles(
      current: item,
      builder: (item) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          line(
            item,
            item.title,
            TrackGroup.album,
            size: compact ? 18 : 20,
            weight: FontWeight.w600,
          ),
          const SizedBox(height: 2),
          line(
            item,
            item.artist ?? tr('Unknown artist'),
            TrackGroup.artist,
            size: compact ? 16 : 18,
            alpha: 0.72,
          ),
        ],
      ),
    );
  }
}

class _MoreButton extends ConsumerWidget {
  const _MoreButton(this.track, this.iconSize);

  final Track track;
  final double iconSize;

  @override
  Widget build(BuildContext context, WidgetRef ref) => MornyeMenuReturn(
    child: Builder(
      builder: (button) => IconButton(
        tooltip: tr('More for this track'),
        padding: EdgeInsets.zero,
        iconSize: iconSize,
        color: Colors.white,
        icon: const LookIcon(CupertinoIcons.ellipsis),
        onPressed: () => showPlayingTrackMenu(
          button,
          ref,
          track,
          onLeave: () => Navigator.of(context).pop(),
        ),
      ),
    ),
  );
}

/// Saves a track that is playing from the internet to the library.
class _DownloadButton extends ConsumerWidget {
  const _DownloadButton(this.item, this.track, this.iconSize);

  final MediaItem item;
  final Track? track;
  final double iconSize;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final extTrack = playingOnlineSong(item, track);
    final (downloading, downloaded) = ref.watch(
      extensionControllerProvider.select(
        (state) => (
          state.downloadingKeys.contains(extTrack.uniqueKey),
          state.downloadedPaths.containsKey(extTrack.uniqueKey),
        ),
      ),
    );
    return IconButton(
      tooltip: downloading
          ? tr('Downloading track')
          : (downloaded ? tr('Downloaded') : tr('Download track')),
      padding: EdgeInsets.zero,
      iconSize: iconSize,
      color: Colors.white,
      disabledColor: Colors.white,
      icon: downloading
          ? SizedBox.square(
              dimension: iconSize - 4,
              child: const CircularProgressIndicator(
                strokeWidth: 2.5,
                color: Colors.white,
              ),
            )
          : LookIcon(
              downloaded
                  ? CupertinoIcons.checkmark_alt_circle
                  : CupertinoIcons.arrow_down_circle,
            ),
      onPressed: downloading || downloaded
          ? null
          : () => downloadPlayingSong(context, ref, extTrack),
    );
  }
}

class _Transport extends ConsumerWidget {
  const _Transport();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (playing, busy) = ref.watch(
      playbackStateProvider.select((state) {
        final processing = state.value?.processingState;
        return (
          state.value?.playing ?? false,
          processing == AudioProcessingState.loading ||
              processing == AudioProcessingState.buffering,
        );
      }),
    );
    NocAudioHandler handler() => ref.read(audioHandlerProvider);
    return MornyeTransport(
      playing: playing,
      loading: busy,
      onPrevious: () => handler().skipToPrevious(),
      onPlayPause: () => playing ? handler().pause() : handler().play(),
      onNext: () => handler().skipToNext(),
    );
  }
}

/// The queue page, wired to the player.
class _QueuePanel extends ConsumerWidget {
  const _QueuePanel();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final queue = ref.watch(queueProvider).value ?? const <MediaItem>[];
    final (:order, :at) = ref.watch(playOrderProvider);
    final (shuffling, repeat) = ref.watch(
      playbackStateProvider.select(
        (state) => (
          (state.value?.shuffleMode ?? AudioServiceShuffleMode.none) !=
              AudioServiceShuffleMode.none,
          state.value?.repeatMode ?? AudioServiceRepeatMode.none,
        ),
      ),
    );
    final handler = ref.read(audioHandlerProvider);
    final upcoming = [
      for (final index in order.skip(at + 1))
        (index: index, item: queue[index]),
    ];
    final (autoplay, locked) = ref.watch(
      playbackOptionsProvider.select(
        (options) => (options.autoplay, options.queueLocked),
      ),
    );
    // Only the library's own tracks can be in a playlist.
    final saved = [
      for (final index in order)
        if (queue[index].extras?[kTrackIdExtra] case final int id when id != 0)
          id,
    ];

    return MornyePlayerQueue(
      tracks: upcoming,
      empty: queue.isEmpty
          ? tr('The queue is empty.')
          : tr('Nothing is queued after this track.'),
      shuffling: shuffling,
      repeat: repeat,
      autoplay: autoplay,
      onAutoplay: () => ref
          .read(playbackOptionsProvider.notifier)
          .change((options) => options.copyWith(autoplay: !autoplay)),
      cover: (item, size) =>
          TrackArtworkThumbnail(
            source: item.id,
            title: item.title,
            artist: item.artist ?? '',
            album: item.album ?? '',
            size: size,
            child: Artwork(
              path: artUriToPathOrUrl(item.artUri),
              size: size,
              radius: 0,
            ),
          ),
      actions: [
        if (saved.isNotEmpty)
          (
            CupertinoIcons.text_badge_plus,
            tr('Save as playlist…'),
            () => _saveAsPlaylist(context, ref, saved),
          ),
        if (upcoming.isNotEmpty && !locked)
          (
            CupertinoIcons.text_badge_minus,
            tr('Clear what comes next'),
            () => handler.removeQueueItemsAt([
              for (final track in upcoming) track.index,
            ]),
          ),
        if (queue.isNotEmpty)
          (
            locked ? CupertinoIcons.lock_open : CupertinoIcons.lock,
            locked ? tr('Unlock queue') : tr('Lock queue'),
            () => ref
                .read(playbackOptionsProvider.notifier)
                .change((options) => options.copyWith(queueLocked: !locked)),
          ),
      ],
      onShuffle: () => handler.setShuffleMode(
        shuffling ? AudioServiceShuffleMode.none : AudioServiceShuffleMode.all,
      ),
      // Off, then the whole queue, then this track.
      onRepeat: () => handler.setRepeatMode(switch (repeat) {
        AudioServiceRepeatMode.none => AudioServiceRepeatMode.all,
        AudioServiceRepeatMode.one => AudioServiceRepeatMode.none,
        _ => AudioServiceRepeatMode.one,
      }),
      onSelected: handler.skipToQueueItem,
      onRemoved: locked ? null : handler.removeQueueItemAt,
      // A shuffled order is drawn by the player, not arranged by hand.
      onMoved: shuffling || locked
          ? null
          : (from, to) => unawaited(handler.moveQueueItem(from, to)),
    );
  }

  Future<void> _saveAsPlaylist(
    BuildContext context,
    WidgetRef ref,
    List<int> trackIds,
  ) async {
    final repository = ref.read(libraryRepositoryProvider);
    final messenger = ScaffoldMessenger.of(context);
    final name = await askPlaylistName(context);
    if (name == null) return;
    await repository.addTracksToPlaylist(
      await repository.createPlaylist(name),
      trackIds,
    );
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(tr('Saved to {name}', {'name': name}))));
  }
}

/// What the playing audio is, as Mornye's small plate between the two times:
/// the tier of a lossless file, and the figures of any other. Tapping it
/// shows the rest. Without a known format there is no plate.
///
/// "Lossless" is only claimed for audio confirmed lossless by its contents,
/// and "Dolby Atmos" only for Atmos recordings on a device that reports a
/// decoder for them.
class _QualityBadge extends ConsumerWidget {
  const _QualityBadge();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final track = watchPlayingQuality(ref);
    final badges = formatBadges(
      track?.codec,
      deviceDecodesAtmos: ref.watch(deviceDecodesAtmosProvider).value ?? false,
    );
    final label = track == null
        ? null
        : qualityBadgeLabel(track, atmos: badges.atmos);
    final motion = MediaQuery.disableAnimationsOf(context)
        ? MotionSpec.still
        : MornyeMotion.effects;

    // The format can become known after the track shows, or not at all: the
    // plate fades in its own room, and nothing around it moves.
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
      child: AnimatedSwitcher(
        duration: motion.duration,
        switchInCurve: motion.curve,
        switchOutCurve: motion.leaving,
        layoutBuilder: (current, previous) => Stack(
          alignment: Alignment.topCenter,
          children: [
            // A plate on its way out still names the last track.
            for (final child in previous)
              IgnorePointer(
                key: child.key,
                child: ExcludeSemantics(child: child),
              ),
            ?current,
          ],
        ),
        child: label == null
            ? const SizedBox.shrink()
            : _plate(context, label, badges),
      ),
    );
  }

  Widget _plate(
    BuildContext context,
    String label,
    ({bool lossless, bool atmos}) badges,
  ) {
    final color = Colors.white.withValues(alpha: 0.80);
    return Semantics(
      key: ValueKey(label),
      button: true,
      label: tr('Audio quality: {label}', {'label': label}),
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => showAudioInfo(context),
        // The plate is at the top of its touch target, level with the times,
        // so the target never reaches up over the track.
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
          child: Align(
            alignment: Alignment.topCenter,
            widthFactor: 1,
            heightFactor: 1,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              margin: const EdgeInsets.symmetric(horizontal: 8),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(6),
              ),
              // Shrinks rather than cutting a long description short.
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (badges.lossless)
                      LosslessMark(size: 11, color: color)
                    else
                      LookIcon(
                        badges.atmos
                            ? CupertinoIcons.hifispeaker
                            : CupertinoIcons.waveform,
                        size: 13,
                        color: color,
                      ),
                    const SizedBox(width: 5),
                    Text(
                      label,
                      maxLines: 1,
                      style: TextStyle(
                        fontFamily: nocFontFamily,
                        fontSize: 12,
                        height: 17 / 12,
                        letterSpacing: 0.2,
                        fontWeight: FontWeight.w500,
                        color: color,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
