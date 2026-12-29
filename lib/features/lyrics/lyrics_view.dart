import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter, lerpDouble;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/device_profile.dart';
import '../../app/providers.dart';
import '../../core/theme/noc_theme.dart';
import '../../core/widgets/pill_button.dart';
import '../../data/models/track.dart';
import '../../third_party/mornye/context_menu.dart';
import '../../third_party/mornye/lyric_edge_fade.dart';
import '../../third_party/mornye/lyric_gaps.dart';
import '../../third_party/mornye/lyric_motion.dart';
import '../../third_party/mornye/player_layout.dart';
import '../settings/settings_controller.dart';
import 'lyric_fill.dart';
import 'lyrics.dart';
import 'lyrics_offset.dart';
import 'lyrics_share_screen.dart';
import 'lyrics_source.dart';

/// Lets the user pick a lyrics file for [track], and says so when the file
/// holds nothing readable.
Future<void> importLyricsWithFeedback(
  BuildContext context,
  WidgetRef ref,
  Track track,
) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    await importLyricsFor(track, ref);
  } on InvalidLyricsFile {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text(
            'That file has no lyrics NocTune can read. Try another file.',
          ),
        ),
      );
  }
}

/// Forgets the lyrics file imported for [track]; lyrics beside or inside the
/// audio file, if any, show again.
Future<void> removeImportedLyrics(WidgetRef ref, Track track) async {
  await ref.read(libraryRepositoryProvider).removeImportedLyrics(track.id);
  ref.invalidate(lyricsProvider((trackId: track.id, uri: track.uri)));
}

/// The lyrics page of the player, for a dark backdrop.
///
/// Synced lyrics follow the real playback position: the line being sung is
/// bright and sharp near the top, and the others wait below it, dimmer and
/// out of focus. Tapping a line seeks to it. Lyrics without timestamps are
/// shown as plain text and are labelled as not synced; no timing is ever
/// invented for them.
class LyricsPanel extends ConsumerWidget {
  const LyricsPanel({super.key, required this.track});

  final Track track;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final loaded = ref.watch(
      lyricsProvider((trackId: track.id, uri: track.uri)),
    );
    final scale = ref.watch(settingsProvider.select((s) => s.lyricsScale));
    final found = loaded.value;

    final Widget content;
    if (loaded.isLoading && found == null) {
      content = const _Loading(key: ValueKey('loading'));
    } else if (found == null) {
      content = _Empty(
        key: const ValueKey('empty'),
        failed: loaded.hasError,
        onImport: () => importLyricsWithFeedback(context, ref, track),
      );
    } else if (found.lyrics.synced) {
      content = _SyncedLyrics(
        // A new track starts at the top with fresh state.
        key: ValueKey('synced-${track.id}'),
        track: track,
        lyrics: found.lyrics,
        scale: scale,
      );
    } else {
      content = _PlainLyrics(
        key: ValueKey('plain-${track.id}'),
        lyrics: found.lyrics,
        scale: scale,
      );
    }

    return AnimatedSwitcher(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 150),
      child: content,
    );
  }
}

/// What can be changed about the lyrics on screen, behind one round button
/// over their lower corner: the timing, the text size, the file they come
/// from, and whether they have the whole screen.
class LyricsOptions extends ConsumerStatefulWidget {
  const LyricsOptions({
    super.key,
    required this.track,
    required this.visible,
    required this.isFullscreen,
    required this.onToggleFullscreen,
  });

  final Track track;

  /// Whether the button is on screen; it goes with the player's controls.
  final bool visible;

  /// Whether the player's controls are out of the way.
  final bool isFullscreen;
  final VoidCallback onToggleFullscreen;

  @override
  ConsumerState<LyricsOptions> createState() => _LyricsOptionsState();
}

class _LyricsOptionsState extends ConsumerState<LyricsOptions> {
  bool _menuOpen = false;
  bool _showSizeSlider = false;

  @override
  void didUpdateWidget(LyricsOptions oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.visible) _showSizeSlider = false;
  }

  Future<void> _showMenu(BuildContext button) async {
    final track = widget.track;
    final found = ref
        .read(lyricsProvider((trackId: track.id, uri: track.uri)))
        .value;
    final offset = ref.read(lyricsOffsetOfProvider(track.id));
    final scale = ref.read(settingsProvider).lyricsScale;
    setState(() => _menuOpen = true);
    final action = await showMornyeContextMenu<VoidCallback>(
      context: button,
      preferAbove: true,
      builder: (menu) {
        MornyeMenuAction item(
          IconData icon,
          String label,
          VoidCallback run, {
          String? subtitle,
          bool destructive = false,
        }) => MornyeMenuAction(
          icon: icon,
          label: label,
          subtitle: subtitle,
          destructive: destructive,
          onPressed: () => Navigator.of(menu).pop(run),
        );
        return MornyeContextMenu(
          dense: true,
          groups: [
            [
              if (found != null && found.lyrics.synced)
                item(
                  CupertinoIcons.timer,
                  'Lyrics timing…',
                  () => showLyricsOffsetDialog(context, track.id),
                  subtitle: offset == 0
                      ? null
                      : '${offset > 0 ? '+' : ''}$offset ms',
                ),
              if (found != null)
                item(
                  CupertinoIcons.textformat_size,
                  'Text size',
                  () => setState(() => _showSizeSlider = true),
                  subtitle: scale == 1 ? null : '${(scale * 100).round()}%',
                ),
              item(
                widget.isFullscreen
                    ? CupertinoIcons.fullscreen_exit
                    : CupertinoIcons.fullscreen,
                widget.isFullscreen ? 'Exit full screen' : 'Full screen',
                widget.onToggleFullscreen,
              ),
            ],
            [
              if (found != null)
                item(CupertinoIcons.share, 'Share lyrics…', () {
                  final lyrics = found.lyrics;
                  final at =
                      (ref.read(lyricsPositionProvider).value ??
                          Duration.zero) +
                      Duration(milliseconds: offset);
                  openLyricsShare(
                    context,
                    track: track,
                    lyrics: lyrics,
                    row: lyrics.synced
                        ? lyricsShareRowOf(lyrics, lyrics.indexAt(at))
                        : -1,
                  );
                }),
              item(
                CupertinoIcons.doc,
                'Import lyrics file…',
                () => importLyricsWithFeedback(context, ref, track),
              ),
              if (found?.origin == LyricsOrigin.imported)
                item(
                  CupertinoIcons.delete,
                  'Remove imported lyrics',
                  () => removeImportedLyrics(ref, track),
                  destructive: true,
                ),
            ],
          ],
        );
      },
    );
    if (!mounted) return;
    setState(() => _menuOpen = false);
    action?.call();
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final lit = _menuOpen || _showSizeSlider;
    final slider = _showSizeSlider
        ? ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: math.min(
                320,
                MediaQuery.sizeOf(context).width - 2 * kPlayerContentInset,
              ),
            ),
            child: const _SizeSlider(),
          )
        : const SizedBox.shrink();
    return IgnorePointer(
      ignoring: !widget.visible,
      child: ExcludeSemantics(
        excluding: !widget.visible,
        child: AnimatedOpacity(
          opacity: widget.visible ? 1 : 0,
          duration: still ? Duration.zero : const Duration(milliseconds: 300),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (still)
                slider
              else
                AnimatedSize(
                  duration: const Duration(milliseconds: 200),
                  alignment: Alignment.bottomRight,
                  child: slider,
                ),
              Builder(
                builder: (button) => IconButton(
                  tooltip: _showSizeSlider ? 'Done' : 'Lyrics options',
                  style: IconButton.styleFrom(
                    fixedSize: const Size.square(44),
                    backgroundColor: Colors.white.withValues(
                      alpha: lit ? 0.85 : 0.16,
                    ),
                    foregroundColor: lit ? Colors.black87 : Colors.white,
                  ),
                  icon: Icon(
                    _showSizeSlider
                        ? CupertinoIcons.checkmark
                        : CupertinoIcons.slider_horizontal_3,
                    size: 21,
                  ),
                  onPressed: () => _showSizeSlider
                      ? setState(() => _showSizeSlider = false)
                      : _showMenu(button),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---- Content states ----

class _Loading extends StatelessWidget {
  const _Loading({super.key});

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    // Lyrics usually come at once: the spinner waits a moment, so that it
    // doesn't flash between two songs.
    tween: Tween(begin: 0, end: 1),
    duration: const Duration(milliseconds: 400),
    curve: const Interval(0.625, 1),
    builder: (context, opacity, child) =>
        Opacity(opacity: opacity, child: child),
    child: const Center(
      child: CircularProgressIndicator(
        color: Colors.white,
        semanticsLabel: 'Finding lyrics',
      ),
    ),
  );
}

class _Empty extends StatelessWidget {
  const _Empty({super.key, required this.failed, required this.onImport});

  /// Whether lyrics exist but could not be read.
  final bool failed;
  final VoidCallback onImport;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              CupertinoIcons.quote_bubble,
              size: 42,
              color: Colors.white,
            ),
            const SizedBox(height: 14),
            Text(
              failed ? "Couldn't read the lyrics" : 'No lyrics',
              textAlign: TextAlign.center,
              style: text.headlineSmall?.copyWith(color: Colors.white),
            ),
            const SizedBox(height: 14),
            Text(
              failed
                  ? 'The lyrics stored with this track could not be opened.'
                  : 'No lyrics were found in this track or beside it. You '
                        'can add them from an .lrc or text file.',
              textAlign: TextAlign.center,
              style: text.bodyMedium?.copyWith(
                color: Colors.white.withValues(alpha: 0.70),
              ),
            ),
            const SizedBox(height: 20),
            PillButton(
              icon: Icons.file_open_outlined,
              label: 'Import lyrics file',
              onTap: onImport,
            ),
          ],
        ),
      ),
    );
  }
}

class _PlainLyrics extends StatelessWidget {
  const _PlainLyrics({super.key, required this.lyrics, required this.scale});

  final Lyrics lyrics;
  final double scale;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        kPlayerContentInset,
        _focusInset(context),
        kPlayerContentInset,
        LyricsCover.heightOf(context) + 90,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.sync_disabled,
                size: 16,
                color: Colors.white.withValues(alpha: 0.70),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  'Lyrics not time-synced',
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: Colors.white.withValues(alpha: 0.70)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          // The size slider is the control for this text; the system text
          // size adds to it only up to a point, so words still fit a line.
          MediaQuery.withClampedTextScaling(
            maxScaleFactor: _maxSystemTextScale,
            child: Text(
              lyrics.lines.map((line) => line.text).join('\n'),
              style: _lyricStyle(24 * scale)
                  .copyWith(fontWeight: FontWeight.w600, height: 1.6),
            ),
          ),
        ],
      ),
    );
  }
}

/// How far the system text size may enlarge lyrics on top of the app's own
/// size slider.
const _maxSystemTextScale = 1.3;

/// The lyrics' own type.
TextStyle _lyricStyle(double size) => TextStyle(
  fontFamily: nocFontFamily,
  fontSize: size,
  height: 1.4,
  fontWeight: FontWeight.w700,
  letterSpacing: 0.36,
  color: Colors.white,
  // Joined letters could not light up one after another.
  fontFeatures: const [FontFeature.disable('liga')],
);

/// How far below the top of the lyrics the line being sung rests.
double _focusInset(BuildContext context) =>
    (MediaQuery.sizeOf(context).height * 0.06).clamp(24.0, 48.0);

/// A line's own room: half the space to the next one, and what the blur of
/// a line out of focus spreads into.
const _rowPadding = EdgeInsets.symmetric(horizontal: 12, vertical: 10);

/// How bright the lines not being sung are, and the words still to come of
/// the one that is.
const _restingOpacity = 0.48;
const _waitingOpacity = 0.4;

/// How much smaller than the line being sung the others are drawn.
const _restingScale = 0.96;

// The most of a move that lines trail by, so a long jump doesn't fling them,
// and when a line change's trailing has died away, at the usual pace.
const _trailMost = 96.0;
const _trailTime = Duration(milliseconds: 1000);

/// A line change the list is following: when it began, how much further the
/// list was sent, which line it went to, and how it was paced.
typedef _Step = ({Duration at, double distance, int active, double pace});

/// Tells the lines that trail to redraw, frame by frame.
class _Frames extends ChangeNotifier {
  Duration time = Duration.zero;

  void show(Duration frame) {
    time = frame;
    notifyListeners();
  }
}

/// Timestamped lyrics that follow playback.
///
/// The list is built once. Each line watches which line is being sung and
/// redraws itself only when its own look changes, so a line change touches
/// a handful of rows instead of rebuilding the whole song. Every line is its
/// own layer, so the word fill, which repaints on every frame, redraws
/// nothing but itself.
class _SyncedLyrics extends ConsumerStatefulWidget {
  const _SyncedLyrics({
    super.key,
    required this.track,
    required this.lyrics,
    required this.scale,
  });

  final Track track;
  final Lyrics lyrics;
  final double scale;

  @override
  ConsumerState<_SyncedLyrics> createState() => _SyncedLyricsState();
}

class _SyncedLyricsState extends ConsumerState<_SyncedLyrics>
    with SingleTickerProviderStateMixin {
  // How long after the user has scrolled the list goes back to the song.
  static const _handsOff = Duration(seconds: 4);
  // The furthest the clock runs ahead of the last position it was told.
  static const _maxCoast = Duration(milliseconds: 300);
  // A line lights up this much before it is sung, so that the change is half
  // way when the singing starts. Lines whose words are timed wait for them.
  static const _early = Duration(milliseconds: 210);

  // The move carrying the list, kept so the next one can set off at the
  // speed this one has.
  ({Duration at, double distance, LyricScrollCurve curve, double pace})? _glide;
  // The frame callback that will start the next one, if one is waiting.
  int? _followFrame;
  // Where the list was last sent.
  double? _sentTo;
  // The line changes whose trailing lines are still catching up.
  final _steps = <_Step>[];
  final _trail = _Frames();

  /// True from when the user moves the list by hand until it goes back to
  /// the song. The lines come into focus so they can be read.
  final _browsing = ValueNotifier(false);
  Timer? _return;

  /// The lines, with a row for each instrumental break.
  late Lyrics _timeline = _withBreaks();
  late List<GlobalKey> _keys = _makeKeys();

  /// The line being sung, or -1 before the first.
  final _active = ValueNotifier(-1);

  // The playback position for the word fill, on every frame. The player
  // reports it twenty times a second; between reports this runs on from the
  // last one, so the fill moves at the screen's own refresh rate.
  final _clock = ValueNotifier(Duration.zero);
  late final _frames = createTicker((_) => _onFrame());
  final _sinceReport = Stopwatch();
  Duration _reported = Duration.zero;
  Duration _shown = Duration.zero;
  int _offsetMs = 0;
  bool _playing = false;
  bool _sweeping = false;

  Lyrics _withBreaks() =>
      Lyrics(lyricsWithBreaks(widget.lyrics.lines), synced: true);

  List<GlobalKey> _makeKeys() => [
    for (var i = 0; i < _timeline.lines.length; i++) GlobalKey(),
  ];

  /// When the file goes on after [line], if it does: with the next line, or
  /// with a break too short to have a row.
  Duration? _nextAfter(LyricLine line) {
    final lines = widget.lyrics.lines;
    final next = widget.lyrics.indexAt(line.time!) + 1;
    return next < lines.length ? lines[next].time : null;
  }

  void _tick() {
    final coast = _playing ? _sinceReport.elapsed : Duration.zero;
    _clock.value =
        _reported +
        (coast > _maxCoast ? _maxCoast : coast) +
        Duration(milliseconds: _offsetMs);
    _setActive(_lineAt(_clock.value));
  }

  void _onFrame() {
    _tick();
    if (_steps.isEmpty) return;
    final now = WidgetsBinding.instance.currentFrameTimeStamp;
    _steps.removeWhere((step) => now - step.at > _trailTime * step.pace);
    _trail.show(now);
    _syncFrames();
  }

  /// Frames are needed while the fill sweeps and while lines trail.
  void _syncFrames() {
    final needed = (_sweeping && _playing) || _steps.isNotEmpty;
    if (needed == _frames.isActive) return;
    needed ? _frames.start() : _frames.stop();
  }

  @override
  void initState() {
    super.initState();
    _reported = ref.read(lyricsPositionProvider).value ?? Duration.zero;
    _offsetMs = ref.read(lyricsOffsetOfProvider(widget.track.id));
    _sinceReport.start();
    _clock.value = _reported + Duration(milliseconds: _offsetMs);
    _active.value = _lineAt(_clock.value);
    // Opens on the line being sung rather than at the top.
    _follow(_active.value, animate: false);
  }

  @override
  void didUpdateWidget(_SyncedLyrics oldWidget) {
    super.didUpdateWidget(oldWidget);
    final changed = oldWidget.lyrics != widget.lyrics;
    if (changed) {
      _timeline = _withBreaks();
      _keys = _makeKeys();
      _active.value = _lineAt(_shown);
    }
    // Everything has moved: straight back to the line being sung.
    if (changed || oldWidget.scale != widget.scale) {
      _follow(_active.value, animate: false);
    }
  }

  @override
  void dispose() {
    _return?.cancel();
    _cancelFollow();
    _frames.dispose();
    _trail.dispose();
    _browsing.dispose();
    _clock.dispose();
    _active.dispose();
    super.dispose();
  }

  /// The line to show as being sung at [position].
  int _lineAt(Duration position) {
    // A report a little behind the clock must not undo a line change.
    final behind = _shown - position;
    if (behind > Duration.zero && behind < const Duration(milliseconds: 750)) {
      position = _shown;
    }
    _shown = position;
    final index = _timeline.indexAt(position + _early);
    if (index < 0) return index;
    final line = _timeline.lines[index];
    return line.words.isNotEmpty && line.time! > position
        ? _timeline.indexAt(position)
        : index;
  }

  void _setActive(int index) {
    if (index == _active.value) return;
    _active.value = index;
    _follow(index);
  }

  /// How fast the list is still moving at [now], in pixels a second.
  double _glideSpeed(Duration now) {
    final glide = _glide;
    if (glide == null) return 0;
    final t =
        (now - glide.at).inMicroseconds /
        (kLyricScrollTime.inMicroseconds * glide.pace);
    if (t < 0 || t >= 1) return 0;
    return glide.distance * glide.curve.speedAt(t) / glide.pace;
  }

  /// How far below its place line [index] is drawn at the moment, while it
  /// catches up with the list.
  double _trailOf(int index) {
    var offset = 0.0;
    for (final step in _steps) {
      final below = index - step.active;
      if (below < 1) continue;
      final since = (_trail.time - step.at).inMicroseconds / step.pace;
      final list = const LyricScrollCurve().transform(
        (since / kLyricScrollTime.inMicroseconds).clamp(0.0, 1.0),
      );
      offset +=
          step.distance *
          (list -
              lyricFollowing(below, since / Duration.microsecondsPerSecond));
    }
    return offset;
  }

  void _cancelFollow() {
    final frame = _followFrame;
    if (frame != null) {
      WidgetsBinding.instance.cancelFrameCallbackWithId(frame);
    }
    _followFrame = null;
  }

  /// Leaves the list where it is: nothing in flight, nothing trailing.
  void _letGo() {
    _glide = null;
    _sentTo = null;
    if (_steps.isEmpty) return;
    _steps.clear();
    _trail.show(_trail.time);
    _syncFrames();
  }

  /// Brings line [index] to its place near the top, unless the user is
  /// reading somewhere else.
  void _follow(int index, {bool animate = true}) {
    if (index < 0 || index >= _keys.length) return;
    if (_browsing.value) return;
    _cancelFollow();
    // Started at the top of the next frame, where an animation gets under
    // way in that same frame. Started after a frame, a move that replaces
    // one still running would stand still for a frame first.
    _followFrame = WidgetsBinding.instance.scheduleFrameCallback((now) {
      _followFrame = null;
      final target = _keys[index].currentContext;
      if (!mounted || target == null) return;
      final row = target.findRenderObject()!;
      final position = Scrollable.of(target).position;
      final top = RenderAbstractViewport.of(row).getOffsetToReveal(row, 0);
      final to = (top.offset - _focusInset(context) + _rowPadding.top)
          .clamp(position.minScrollExtent, position.maxScrollExtent)
          .toDouble();
      if (!animate || MediaQuery.disableAnimationsOf(context)) {
        _letGo();
        _sentTo = to;
        position.jumpTo(to);
        return;
      }
      final distance = to - position.pixels;
      final further = to - (_sentTo ?? position.pixels);
      _sentTo = to;
      if (distance.abs() < 0.5) return;
      final line = _timeline.lines[index];
      final next = _nextAfter(line);
      final pace = lyricLinePace(next == null ? null : next - line.time!);
      // If the list is still on its way to the line before, it is not
      // stopped and started again: it sets off at the speed it already has.
      final curve = LyricScrollCurve(
        velocity: _glideSpeed(now) * pace / distance,
      );
      _glide = (at: now, distance: distance, curve: curve, pace: pace);
      _steps.add((
        at: now,
        distance: further.clamp(-_trailMost, _trailMost).toDouble(),
        active: index,
        pace: pace,
      ));
      _trail.time = now;
      _syncFrames();
      position.animateTo(to, duration: kLyricScrollTime * pace, curve: curve);
    });
  }

  bool _onScroll(ScrollNotification notification) {
    final byHand = switch (notification) {
      ScrollStartNotification(:final dragDetails) => dragDetails != null,
      ScrollUpdateNotification(:final dragDetails) => dragDetails != null,
      _ => false,
    };
    if (byHand) {
      _return?.cancel();
      _letGo();
      _browsing.value = true;
    } else if (notification is ScrollEndNotification && _browsing.value) {
      _return?.cancel();
      _return = Timer(_handsOff, () => _goBack(_active.value));
    }
    return false;
  }

  /// Follows the song again after the user has scrolled, from line [index].
  void _goBack(int index) {
    _return?.cancel();
    _browsing.value = false;
    _follow(index);
  }

  @override
  Widget build(BuildContext context) {
    final playing = ref.watch(
      playbackStateProvider.select((state) => state.value?.playing ?? false),
    );
    // Out-of-focus lines are left out with lighter effects.
    final soften =
        !ref.watch(lightEffectsProvider) && !MediaQuery.highContrastOf(context);
    ref
      ..listen(lyricsPositionProvider, (_, position) {
        _reported = position.value ?? _reported;
        _sinceReport
          ..reset()
          ..start();
        _tick();
      })
      ..listen(lyricsOffsetOfProvider(widget.track.id), (_, offset) {
        _offsetMs = offset;
        _shown = Duration.zero;
        _tick();
      });

    // With reduced motion the line lights up at once instead of filling.
    final sweep = !MediaQuery.disableAnimationsOf(context);
    _playing = playing;
    _sweeping = sweep;
    _syncFrames();

    final style = _lyricStyle(32 * widget.scale);
    final inset = _focusInset(context);
    // The lines start on one edge with the small cover above them.
    final side = kPlayerContentInset - _rowPadding.left;
    return LayoutBuilder(
      builder: (context, box) => MediaQuery.withClampedTextScaling(
        maxScaleFactor: _maxSystemTextScale,
        child: NotificationListener<ScrollNotification>(
          onNotification: _onScroll,
          // The rows' fades are drawn from this layer's own top.
          child: RepaintBoundary(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                side,
                inset - _rowPadding.top,
                side,
                // The last line, too, gets as far as its place near the top.
                math.max(0, box.maxHeight - inset - 2 * style.fontSize!),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (index, line) in _timeline.lines.indexed)
                    _LyricRow(
                      key: _keys[index],
                      index: index,
                      line: line,
                      nextLineAt: _nextAfter(line),
                      style: style,
                      active: _active,
                      clock: _clock,
                      playing: playing,
                      sweep: sweep,
                      soften: soften,
                      browsing: _browsing,
                      trail: _trail,
                      trailOf: _trailOf,
                      onTap: () {
                        _goBack(index);
                        ref.read(audioHandlerProvider).seek(line.time!);
                      },
                      onHold: line.text.trim().isEmpty
                          ? null
                          : () => openLyricsShare(
                              context,
                              track: widget.track,
                              lyrics: _timeline,
                              row: lyricsShareRowOf(_timeline, index),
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

/// One lyric line. The one being sung is at full size and lights up word by
/// word; the others are a little smaller, dimmer, and the more out of focus
/// the further away they are.
///
/// Its size on the page never changes, so the lines around it don't move
/// when it becomes active. Everything that changes is a transform or a
/// brightness, eased from where it is, which the screen can redraw on every
/// frame. Nothing changes in a single step.
class _LyricRow extends StatefulWidget {
  const _LyricRow({
    super.key,
    required this.index,
    required this.line,
    required this.nextLineAt,
    required this.style,
    required this.active,
    required this.clock,
    required this.playing,
    required this.sweep,
    required this.soften,
    required this.browsing,
    required this.trail,
    required this.trailOf,
    required this.onTap,
    required this.onHold,
  });

  final int index;
  final LyricLine line;
  final Duration? nextLineAt;
  final TextStyle style;

  /// The index of the line being sung.
  final ValueListenable<int> active;

  /// The playback position, frame by frame, for the word fill.
  final ValueListenable<Duration> clock;
  final bool playing;

  /// Whether the active line fills word by word, or lights up at once.
  final bool sweep;

  /// Whether lines away from the active one go out of focus.
  final bool soften;

  /// Whether the user is reading elsewhere in the list.
  final ValueListenable<bool> browsing;

  /// Redraws the line while it trails behind the list, by [trailOf].
  final Listenable trail;
  final double Function(int index) trailOf;
  final VoidCallback onTap;

  /// Shares the line; null for a break.
  final VoidCallback? onHold;

  @override
  State<_LyricRow> createState() => _LyricRowState();
}

class _LyricRowState extends State<_LyricRow> {
  // Beyond this many lines from the active one, every line looks the same.
  static const _reach = 10;
  // For lines that trail nothing: a listenable that never calls.
  static const _still = AlwaysStoppedAnimation<double>(0);

  /// Lines from the active one, limited to [_reach] either way: negative
  /// above, positive below. Null before the first line is reached.
  int? _relative;

  /// Whether the line is changing size at the moment.
  bool _scaling = false;

  late List<LyricUnit> _units = _makeUnits();

  List<LyricUnit> _makeUnits() =>
      lyricUnits(widget.line, nextLineAt: widget.nextLineAt);

  int? _relativeNow() {
    final active = widget.active.value;
    return active < 0
        ? null
        : (widget.index - active).clamp(-_reach, _reach).toInt();
  }

  @override
  void initState() {
    super.initState();
    _relative = _relativeNow();
    widget.active.addListener(_onActiveChanged);
    widget.browsing.addListener(_onBrowsingChanged);
  }

  @override
  void didUpdateWidget(_LyricRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.line != widget.line ||
        oldWidget.nextLineAt != widget.nextLineAt) {
      _units = _makeUnits();
    }
  }

  void _onActiveChanged() {
    final relative = _relativeNow();
    if (relative == _relative) return;
    setState(() {
      if ((relative == 0) != (_relative == 0) &&
          !MediaQuery.disableAnimationsOf(context)) {
        _scaling = true;
      }
      _relative = relative;
    });
  }

  void _onBrowsingChanged() {
    // Only lines near enough to be out of focus have anything to change.
    final relative = _relative;
    if (relative != null && relative != 0 && relative.abs() < _reach) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    widget.active.removeListener(_onActiveChanged);
    widget.browsing.removeListener(_onBrowsingChanged);
    super.dispose();
  }

  /// The line in focus, [emphasis] of the way to being the one sung.
  Widget _sharp(double emphasis) {
    final line = widget.line;
    if (!widget.sweep || (emphasis == 0 && _relative != 0)) {
      return Text(line.text, style: widget.style);
    }
    return Stack(
      children: [
        // Gives the line its size, and is what a screen reader reads.
        Text(
          line.text,
          style: widget.style.copyWith(color: const Color(0x00FFFFFF)),
        ),
        Positioned.fill(
          child: Align(
            alignment: AlignmentDirectional.topStart,
            // Repaints on every frame, and only itself.
            child: RepaintBoundary(
              child: LyricFill(
                text: line.text,
                style: widget.style,
                units: _units,
                position: widget.clock,
                // The unsung words are dimmed twice: with the line and on
                // their own. Together that goes evenly from a resting
                // line's brightness to theirs.
                waiting:
                    lerpDouble(_restingOpacity, _waitingOpacity, emphasis)! /
                    lerpDouble(_restingOpacity, 1, emphasis)!,
                lift: (widget.style.fontSize! * 0.05).clamp(0.0, 2.0),
                timed: line.words.isNotEmpty,
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// The dots that count an instrumental break down.
  Widget _dots() {
    final (:time, :end) = (time: widget.line.time!, end: widget.line.end!);
    final relative = _relative;
    final isActive = relative == 0;
    return Padding(
      padding: _rowPadding,
      child: LyricGapDots(
        start: time,
        end: end,
        color: Colors.white,
        position: isActive
            ? widget.clock
            : AlwaysStoppedAnimation(
                relative != null && relative < 0 ? end : time,
              ),
        breathes: isActive && widget.playing && widget.sweep,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final relative = _relative;
    final isActive = relative == 0;
    final distance = relative?.abs() ?? _reach;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final duration = reduceMotion ? Duration.zero : kLyricEmphasis;
    // Depth of field: the further from the line being sung, the softer.
    // Lines come back into focus while the user is reading, and lines too
    // far away to be on screen are never blurred at all.
    final softness =
        !widget.soften || widget.browsing.value || distance >= _reach
        ? 0
        : math.min(distance, 3);
    // Lines at and below the active one may be trailing, and so may one that
    // has only just been sung.
    final trailing = relative != null && relative > -3 && relative < _reach;

    final row = ListenableBuilder(
      listenable: trailing ? widget.trail : _still,
      builder: (context, child) => Transform.translate(
        offset: Offset(0, trailing ? widget.trailOf(widget.index) : 0),
        child: child,
      ),
      child: AnimatedScale(
        scale: isActive ? 1 : _restingScale,
        alignment: AlignmentDirectional.centerStart.resolve(
          Directionality.of(context),
        ),
        duration: duration,
        curve: Curves.easeOutCubic,
        // While it changes size the line is scaled as a picture. Drawing the
        // text itself at a new size on every frame makes the letters jitter
        // and has every glyph drawn afresh each time. At rest it is text
        // again, and sharp.
        filterQuality: _scaling ? FilterQuality.low : null,
        onEnd: () {
          if (_scaling) setState(() => _scaling = false);
        },
        // Its own layer, so moving or resizing the line redraws nothing.
        child: RepaintBoundary(
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: isActive ? 1 : 0),
              duration: duration,
              curve: Curves.easeInOutCubic,
              builder: (context, emphasis, _) => Opacity(
                opacity: lerpDouble(_restingOpacity, 1, emphasis)!,
                child: widget.line.text.isEmpty
                    ? _dots()
                    : _LyricText(
                        text: widget.line.text,
                        style: widget.style,
                        sharp: _sharp(emphasis),
                        softness: softness,
                        animate: !reduceMotion,
                      ),
              ),
            ),
          ),
        ),
      ),
    );

    return Semantics(
      button: true,
      selected: isActive,
      hint: 'Plays from this line',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        onLongPress: widget.onHold,
        child: LyricEdgeFade(padding: _rowPadding, child: row),
      ),
    );
  }
}

/// A lyric line's text, at a given sharpness.
///
/// Lines away from the one being sung are out of focus. Blurring text on
/// every frame is costly, so a soft line is blurred once and kept as a
/// picture ([_SoftText]). When its softness changes, the new picture comes
/// up over the old one and only then does the old one go, so the two never
/// add up to a line brighter or dimmer than it should be.
class _LyricText extends StatefulWidget {
  const _LyricText({
    required this.text,
    required this.style,
    required this.sharp,
    required this.softness,
    required this.animate,
  });

  final String text;
  final TextStyle style;

  /// The line in focus.
  final Widget sharp;

  /// 0 is sharp; each step up is further out of focus.
  final int softness;
  final bool animate;

  @override
  State<_LyricText> createState() => _LyricTextState();
}

class _LyricTextState extends State<_LyricText>
    with SingleTickerProviderStateMixin {
  late final _mix = AnimationController(
    vsync: this,
    duration: kLyricEmphasis,
    value: 1,
  );
  late final _arriving = CurvedAnimation(
    parent: _mix,
    curve: const Interval(0, 0.5, curve: Curves.fastOutSlowIn),
  );
  late final _stillThere = CurvedAnimation(
    parent: _mix,
    curve: const Interval(0.5, 1, curve: Curves.fastOutSlowIn),
  );
  late final _leaving = ReverseAnimation(_stillThere);

  /// The softness being left, while the old and new pictures are mixed.
  int? _from;

  @override
  void initState() {
    super.initState();
    _mix.addStatusListener((status) {
      if (status == AnimationStatus.completed && _from != null) {
        setState(() => _from = null);
      }
    });
  }

  @override
  void didUpdateWidget(_LyricText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.softness == widget.softness) return;
    if (widget.animate) {
      _from = oldWidget.softness;
      _mix.forward(from: 0);
    } else {
      _from = null;
      _mix.value = 1;
    }
  }

  @override
  void dispose() {
    _arriving.dispose();
    _stillThere.dispose();
    _mix.dispose();
    super.dispose();
  }

  Widget _layer(int softness) => softness == 0
      ? Padding(padding: _rowPadding, child: widget.sharp)
      : _SoftText(
          text: widget.text,
          style: widget.style,
          padding: _rowPadding,
          sigma: 1.2 + 1.2 * softness,
        );

  @override
  Widget build(BuildContext context) {
    final from = _from;
    return Stack(
      children: [
        if (from != null)
          FadeTransition(
            key: ValueKey(from),
            opacity: _leaving,
            child: ExcludeSemantics(child: _layer(from)),
          ),
        FadeTransition(
          key: ValueKey(widget.softness),
          opacity: from == null ? kAlwaysCompleteAnimation : _arriving,
          child: _layer(widget.softness),
        ),
      ],
    );
  }
}

/// Text out of focus: blurred once and kept as a picture, which is drawn
/// again only when the text, its style or its size changes.
class _SoftText extends StatefulWidget {
  const _SoftText({
    required this.text,
    required this.style,
    required this.padding,
    required this.sigma,
  });

  final String text;
  final TextStyle style;

  /// Room around the text for the blur to spread into.
  final EdgeInsets padding;
  final double sigma;

  @override
  State<_SoftText> createState() => _SoftTextState();
}

class _SoftTextState extends State<_SoftText> {
  final _picture = SnapshotController(allowSnapshotting: true);

  @override
  void didUpdateWidget(_SoftText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text ||
        oldWidget.style != widget.style ||
        oldWidget.padding != widget.padding ||
        oldWidget.sigma != widget.sigma) {
      _picture.clear();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // The text size or the reading direction changed.
    _picture.clear();
  }

  @override
  void dispose() {
    _picture.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Read here so that a change to either draws the picture again.
    MediaQuery.textScalerOf(context);
    Directionality.of(context);
    return SnapshotWidget(
      controller: _picture,
      autoresize: true,
      child: ImageFiltered(
        imageFilter: ImageFilter.blur(
          sigmaX: widget.sigma,
          sigmaY: widget.sigma,
          tileMode: TileMode.decal,
        ),
        child: Padding(
          padding: widget.padding,
          child: Text(widget.text, style: widget.style),
        ),
      ),
    );
  }
}

// ---- Controls ----

/// Text size for the lyrics, with a way back to the default.
class _SizeSlider extends ConsumerWidget {
  const _SizeSlider();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.read(settingsProvider.notifier);
    final scale = ref.watch(settingsProvider.select((s) => s.lyricsScale));
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.45),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Lyrics size: ${(scale * 100).round()}%',
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: Colors.white),
                  ),
                ),
                if (scale != 1)
                  TextButton(
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: const Size(0, 26),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    onPressed: () => settings.setLyricsScale(1),
                    child: const Text('Reset'),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                ExcludeSemantics(
                  child: Text(
                    'A',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: Colors.white.withValues(alpha: 0.70),
                    ),
                  ),
                ),
                Expanded(
                  child: Slider(
                    value: scale,
                    min: SettingsController.minLyricsScale,
                    max: SettingsController.maxLyricsScale,
                    semanticFormatterCallback: (value) =>
                        'Lyrics size ${(value * 100).round()} percent',
                    onChanged: settings.setLyricsScale,
                  ),
                ),
                ExcludeSemantics(
                  child: Text(
                    'A',
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      color: Colors.white.withValues(alpha: 0.95),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
