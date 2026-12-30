// From Mornye (lib/widgets/player_lyric_preview.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder. Changed for NocTune:
// it reads NocTune's lyrics and position, shows the line to come before the
// first one and in a break, fills every line as NocTune's lyrics page does,
// timed word by word or not, and a line that leaves keeps its place and its
// slide.

import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/tr.dart';
import '../../data/models/track.dart';
import '../../features/lyrics/lyric_fill.dart';
import '../../features/lyrics/lyrics.dart';
import '../../features/lyrics/lyrics_settings.dart';
import '../../features/lyrics/lyrics_source.dart';
import '../../features/lyrics/shown_lyrics.dart';
import 'lyric_gaps.dart';
import 'lyric_line_scroller.dart';
import 'material/look_icon.dart';

/// The synced line being sung, under the artist on the player. Tapping it
/// opens the full lyrics. It takes no room until the song has synced lyrics.
class PlayerLyricPreview extends ConsumerStatefulWidget {
  const PlayerLyricPreview({
    super.key,
    required this.track,
    required this.seekPreview,
    required this.onTap,
  });

  final Track track;

  /// Where the seek bar is held, while it is.
  final ValueListenable<Duration?> seekPreview;
  final VoidCallback onTap;

  @override
  ConsumerState<PlayerLyricPreview> createState() => _PlayerLyricPreviewState();
}

/// A line to show and whether it is still to come; no line at all once the
/// last one is over.
typedef _Shown = ({int index, bool upcoming});

class _PlayerLyricPreviewState extends ConsumerState<PlayerLyricPreview> {
  /// The next line shows this early, so its fade ends as its first word
  /// starts.
  static const _lineLead = Duration(milliseconds: 80);

  /// A finished line stays this long before the next one takes its place.
  static const _lineHold = Duration(seconds: 2);

  /// How long a song known to have no synced lyrics keeps the row before it
  /// closes.
  static const _closeGrace = Duration(milliseconds: 600);

  static const _placeholder = '•••';

  /// Whether the row holds its height; see [_syncRow].
  bool _open = false;
  Timer? _closeTimer;

  Lyrics? _source;
  Lyrics _timeline = const Lyrics([], synced: true);

  @override
  void dispose() {
    _closeTimer?.cancel();
    super.dispose();
  }

  /// Opens the row for a song with synced lyrics and keeps it while the
  /// next song's lyrics are [pending], so a change between two songs with
  /// lyrics moves nothing around it. The row closes, once, when the song
  /// turns out to have none.
  void _syncRow({required bool hasLines, required bool pending}) {
    if (hasLines || pending) {
      _closeTimer?.cancel();
      _closeTimer = null;
      if (hasLines) _open = true;
    } else if (_open && _closeTimer == null) {
      _closeTimer = Timer(_closeGrace, () {
        _closeTimer = null;
        if (mounted) setState(() => _open = false);
      });
    }
  }

  /// The latest position the line has followed.
  Duration _followed = Duration.zero;

  /// [position], unless it is a report a little behind the last one: that
  /// must not step back to the line before for a moment.
  Duration _follow(Duration position) {
    final behind = _followed - position;
    if (behind <= Duration.zero ||
        behind >= const Duration(milliseconds: 750)) {
      _followed = position;
    }
    return _followed;
  }

  /// What to show at [position], which has the listener's timing offset in it.
  _Shown? _shownAt(Duration position) {
    final lines = _timeline.lines;
    final probe = position + _lineLead;
    var index = _timeline.indexAt(probe);
    if (index >= 0 && lines[index].text.trim().isNotEmpty) {
      final end = lines[index].end;
      if (end == null || probe <= end + _lineHold) {
        return (index: index, upcoming: false);
      }
    }
    do {
      index++;
    } while (index < lines.length && lines[index].text.trim().isEmpty);
    return index < lines.length ? (index: index, upcoming: true) : null;
  }

  @override
  Widget build(BuildContext context) {
    final track = widget.track;
    final loaded = ref.watch(
      shownLyricsProvider(lyricsKeyOf(track)),
    );
    final found = loaded.value?.lyrics;
    if (!identical(found, _source)) {
      _source = found;
      _followed = Duration.zero;
      _timeline = Lyrics(
        found != null && found.synced
            ? lyricsWithBreaks(found.lines)
            : const [],
        synced: true,
      );
    }
    final hasLines = _timeline.lines.isNotEmpty;
    _syncRow(hasLines: hasLines, pending: loaded.isLoading && found == null);
    if (!hasLines) return _row(context, blank: true);

    final offset = Duration(
      milliseconds: ref.watch(lyricsTimingProvider(track.id)),
    );
    return ValueListenableBuilder<Duration?>(
      valueListenable: widget.seekPreview,
      builder: (context, held, _) => Consumer(
        builder: (context, ref, _) {
          // The position comes many times a second, the next line seldom.
          final playing = ref.watch(
            lyricsPositionProvider.select(
              (position) =>
                  _shownAt(_follow(position.value ?? Duration.zero) + offset),
            ),
          );
          // The rest only matters to a line too long for its room: whether
          // the music moves, how fast, and where a seek has put it.
          final (advancing, speed) = ref.watch(
            playbackStateProvider.select((state) {
              final now = state.value;
              return (
                (now?.playing ?? false) &&
                    now?.processingState == AudioProcessingState.ready,
                now?.speed ?? 1.0,
              );
            }),
          );
          ref.watch(
            playbackStateProvider.select(
              (state) => state.value?.updatePosition,
            ),
          );
          final position =
              (held ??
                  ref.read(lyricsPositionProvider).value ??
                  Duration.zero) +
              offset;
          final shown = held == null ? playing : _shownAt(position);
          final lines = _timeline.lines;
          return _row(
            context,
            line: shown == null ? null : lines[shown.index],
            nextStart: shown != null && shown.index + 1 < lines.length
                ? lines[shown.index + 1].time
                : null,
            position: position,
            offset: offset,
            held: held != null,
            advancing: advancing && held == null,
            speed: speed,
          );
        },
      ),
    );
  }

  /// The row: [line], dimmed until it is sung; the placeholder when there
  /// is none left; or with [blank] its bare height while the next
  /// song's lyrics load.
  Widget _row(
    BuildContext context, {
    LyricLine? line,
    Duration? nextStart,
    Duration position = Duration.zero,
    Duration offset = Duration.zero,
    bool held = false,
    bool advancing = false,
    double speed = 1,
    bool blank = false,
  }) {
    final still = MediaQuery.disableAnimationsOf(context);
    // A line fades out faster than the next one fades in.
    final enter = still ? Duration.zero : const Duration(milliseconds: 180);
    final exit = still ? Duration.zero : const Duration(milliseconds: 120);
    final colorScheme = Theme.of(context).colorScheme;
    final textColor = colorScheme.onSurface.withValues(alpha: 0.88);
    final style = Theme.of(context).textTheme.bodyLarge!
        .copyWith(fontWeight: FontWeight.w500, color: textColor);
    // The first of the lines a file gives for one moment is the one sung.
    // With the translation asked for, that takes its place where there is one.
    final translation =
        ref.watch(
          lyricsSettingsProvider.select((s) => s.playerLyricSnippetTranslation),
        )
        ? line?.supplements.where((beside) => beside.isTranslation).firstOrNull
        : null;
    final text = (translation?.text ?? line?.text ?? '')
        .trim()
        .split('\n')
        .first;

    final Widget child;
    if (blank) {
      // An empty line is as tall as a written one.
      child = Text('', key: const ValueKey('blank'), maxLines: 1, style: style);
    } else if (line == null) {
      child = Text(
        _placeholder,
        key: const ValueKey(_placeholder),
        maxLines: 1,
        style: style.copyWith(
          letterSpacing: 2,
          color: textColor.withValues(alpha: 0.55),
        ),
      );
    } else {
      // It waits dimmed and fills as it is sung; a long one slides to keep
      // the sung part in view.
      child = _SungLine(
        key: ValueKey('line-${line.time!.inMilliseconds}-$text'),
        line: LyricLine(
          text,
          line.time,
          translation?.words ?? line.words,
          line.end,
        ),
        style: style,
        nextStart: nextStart,
        position: position,
        offset: offset,
        held: held,
        advancing: advancing,
        speed: speed,
      );
    }

    final shownKey = child.key;
    final row = Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 2),
      child: ExcludeSemantics(
        excluding: blank,
        child: Semantics(
          container: true,
          button: true,
          label: tr('Lyrics'),
          value: text,
          excludeSemantics: true,
          onTap: blank ? null : widget.onTap,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: blank
                  ? null
                  : () {
                      HapticFeedback.selectionClick();
                      widget.onTap();
                    },
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                // No leading inset: the line starts under the title's edge.
                padding: const EdgeInsetsDirectional.fromSTEB(0, 3, 4, 3),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: LayoutBuilder(
                        builder: (context, room) => AnimatedSwitcher(
                          duration: enter,
                          reverseDuration: exit,
                          switchInCurve: Curves.easeOutQuad,
                          switchOutCurve: Curves.easeInQuad.flipped,
                          layoutBuilder: (current, previous) => _LineChange(
                            current: current,
                            previous: previous,
                            room: room.maxWidth,
                            duration: enter,
                          ),
                          // The arriving line rises into place as it fades in.
                          // The one it replaces fades where it is: sliding it
                          // back down read as the row bouncing.
                          transitionBuilder: (child, animation) =>
                              FadeTransition(
                                opacity: animation,
                                child: SlideTransition(
                                  position: child.key == shownKey
                                      ? Tween<Offset>(
                                          begin: const Offset(0, 0.25),
                                          end: Offset.zero,
                                        ).animate(animation)
                                      : const AlwaysStoppedAnimation(
                                          Offset.zero,
                                        ),
                                  child: child,
                                ),
                              ),
                          child: child,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    AnimatedOpacity(
                      opacity: blank ? 0 : 1,
                      duration: blank ? exit : enter,
                      child: LookIcon(
                        CupertinoIcons.forward,
                        size: 14,
                        color: colorScheme.onSurface.withValues(alpha: 0.55),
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
    return TweenAnimationBuilder<double>(
      tween: Tween(end: _open ? 1 : 0),
      duration: still ? Duration.zero : const Duration(milliseconds: 300),
      curve: Curves.easeInOutCubic,
      builder: (context, shown, row) {
        final factor = shown.clamp(0.0, 1.0);
        if (factor == 0) return const SizedBox.shrink();
        return ClipRect(
          child: Align(
            alignment: AlignmentDirectional.topStart,
            widthFactor: 1,
            heightFactor: factor,
            child: Opacity(opacity: factor, child: row),
          ),
        );
      },
      child: row,
    );
  }
}

/// The arriving line over the ones that are leaving. The arriving one sets the
/// width, so the chevron glides to its end; the others are uncovered or
/// covered by that, but stay as they are.
class _LineChange extends StatelessWidget {
  const _LineChange({
    required this.current,
    required this.previous,
    required this.room,
    required this.duration,
  });

  final Widget? current;
  final List<Widget> previous;

  /// The most a line can take.
  final double room;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    // A line has the same widgets around it, under the same key, before and
    // after it starts to leave. Placed anew it would start over, and one that
    // had slid along would jump back to its beginning. For the same reason a
    // leaving line keeps all of its room instead of the arriving one's width.
    Widget place(Widget line, {required bool leaving}) =>
        Positioned.directional(
          key: line.key,
          textDirection: Directionality.of(context),
          start: leaving ? 0 : null,
          top: leaving ? 0 : null,
          bottom: leaving ? 0 : null,
          width: leaving ? room : null,
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            widthFactor: leaving ? null : 1,
            heightFactor: leaving ? null : 1,
            child: line,
          ),
        );
    final lines = Stack(
      alignment: AlignmentDirectional.centerStart,
      clipBehavior: Clip.none,
      children: [
        for (final line in previous) place(line, leaving: true),
        if (current case final line?) place(line, leaving: false),
      ],
    );
    return ClipRect(
      clipper: const _SidesOnly(),
      child: duration == Duration.zero
          ? lines
          : AnimatedSize(
              alignment: AlignmentDirectional.centerStart,
              duration: duration,
              curve: Curves.easeOutQuad,
              clipBehavior: Clip.none,
              child: lines,
            ),
    );
  }
}

/// Cuts at the sides only: the arriving line starts below its place, and its
/// letters must not lose their feet on the way up.
class _SidesOnly extends CustomClipper<Rect> {
  const _SidesOnly();

  @override
  Rect getClip(Size size) =>
      Rect.fromLTRB(0, -size.height, size.width, 2 * size.height);

  @override
  bool shouldReclip(_SidesOnly oldClipper) => false;
}

/// One line of the song on one line of the screen, lighting up word by word
/// as it is sung. It is the same line for as long as it is shown.
class _SungLine extends ConsumerStatefulWidget {
  const _SungLine({
    super.key,
    required this.line,
    required this.style,
    required this.nextStart,
    required this.position,
    required this.offset,
    required this.held,
    required this.advancing,
    required this.speed,
  });

  final LyricLine line;
  final TextStyle style;
  final Duration? nextStart;

  /// Where the song is, with the listener's timing [offset] in it.
  final Duration position;
  final Duration offset;

  /// Whether [position] is where the seek bar is held.
  final bool held;

  /// Whether the song moves on from [position] by itself, and how fast.
  final bool advancing;
  final double speed;

  @override
  ConsumerState<_SungLine> createState() => _SungLineState();
}

class _SungLineState extends ConsumerState<_SungLine>
    with SingleTickerProviderStateMixin {
  /// The furthest the clock runs ahead of the last position it was told.
  static const _maxCoast = Duration(milliseconds: 300);

  late final _units = lyricUnits(widget.line, nextLineAt: widget.nextStart);

  /// The same stretches for the slide, so it goes along with the fill.
  late final _words = [
    for (final (index, unit) in _units.indexed)
      LyricWord(
        widget.line.text.substring(
          index == 0 ? 0 : unit.start,
          index + 1 < _units.length
              ? _units[index + 1].start
              : widget.line.text.length,
        ),
        unit.from,
      ),
  ];
  late final Duration _end = _units.isEmpty
      ? widget.line.time!
      : _units.last.to;

  // The player reports the position twenty times a second; between reports
  // this runs on from the last one, so the fill moves at the screen's rate.
  late final _clock = ValueNotifier(widget.position);
  late final _frames = createTicker((_) => _tick());
  final _sinceReport = Stopwatch()..start();
  late Duration _reported = widget.position;

  @override
  void didUpdateWidget(_SungLine oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.position != widget.position ||
        oldWidget.advancing != widget.advancing) {
      _report(widget.position);
    }
  }

  @override
  void dispose() {
    _frames.dispose();
    _clock.dispose();
    super.dispose();
  }

  void _report(Duration position) {
    _reported = position;
    _sinceReport.reset();
    _tick();
  }

  void _tick() {
    var now = _reported;
    if (widget.advancing) {
      final coast = _sinceReport.elapsed * widget.speed;
      now += coast > _maxCoast ? _maxCoast : coast;
    }
    // With reduced motion the line lights up at once instead of filling.
    _clock.value =
        MediaQuery.disableAnimationsOf(context) && now >= widget.line.time!
        ? _end
        : now;
    _syncFrames();
  }

  /// Frames are needed only while there is something left to fill.
  void _syncFrames() {
    final needed =
        widget.advancing &&
        _clock.value < _end &&
        !MediaQuery.disableAnimationsOf(context);
    if (needed == _frames.isActive) return;
    needed ? _frames.start() : _frames.stop();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(lyricsPositionProvider, (_, next) {
      final position = next.value;
      if (position != null && !widget.held) {
        _report(position + widget.offset);
      }
    });
    _syncFrames();
    return RepaintBoundary(
      child: LyricLineScroller(
        text: widget.line.text,
        words: _words,
        style: widget.style,
        start: widget.line.time!,
        end: _end,
        nextStart: widget.nextStart,
        position: widget.position,
        advancing: widget.advancing,
        speed: widget.speed,
        child: LyricFill(
          text: widget.line.text,
          style: widget.style,
          units: _units,
          position: _clock,
          singleLine: true,
        ),
      ),
    );
  }
}
