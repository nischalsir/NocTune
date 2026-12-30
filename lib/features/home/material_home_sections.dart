// From Mornye (lib/screens/home_tab_intro.dart and home_tab_quick.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune: its own songs and
// player.

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/tr.dart';
import '../../core/widgets/song_artwork.dart';
import '../../data/models/track.dart';
import '../../third_party/mornye/material/cover_kick.dart';
import '../../third_party/mornye/material/expressive_pressable.dart';
import '../../third_party/mornye/material/look_icon.dart';
import '../../third_party/mornye/material/material_layer.dart'
    hide playbackPositionProvider;
import '../../third_party/mornye/material/page_fold.dart' show FoldTitle;
import '../../third_party/mornye/material/playing_tile.dart';
import '../../third_party/mornye/material/progress_wave.dart';
import '../../third_party/mornye/material/rolling_line.dart';
import '../../third_party/mornye/material/shared_run.dart';
import '../../third_party/mornye/material/skeletons.dart';
import '../library/track_menu.dart';
import 'home_fold.dart';
import 'home_greeting.dart';
import 'playing_pick.dart';

/// From the screen's edge to the Material Home's cards.
const materialHomeInset = 16.0;

/// Covers of a shelf, and how round they and the tiles are.
const _coverSize = 148.0;
const _tileRadius = 14.0;
const _coverRadius = 16.0;

/// Between the sections, around the pills, and under a heading.
const materialSectionGap = 32.0;
const materialPillsGap = 22.0;
const _headingGap = 12.0;

/// The room a 48dp heading leaves above and below its text, which counts
/// towards the gaps around it.
double homeHeadingSlack(BuildContext context) {
  final style = Theme.of(context).textTheme.titleLarge;
  final line = MediaQuery.textScalerOf(context)
      .scale((style?.fontSize ?? 20) * (style?.height ?? 1.3));
  return math.max(0, (context.tokens.minTouchTarget - line) / 2);
}

/// Opens or closes the space a section takes as it comes or goes.
class HomeSectionFold extends StatefulWidget {
  const HomeSectionFold({
    super.key,
    this.padding = EdgeInsets.zero,
    this.fadesIn = true,
    required this.child,
  });

  final EdgeInsets padding;
  final Widget? child;

  /// Whether it fades in too, rather than be uncovered from its top.
  final bool fadesIn;

  @override
  State<HomeSectionFold> createState() => _HomeSectionFoldState();
}

class _HomeSectionFoldState extends State<HomeSectionFold>
    with SingleTickerProviderStateMixin {
  /// Time through the current move, from [_from] open to [_to], so a move
  /// turned back goes on from where it stands.
  AnimationController? _time;
  Curve _curve = Curves.linear;
  late double _to;
  late double _from;
  bool _fades = true;

  /// The section shown and its gap, kept while it folds away.
  Widget? _held;
  late EdgeInsets _padding = widget.padding;

  bool get _still =>
      MaterialMotionScope.reduced(context) ||
      !TickerMode.valuesOf(context).enabled;

  @override
  void initState() {
    super.initState();
    // An empty slot paints nothing. Remember its height before the first
    // answer can replace the widget in didUpdateWidget.
    _held = widget.child;
    _from = _to = _held == null ? 0 : 1;
  }

  void _finishFold() {
    _from = _to;
    _time?.value = 1;
    if (widget.child == null) _held = null;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_still && (_time?.isAnimating ?? false)) _finishFold();
  }

  @override
  void didUpdateWidget(HomeSectionFold oldWidget) {
    super.didUpdateWidget(oldWidget);
    final open = widget.child != null;
    if (open) {
      _held = widget.child;
      _padding = widget.padding;
    }
    if (open == (_to == 1)) return;
    _from = _open(_time?.value ?? 1);
    _to = open ? 1 : 0;
    // One turned back while it leaves goes on from the fade it has.
    _fades = !open || widget.fadesIn || _from > 0;
    final motion = AppMotion.surface(context);
    if (motion.duration == Duration.zero || _still) {
      _finishFold();
      return;
    }
    _curve = motion.curve;
    final time = _time ??= AnimationController(vsync: SteadyStartTicks(this));
    time.value = 0;
    time.animateTo(1, duration: motion.duration).then((_) {
      if (mounted && widget.child == null) setState(() => _held = null);
    });
  }

  @override
  void dispose() {
    _time?.dispose();
    super.dispose();
  }

  double _open(double time) =>
      lerpDouble(_from, _to, _curve.transform(time))!.clamp(0.0, 1.0);

  @override
  Widget build(BuildContext context) {
    final held = _held;
    if (held == null) return const SizedBox.shrink();
    final time = _time ?? kAlwaysCompleteAnimation;
    final open = widget.child != null;
    final motion = AppMotion.surface(context);
    return IgnorePointer(
      ignoring: !open,
      child: ExcludeSemantics(
        excluding: !open,
        child: AnimatedBuilder(
          animation: time,
          // The gap changes as another section comes or goes above.
          child: AnimatedPadding(
            padding: _padding,
            duration: motion.duration,
            curve: motion.curve,
            child: held,
          ),
          builder: (context, child) {
            final open = _open(time.value);
            return ClipRect(
              // What hangs out of a section shows once it stands.
              clipBehavior: open == 1 ? Clip.none : Clip.hardEdge,
              child: Align(
                alignment: AlignmentDirectional.topStart,
                heightFactor: open,
                child: Opacity(
                  opacity: _fades ? (open * 2 - 1).clamp(0.0, 1.0) : 1,
                  child: child,
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// A section of the Material Home: the heading, 48dp tall, over [child]. One
/// that opens a page ends with a chevron and is pressed as a whole, its ink a
/// pill around both that gives under a press.
class MaterialHomeSection extends StatelessWidget {
  const MaterialHomeSection({
    super.key,
    required this.title,
    required this.child,
    this.onShowAll,
    this.trailing,
  });

  final String title;

  /// Runs from edge to edge and pads its own items.
  final Widget child;

  /// A quiet word at the end of the heading.
  final Widget? trailing;

  /// Makes the title a navigation action, marked with a chevron.
  final VoidCallback? onShowAll;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final tokens = context.tokens;
    // The ink reaches a gap past the text on both sides.
    final pad = tokens.gapSm;
    final text = FoldTitle(
      words: title,
      child: Text(
        title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: homeHeadingStyle(context),
      ),
    );
    final onShowAll = this.onShowAll;
    final Widget heading;
    if (onShowAll == null) {
      heading = Padding(
        padding: EdgeInsetsDirectional.only(start: pad),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: tokens.minTouchTarget),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: trailing == null
                ? text
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Expanded(child: text),
                      Padding(
                        padding: EdgeInsetsDirectional.only(
                          start: tokens.gapLg,
                          end: pad,
                        ),
                        child: trailing,
                      ),
                    ],
                  ),
          ),
        ),
      );
    } else {
      heading = Align(
        alignment: AlignmentDirectional.centerStart,
        child: ExpressivePressable.builder(
          builder: (context, pressed) => InkWell(
            onTap: onShowAll,
            onHighlightChanged: pressed,
            customBorder: const StadiumBorder(),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: tokens.minTouchTarget),
              child: Padding(
                padding: EdgeInsetsDirectional.only(start: pad, end: pad / 2),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(child: text),
                    LookIcon(
                      Icons.chevron_right,
                      size: 24,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsetsDirectional.fromSTEB(
            materialHomeInset,
            0,
            materialHomeInset,
            math.max(0, _headingGap - homeHeadingSlack(context)),
          ),
          child: Semantics(
            header: true,
            child: HomeFoldHeading(child: heading),
          ),
        ),
        SkeletonCrossfade(part: true, child: child),
      ],
    );
  }
}

/// The newest songs in a shelf. The day the leading one arrived stands at the
/// end of the heading and turns over as the shelf scrolls.
class MaterialRecentlyAdded extends StatefulWidget {
  const MaterialRecentlyAdded({
    super.key,
    required this.tracks,
    required this.trackCount,
    required this.onPlay,
    required this.onOpenLibrary,
  });

  final List<Track> tracks;

  /// How many songs the Library holds.
  final int trackCount;
  final ValueChanged<int> onPlay;
  final VoidCallback onOpenLibrary;

  @override
  State<MaterialRecentlyAdded> createState() => _MaterialRecentlyAddedState();
}

class _MaterialRecentlyAddedState extends State<MaterialRecentlyAdded> {
  static const _gap = 12.0;

  final _lead = ValueNotifier((index: 0, back: false));

  @override
  void dispose() {
    _lead.dispose();
    super.dispose();
  }

  bool _scrolled(ScrollNotification notification) {
    final index = (notification.metrics.pixels / (_coverSize + _gap))
        .round()
        .clamp(0, widget.tracks.length - 1);
    final was = _lead.value.index;
    if (index != was) _lead.value = (index: index, back: index < was);
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final tracks = widget.tracks;
    return MaterialHomeSection(
      title: tr('Recently added'),
      trailing: ValueListenableBuilder(
        valueListenable: _lead,
        builder: (context, lead, _) => RollingLine(
          arrivalDay(tracks[math.min(lead.index, tracks.length - 1)].dateAdded),
          back: lead.back,
          alignment: AlignmentDirectional.centerEnd,
          style: theme.textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w500,
            color: scheme.onSurfaceVariant,
          ),
        ),
      ),
      child: SizedBox(
        height: _coverSize + 52 * MediaQuery.textScalerOf(context).scale(1),
        child: NotificationListener<ScrollNotification>(
          onNotification: _scrolled,
          child: ClipRect(
            clipper: const SidesClipper(),
            child: ListView.separated(
              clipBehavior: Clip.none,
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(
                horizontal: materialHomeInset,
              ),
              itemCount: tracks.length + 1,
              separatorBuilder: (_, _) => const SizedBox(width: _gap),
              itemBuilder: (context, index) => CoverKickPlace(
                index: index,
                child: index == tracks.length
                    ? _library(context)
                    : Consumer(
                        builder: (context, ref, _) => _ShelfTile(
                          title: tracks[index].title,
                          subtitle: tracks[index].displayArtist,
                          cover: SongArtwork(
                            tracks[index],
                            size: _coverSize,
                            radius: 0,
                          ),
                          onTap: () => widget.onPlay(index),
                          onLongPress: (tile) =>
                              showTrackMenu(tile, ref, tracks[index]),
                        ),
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// A quiet square with a plain glyph, then the name and count under it.
  Widget _library(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return _ShelfTile(
      title: tr('Library'),
      subtitle: tr('{count, plural, =1{1 track} other{{count} tracks}}', {
        'count': widget.trackCount,
      }),
      cover: ColoredBox(
        color: scheme.surfaceContainerLow,
        child: Center(
          child: LookIcon(
            Icons.library_music_outlined,
            size: 40,
            color: scheme.onSurfaceVariant,
          ),
        ),
      ),
      onTap: widget.onOpenLibrary,
    );
  }
}

/// A cover of a shelf over its two lines, which gives under a press.
class _ShelfTile extends StatelessWidget {
  const _ShelfTile({
    required this.cover,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.onLongPress,
  });

  final Widget cover;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final ValueChanged<BuildContext>? onLongPress;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final radius = BorderRadius.circular(_coverRadius);
    final onLongPress = this.onLongPress;
    return ExpressivePressable.builder(
      builder: (context, onHighlightChanged) => Semantics(
        button: true,
        label: '$title, $subtitle',
        excludeSemantics: true,
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress == null ? null : () => onLongPress(context),
          onHighlightChanged: onHighlightChanged,
          borderRadius: radius,
          child: SizedBox(
            width: _coverSize,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                KickedCover(
                  child: ClipRRect(
                    borderRadius: radius,
                    child: SizedBox.square(dimension: _coverSize, child: cover),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurface,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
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

/// Six songs one tap from playing, two across, all as tall as two lines of a
/// title. The song on air takes room from its neighbour. A page too narrow to
/// leave a title its room beside two covers takes one column, title over
/// artist.
class MaterialQuickPlay extends ConsumerWidget {
  const MaterialQuickPlay({
    super.key,
    required this.tracks,
    required this.onPlay,
  });

  final List<Track> tracks;
  final ValueChanged<int> onPlay;

  static const songCount = 6;
  static const _cover = 56.0;

  /// The least room a title needs, at the usual text size.
  static const _textRoom = 64.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shown = tracks.take(songCount).toList();
    final current = shown.indexWhere(
      (track) => ref.watch(
        songOnAirProvider(addressOf(track)).select((song) => song.current),
      ),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final tokens = context.tokens;
        final gap = tokens.gapSm;
        final width = constraints.maxWidth - 2 * materialHomeInset;
        final style = Theme.of(context).textTheme.bodyMedium;
        final scaler = MediaQuery.textScalerOf(context);
        final line = scaler.scale(
          (style?.fontSize ?? 14) * (style?.height ?? 1.43),
        );
        final extent = math.max(_cover, 2 * line + tokens.gapMd);
        final half = (width - gap) / 2;
        final single =
            half - extent - 2 * tokens.gapMd < scaler.scale(_textRoom);
        final columns = single ? 1 : 2;
        return PlayingInView(
          child: Padding(
            key: const ValueKey('home-quick-play-grid'),
            padding: const EdgeInsets.symmetric(horizontal: materialHomeInset),
            child: Column(
              children: [
                for (var row = 0; row < shown.length; row += columns) ...[
                  if (row > 0) SizedBox(height: gap),
                  SharedRun(
                    axis: Axis.horizontal,
                    height: extent,
                    gap: gap,
                    grown: current >= row && current < row + columns
                        ? current - row
                        : null,
                    // The song on air leaves its neighbour the cover.
                    extra: (length) => length - extent,
                    children: [
                      for (var index = row; index < row + columns; index++)
                        index < shown.length
                            ? _QuickTile(
                                key: ValueKey('quick-${shown[index].id}'),
                                index: index,
                                track: shown[index],
                                extent: extent,
                                rest: single ? width : half,
                                showArtist: single,
                                onTap: () => onPlay(index),
                              )
                            : const SizedBox.shrink(),
                    ],
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

/// The cover flush with the start edge of a quiet fill, and the song's title
/// beside it. The song on air takes its cover's colours and shows how far it
/// is; a tap pauses it.
class _QuickTile extends ConsumerWidget {
  const _QuickTile({
    super.key,
    required this.index,
    required this.track,
    required this.extent,
    required this.rest,
    required this.onTap,
    required this.showArtist,
  });

  final int index;
  final Track track;

  /// The tile's height and the cover's side.
  final double extent;

  /// The tile's width while no song of its row is on air.
  final double rest;
  final VoidCallback onTap;

  /// Sets the title on one line over the artist, for a wider tile.
  final bool showArtist;

  static const _playingRadius = 22.0;

  bool _wraps(BuildContext context, double room) {
    final painter = TextPainter(
      text: TextSpan(
        text: track.title,
        style: Theme.of(context).textTheme.bodyMedium
            ?.copyWith(fontWeight: FontWeight.w600),
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width > room;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playback = ref.watch(songOnAirProvider(addressOf(track)));
    final current = playback.current;
    // The room and type at rest are the same throughout the transition. Most
    // rows never move, so measure only if a title starts to change lines.
    final restRoom = math.max(0.0, rest - extent - 2 * context.tokens.gapMd);
    late final wraps = !showArtist && _wraps(context, restRoom);
    // The cover stays one widget while the tile around it moves.
    final cover = SongArtwork(track, size: extent, radius: 0);
    final press = current ? () => _toggle(ref, playback.playing) : onTap;
    return Semantics(
      button: true,
      selected: current ? true : null,
      label: '${track.title}, ${track.displayArtist}',
      onTapHint: current
          ? playingTileHint(context, playing: playback.playing)
          : null,
      onTap: press,
      excludeSemantics: true,
      child: PlayingTile(
        current: current,
        cover: track.artPath,
        builder: (context, on) {
          final scheme = Theme.of(context).colorScheme;
          final along = on.clamp(0.0, 1.0);
          final shape = RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(
              lerpDouble(_tileRadius, _playingRadius, along)!,
            ),
          );
          return ExpressivePressable(
            shape: shape,
            underlay: (shape, surface) => DecoratedBox(
              decoration: ShapeDecoration(
                color: Color.lerp(
                  scheme.surfaceContainerLow,
                  scheme.primaryContainer,
                  along,
                ),
                shape: shape,
              ),
              child: ClipPath(
                clipper: ShapeBorderClipper(shape: shape),
                child: surface,
              ),
            ),
            onTap: press,
            onLongPress: () => showTrackMenu(context, ref, track),
            child: Stack(
              fit: StackFit.expand,
              children: [
                PositionedDirectional(
                  start: 4 * along,
                  width: extent,
                  height: extent,
                  child: PlayingTileCover(
                    on: on,
                    current: current,
                    playing: playback.playing,
                    loading: playback.loading,
                    side: extent * 0.82,
                    child: KickedCover(
                      index: index,
                      turn: 0.5,
                      swell: 0.45,
                      child: cover,
                    ),
                  ),
                ),
                LayoutBuilder(
                  builder: (context, tile) => _words(
                    context,
                    along,
                    tile.maxWidth,
                    playing: playback.playing,
                    restRoom: restRoom,
                    wraps: along > 0 && along < 1 && wraps,
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  void _toggle(WidgetRef ref, bool playing) {
    final handler = ref.read(audioHandlerProvider);
    unawaited(playing ? handler.pause() : handler.play());
  }

  /// The title, over the artist or over how far the song is. They fade while
  /// the tile has no room for them.
  Widget _words(
    BuildContext context,
    double along,
    double width, {
    required bool playing,
    required double restRoom,
    required bool wraps,
  }) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final gap = context.tokens.gapMd;
    final style = theme.textTheme.bodyMedium?.copyWith(
      color: Color.lerp(scheme.onSurface, scheme.onPrimaryContainer, along),
      fontWeight: FontWeight.w600,
    );
    // A title of two lines goes to one as the tile grows, unseen halfway.
    final early = along < 0.5;
    final room = math.max(0.0, width - extent - 2 * gap - 4 * along);
    final time = theme.textTheme.bodySmall?.copyWith(
      color: scheme.onPrimaryContainer,
      fontWeight: FontWeight.w600,
    );
    Widget shut(double open, Widget child) => ClipRect(
      child: Align(
        alignment: AlignmentDirectional.topStart,
        heightFactor: open,
        child: Opacity(opacity: open, child: child),
      ),
    );
    final words = Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Opacity(
          opacity: wraps ? (2 * along - 1).abs() : 1,
          child: Text(
            track.title,
            maxLines: showArtist || !early ? 1 : 2,
            overflow: TextOverflow.ellipsis,
            style: style,
          ),
        ),
        if (showArtist && along < 1)
          shut(
            1 - along,
            Text(
              track.displayArtist,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        if (along > 0)
          shut(
            along,
            ProgressWave(
              duration: track.duration,
              playing: playing,
              color: scheme.onPrimaryContainer,
            ),
          ),
      ],
    );
    return Stack(
      children: [
        PositionedDirectional(
          start: extent + gap + 4 * along,
          top: 0,
          bottom: 0,
          width: showArtist || !early ? room : restRoom,
          child: Opacity(
            opacity: ((width - extent - 34) / 50).clamp(0.0, 1.0),
            child: Row(
              children: [
                Expanded(child: words),
                if (along > 0)
                  ClipRect(
                    child: Align(
                      alignment: AlignmentDirectional.centerEnd,
                      widthFactor: along,
                      child: Opacity(
                        opacity: along,
                        child: Padding(
                          padding: EdgeInsetsDirectional.only(start: gap),
                          child: PlayingClock(style: time),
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
}
