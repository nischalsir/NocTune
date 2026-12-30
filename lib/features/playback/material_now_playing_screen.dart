// From Mornye (lib/screens/now_playing_screen.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune:
// the Material phone player alone, on NocTune's player, lyrics and menu.

import 'dart:async';
import 'dart:math' as math;

import 'package:audio_service/audio_service.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/kept_options.dart';
import '../../core/tr.dart';
import '../../core/widgets/still_when_covered.dart';
import '../../data/models/track.dart';
import '../../third_party/mornye/material/app_icon_button.dart';
import '../../third_party/mornye/material/expressive_icon_button.dart';
import '../../third_party/mornye/material/material_layer.dart'
    hide playbackPositionProvider;
import '../../third_party/mornye/material/material_player_backdrop.dart';
import '../../third_party/mornye/material/material_player_layout.dart';
import '../../third_party/mornye/material/page_recede.dart';
import '../../third_party/mornye/material/player_artwork_theme.dart';
import '../../third_party/mornye/material/player_controls.dart';
import '../../third_party/mornye/material/player_gesture_regions.dart';
import '../../third_party/mornye/material/player_lyrics_controls.dart';
import '../../third_party/mornye/material/player_morph.dart';
import '../../third_party/mornye/material/sleep_timer_dim.dart';
import '../../third_party/mornye/material/sleep_timer_pill.dart';
import '../../third_party/mornye/material/up_next_page.dart';
import '../../third_party/mornye/material/up_next_stage.dart';
import '../../third_party/mornye/track_swipe.dart';
import '../lyrics/lyrics_screen_awake.dart';
import '../lyrics/lyrics_source.dart';
import '../lyrics/lyrics_view.dart';
import '../settings/settings_controller.dart';
import 'player_host.dart';
import 'playing_download.dart';
import 'playing_track_menu.dart';
import 'queue_sheet.dart';
import 'system_volume.dart';

/// The full player of the Material look: the cover over the title, the wave
/// and the boxed buttons, all in the cover's own colours. A swipe up folds
/// it into the queue, and its lyrics open where the cover was.
class MaterialNowPlayingScreen extends ConsumerStatefulWidget {
  const MaterialNowPlayingScreen({super.key});

  @override
  ConsumerState<MaterialNowPlayingScreen> createState() =>
      _MaterialNowPlayingScreenState();
}

class _MaterialNowPlayingScreenState
    extends ConsumerState<MaterialNowPlayingScreen> {
  bool _lyrics = false;

  /// Whether lyrics left alone have the page, with the controls folded away.
  bool _controlsHidden = false;
  Timer? _idle;

  /// Whether the lyrics page has nothing to read: the controls stay then.
  bool _wordless = false;
  final _seekPreview = ValueNotifier<Duration?>(null);

  /// Where the title starts, for the shade behind it on a cover that fills
  /// the page.
  final _titleTop = ValueNotifier<double?>(null);
  final _upNext = GlobalKey<UpNextHostState>();
  bool _sheetOpen = false;

  // The fingers on the player, where each went down, and whether any moved.
  final _fingers = <int, Offset>{};
  bool _fingerMoved = false;
  bool _compactTouched = false;
  // How far the lyrics were just scrolled one way.
  double _scrolled = 0;

  @override
  void dispose() {
    _idle?.cancel();
    _seekPreview.dispose();
    _titleTop.dispose();
    super.dispose();
  }

  void _minimize() => Navigator.of(context).pop();

  bool get _twoPane => playerLandscape(MediaQuery.sizeOf(context));

  /// Lyrics fill the column, so idle controls can hide: upright, or beside
  /// the cover, where they show no transport either.
  bool get _hidingLayout =>
      !_twoPane || ref.read(landscapeLyricsArtworkProvider);

  bool get _immersive => _lyrics && _controlsHidden && _hidingLayout;

  /// Whether the controls may go by themselves. With a screen reader or the
  /// like they stay.
  bool get _mayHide =>
      _lyrics &&
      _hidingLayout &&
      !MediaQuery.accessibleNavigationOf(context) &&
      !(_upNext.currentState?.stage.awake.value ?? false) &&
      ref.read(settingsProvider).autoHideLyricsControls;

  /// Hides the controls once the lyrics have been left alone for a while.
  void _hideWhenIdle({bool restart = true}) {
    if (_controlsHidden || !_mayHide || _fingers.isNotEmpty) {
      return _idle?.cancel();
    }
    // The window changing is not the listener doing something.
    if (!restart && (_idle?.isActive ?? false)) return;
    _idle?.cancel();
    _idle = Timer(const Duration(seconds: 5), () {
      if (!mounted || !_mayHide || !ref.read(playbackPlayingProvider)) return;
      // The next song may have lyrics.
      if (_wordless) return _hideWhenIdle();
      // Something is open over the player: not yet.
      if (ModalRoute.of(context)?.isCurrent == false) return _hideWhenIdle();
      setState(() => _controlsHidden = true);
    });
  }

  void _setHidden(bool hidden) {
    if (hidden != _controlsHidden) setState(() => _controlsHidden = hidden);
    _hideWhenIdle();
  }

  void _toggleLyrics() {
    setState(() {
      _lyrics = !_lyrics;
      _controlsHidden = false;
      _scrolled = 0;
    });
    _hideWhenIdle();
  }

  void _onFingerUp(int pointer, {required bool lifted}) {
    if (_fingers.remove(pointer) == null || _fingers.isNotEmpty) return;
    final compactTouch = _compactTouched;
    _compactTouched = false;
    // A tap brings the controls back; one on the slim bar only uses it.
    if (lifted && !_fingerMoved && !compactTouch && _controlsHidden) {
      return _setHidden(false);
    }
    _hideWhenIdle();
  }

  /// Reading on by hand hides the controls, and going back shows them.
  bool _onLyricsScroll(ScrollUpdateNotification notification) {
    if (!_lyrics ||
        !_hidingLayout ||
        notification.dragDetails == null ||
        notification.metrics.axis != Axis.vertical ||
        !ref.read(settingsProvider).autoHideLyricsControls ||
        MediaQuery.accessibleNavigationOf(context)) {
      return false;
    }
    final delta = notification.scrollDelta ?? 0;
    if (delta.sign != _scrolled.sign) _scrolled = 0;
    _scrolled += delta;
    if (_scrolled.abs() >= 16) {
      _setHidden(_scrolled > 0);
      _scrolled = 0;
    }
    return false;
  }

  void _openQueue() {
    if (_upNext.currentState?.open() ?? false) return;
    if (_sheetOpen) return;
    _sheetOpen = true;
    showPlayerQueueSheet(context).whenComplete(() => _sheetOpen = false);
  }

  void _showMore(BuildContext button, MediaItem item, Track track) {
    final volumeShown = ref.read(playerShowsVolumeProvider);
    showPlayingTrackMenu(
      button,
      ref,
      track,
      onLeave: _minimize,
      songRows: [
        if (track.id != 0)
          (
            icon: track.isFavorite
                ? CupertinoIcons.heart_fill
                : CupertinoIcons.heart,
            label: track.isFavorite
                ? tr('Remove from favourites')
                : tr('Add to favourites'),
            run: () => ref
                .read(libraryRepositoryProvider)
                .setFavorite(track.id, favorite: !track.isFavorite),
          ),
        if (playsOnline(item, track))
          (
            icon: CupertinoIcons.arrow_down_circle,
            label: tr('Download track'),
            run: () => downloadPlayingSong(
              context,
              ref,
              playingOnlineSong(item, track),
            ),
          ),
      ],
      playerRows: [
        (
          icon: CupertinoIcons.music_note_list,
          label: tr('Queue'),
          run: _openQueue,
        ),
        // Only Android reports its volume.
        if (ref.read(systemVolumeProvider).hasValue)
          (
            icon: volumeShown
                ? Icons.volume_off_outlined
                : Icons.volume_up_outlined,
            label: volumeShown
                ? tr('Hide volume control')
                : tr('Show volume control'),
            run: () => ref
                .read(keptOptionsProvider.notifier)
                .set(playerShowsVolumeOption, !volumeShown),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final item = ref.watch(currentMediaItemProvider).value;
    final track = ref.watch(playingTrackProvider);
    ref
      ..listen(
        playbackPlayingProvider,
        (_, playing) => playing ? _hideWhenIdle() : _setHidden(false),
      )
      ..listen(
        settingsProvider.select((s) => s.autoHideLyricsControls),
        (_, _) => _hideWhenIdle(),
      );
    final wordless =
        _lyrics && track != null && ref.watch(noLyricsProvider(track));
    if (wordless && !_wordless && _controlsHidden) {
      _controlsHidden = false;
      _hideWhenIdle();
    }
    _wordless = wordless;
    return PlayerArtworkTheme(
      artUri: item?.artUri?.toString(),
      fadesSurfaceOnly: true,
      child: Builder(
        builder: (context) => UpNextHost(
          key: _upNext,
          // A very short window keeps the sheet.
          enabled:
              item != null &&
              materialPhonePlayer(context) &&
              !materialPlayerShort(context),
          hints: !_lyrics,
          onActivityChanged: () => _hideWhenIdle(restart: false),
          child: Builder(
            builder: (context) => item == null
                ? _nothing(context)
                : _player(context, item, track),
          ),
        ),
      ),
    );
  }

  Widget _nothing(BuildContext context) => Scaffold(
    appBar: AppBar(
      leading: AppIconButton(
        tooltip: tr('Close player'),
        icon: const AppIcon(Icons.keyboard_arrow_down),
        onPressed: _minimize,
      ),
    ),
    body: Center(
      child: Text(
        tr('Nothing is playing'),
        style: Theme.of(context).textTheme.bodyLarge,
      ),
    ),
  );

  Widget _player(BuildContext context, MediaItem item, Track? track) {
    final scheme = Theme.of(context).colorScheme;
    final settings = ref.watch(
      settingsProvider.select(
        (s) => (
          fills: s.fullScreenCover,
          fade: s.coverFade,
          whole: s.wholeCover,
          moves: s.movingBackground,
        ),
      ),
    );
    final twoPane = _twoPane;
    // A short window has no room for a cover that fills the screen.
    final backdrop = settings.fills && !materialPlayerShort(context);
    final fills = backdrop && !twoPane;
    final overCover = fills && !_lyrics;
    final besideLyrics = twoPane && ref.watch(landscapeLyricsArtworkProvider);
    // Lyrics run under the clear bar to the top of the screen; the layout
    // keeps the rest of the player below it.
    final barHeight = besideLyrics
        ? 0.0
        : MediaQuery.paddingOf(context).top + kToolbarHeight;
    // The page's own background is painted below the scaffold, where it
    // moves to the next song's colour on its own.
    final page = PageRecede(
      child: SleepTimerDim(
        child: Scaffold(
          extendBodyBehindAppBar: true,
          backgroundColor: Colors.transparent,
          appBar: _bar(context, item, track, scheme, overCover: overCover),
          body: SafeArea(
            top: false,
            child: Column(
              children: [
                if (besideLyrics) ...[
                  SizedBox(height: MediaQuery.viewPaddingOf(context).top),
                  PlayerLyricsControlsCollapse(
                    hidden: _immersive,
                    child: const SizedBox(height: kToolbarHeight),
                  ),
                ],
                Expanded(
                  child: StillWhenCovered(
                    child: _songSwipe(
                      MaterialPlayerLayout(
                        mediaItem: item,
                        seekPreview: _seekPreview,
                        colorScheme: scheme,
                        showLyrics: _lyrics,
                        immersive: _immersive,
                        compactPlayer: ref.watch(compactPlayerProvider),
                        onCompactPlayerTouch: () => _compactTouched = true,
                        fullScreenArtwork: fills,
                        titleTop: _titleTop,
                        landscapeLyricsArtwork: besideLyrics,
                        barHeight: barHeight,
                        lyricsBuilder: _lyricsPage,
                        onOpenLyrics: track == null ? null : _toggleLyrics,
                        onOpenQueue: _openQueue,
                      ),
                    ),
                  ),
                ),
                PlayerLyricsControlsCollapse(
                  hidden: _immersive,
                  child: PlayerMorphPart(
                    role: PlayerMorphRole.band,
                    // Keeps the same parent while the phone turns.
                    child: RepaintBoundary(
                      child: PlayerQueueSwipeRegion(
                        onOpenQueue: _openQueue,
                        child: _footer(context, scheme, track),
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
    return Stack(
      fit: StackFit.expand,
      children: [
        RepaintBoundary(
          child: backdrop
              ? MaterialPlayerBackdrop(
                  mediaItem: item,
                  colorScheme: scheme,
                  showArtwork: overCover,
                  fadeStart:
                      1 -
                      (1 - MaterialPlayerBackdrop.mediumFadeStart) *
                          settings.fade.reach,
                  wholeCover: settings.whole,
                  titleTop: _titleTop,
                  movingBackground: settings.moves,
                )
              : settings.moves
              ? MaterialMovingBackdrop(
                  artUri: item.artUri?.toString(),
                  surface: scheme.surface,
                )
              : PlayerArtworkSurface(surface: scheme.surface),
        ),
        Listener(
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
          child: page,
        ),
      ],
    );
  }

  /// A sideways swipe on the cover changes the song.
  Widget _songSwipe(Widget child) => Consumer(
    child: child,
    builder: (context, ref, child) {
      final queue = ref.watch(playQueueProvider);
      return PlayerTrackSwipe(
        queue: queue,
        currentIndex: ref.watch(currentQueueIndexProvider),
        onSelected: (chosen) async {
          final at = queue.indexWhere((item) => identical(item, chosen));
          if (at >= 0) {
            ref.read(musicPlayerControllerProvider).skipToQueueItem(at);
          }
        },
        child: child!,
      );
    },
  );

  PreferredSizeWidget _bar(
    BuildContext context,
    MediaItem item,
    Track? track,
    ColorScheme scheme, {
    required bool overCover,
  }) {
    final dark = scheme.brightness == Brightness.dark;
    final ink = overCover ? Colors.white : scheme.onSurface;
    return _FoldingBar(
      hidden: _immersive,
      child: AppBar(
        backgroundColor: Colors.transparent,
        foregroundColor: ink,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        // The player ends on the scheme's surface, which can be light, while
        // its status bar stays over the cover.
        systemOverlayStyle:
            (overCover || dark
                    ? SystemUiOverlayStyle.light
                    : SystemUiOverlayStyle.dark)
                .copyWith(
                  statusBarColor: Colors.transparent,
                  systemNavigationBarColor: Colors.transparent,
                  systemNavigationBarIconBrightness: dark
                      ? Brightness.light
                      : Brightness.dark,
                ),
        automaticallyImplyLeading: false,
        centerTitle: true,
        excludeHeaderSemantics: true,
        title: SleepTimerPill(colorScheme: scheme),
        leading: AppIconButton(
          tooltip: tr('Close player'),
          color: ink,
          icon: const AppIcon(Icons.keyboard_arrow_down),
          onPressed: _minimize,
        ),
        actions: [
          if (track != null)
            Builder(
              builder: (button) => AppIconButton(
                tooltip: tr('More for this track'),
                color: ink,
                icon: const AppIcon(Icons.more_vert),
                onPressed: () => _showMore(button, item, track),
              ),
            ),
        ],
      ),
    );
  }

  /// The playing song's lyrics, or room for them until it is known.
  Widget _lyricsPage(BuildContext context) => Consumer(
    builder: (context, ref, _) {
      final track = ref.watch(playingTrackProvider);
      if (track == null) return const SizedBox.expand();
      return LyricsScreenAwake(
        child: Stack(
          fit: StackFit.expand,
          children: [
            NotificationListener<ScrollUpdateNotification>(
              onNotification: _onLyricsScroll,
              child: LyricsPanel(track: track),
            ),
            PositionedDirectional(
              end: 24,
              bottom: 8,
              child: PlayerLyricsControlsVisibility(
                hidden: _immersive,
                child: LyricsOptions(
                  track: track,
                  visible: !_immersive,
                  isFullscreen: _immersive,
                  onToggleFullscreen: () {
                    // By hand it also works where it wouldn't by itself.
                    if (_hidingLayout) {
                      setState(() => _controlsHidden = !_controlsHidden);
                    }
                  },
                ),
              ),
            ),
          ],
        ),
      );
    },
  );

  /// Lyrics, shuffle and repeat, and where the sound goes.
  Widget _footer(BuildContext context, ColorScheme scheme, Track? track) {
    final pills = materialPhonePlayer(context)
        ? playerControlScheme(scheme)
        : scheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 0, 28, 8),
      child: LayoutBuilder(
        builder: (context, footer) {
          // Four segments and their gaps; a narrow phone narrows them evenly
          // instead of overflowing.
          final segment = math.min(
            PlayerPlaybackModeToolbar.segmentWidth,
            (footer.maxWidth - 3 * context.tokens.gapSm) / 4,
          );
          return Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              // Filled pills like the shuffle and repeat segments between
              // them.
              ExpressiveIconButton(
                tooltip: _lyrics ? tr('Hide lyrics') : tr('Show lyrics'),
                selected: _lyrics,
                width: segment,
                foregroundColor: _lyrics
                    ? pills.onPrimaryContainer
                    : scheme.onSurfaceVariant,
                backgroundColor: _lyrics
                    ? pills.primaryContainer
                    : pills.surfaceContainerHigh,
                icon: const AppIcon(Icons.lyrics_outlined),
                onPressed: track == null && !_lyrics ? null : _toggleLyrics,
              ),
              UpNextPart(
                role: UpNextPartRole.modes,
                child: PlayerPlaybackModeToolbar(
                  colorScheme: pills,
                  width: segment,
                ),
              ),
              ExpressiveIconButton(
                tooltip: tr('Audio output'),
                width: segment,
                foregroundColor: scheme.onSurfaceVariant,
                backgroundColor: pills.surfaceContainerHigh,
                icon: const AppIcon(Icons.speaker_group_outlined),
                onPressed: showAudioOutputPicker,
              ),
            ],
          );
        },
      ),
    );
  }
}

/// The player's bar, which fades away with the controls and comes in on the
/// growing player's top edge.
class _FoldingBar extends StatelessWidget implements PreferredSizeWidget {
  const _FoldingBar({required this.hidden, required this.child});

  final bool hidden;
  final PreferredSizeWidget child;

  @override
  Size get preferredSize => child.preferredSize;

  @override
  Widget build(BuildContext context) => PlayerMorphPart(
    role: PlayerMorphRole.topBar,
    child: PlayerLyricsControlsVisibility(hidden: hidden, child: child),
  );
}
