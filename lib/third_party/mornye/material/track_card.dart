// From Mornye (lib/widgets/track_card.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder's parent. Changed for NocTune:
// its own names and imports, and only the Material row.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/tr.dart';
import '../../../app/providers.dart';
import '../now_playing_indicator.dart';
import '../queue_swipe.dart';
import '../settings_rows.dart' show settingsGroupColor;
import 'connected_rows.dart' show connectedRowRadius;
import 'expressive_pressable.dart';
import 'look_icon.dart';
import 'material_layer.dart';
import 'player_artwork_theme.dart';
import 'selection_shift.dart';
import 'skeletons.dart';

/// How a [TrackCard] paints its container.
enum TrackCardStyle {
  /// Filled card surface: the Library, the download queue, history, and the
  /// song lists of the Material style.
  filled,

  /// Transparent container: Mornye song lists and rows inside a surface
  /// that is already filled.
  flat,
}

/// The style of a song row under a collection's header (album, playlist,
/// mix): filled in the Material style at any size, where a
/// [TrackCardSegment] joins the rows as in the Library, and flat elsewhere.
TrackCardStyle collectionTrackCardStyle(BuildContext context) =>
    materialRefreshedLayout(context)
    ? TrackCardStyle.filled
    : TrackCardStyle.flat;

/// The page arrow at the end of a Material row that opens a page (artist,
/// genre, playlist, folder), quiet as in Settings.
class RowChevron extends StatelessWidget {
  const RowChevron({super.key, this.size = 20});

  final double size;

  @override
  Widget build(BuildContext context) => LookIcon(
    Icons.chevron_right,
    size: size,
    color: Theme.of(context).colorScheme.onSurfaceVariant,
  );
}

/// Side of a song row's cover on a Material phone.
const double materialRowCoverSize = 52;

/// Corner radius of that cover.
const double materialRowCoverRadius = 10;

/// Corner radius of a grid tile's cover on a Material phone.
const double materialTileCoverRadius = 16;

/// Start inset of a title set above a Material run of rows: a step inside
/// the run's edge, where the Library's date and letter headers sit.
const double connectedRunTitleInset = 20;

/// End inset of a control beside such a title, which puts it in line with
/// the trailing controls of the rows.
const double connectedRunTrailingInset = 28;

/// Marks a filled [TrackCard] as one row of a run of cards, so the Material
/// theme draws the run as an expressive connected list: 2dp apart, large
/// corners at the ends of the run and small corners between rows.
class TrackCardSegment extends InheritedWidget {
  const TrackCardSegment({
    super.key,
    required this.first,
    required this.last,
    required super.child,
  });

  /// Positions row [index] of a run of [count] rows.
  const TrackCardSegment.at({
    Key? key,
    required int index,
    required int count,
    required Widget child,
  }) : this(
         key: key,
         first: index == 0,
         last: index == count - 1,
         child: child,
       );

  final bool first;
  final bool last;

  static TrackCardSegment? _of(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<TrackCardSegment>();
  }

  /// Corners of the enclosing segment, or null outside a connected run.
  static BorderRadius? radiusOf(BuildContext context) {
    final segment = _of(context);
    if (segment == null) return null;
    return connectedRowRadius(
      context,
      first: segment.first,
      last: segment.last,
    );
  }

  /// Outer margin of the enclosing segment, or null outside a connected run.
  static EdgeInsets? marginOf(BuildContext context) {
    final segment = _of(context);
    if (segment == null) return null;
    final tokens = context.tokens;
    return EdgeInsets.fromLTRB(
      tokens.gapLg,
      segment.first ? tokens.gapXs : 1,
      tokens.gapLg,
      segment.last ? tokens.gapXs : 1,
    );
  }

  @override
  bool updateShouldNotify(TrackCardSegment oldWidget) =>
      first != oldWidget.first || last != oldWidget.last;
}

/// The one track row in the app.
///
/// Screens provide [leading], [subtitle], [trailing], and an optional
/// [background] layer. Download progress lives in the cover and subtitle.
class TrackCard extends StatelessWidget {
  const TrackCard({
    super.key,
    required this.leading,
    required this.title,
    this.titleBadges = const [],
    this.durationLabel,
    this.subtitle,
    this.columns,
    this.trailing,
    this.background,
    this.style = TrackCardStyle.filled,
    this.isSelectionMode = false,
    this.isSelected = false,
    this.onTap,
    this.onLongPress,
    this.onContextMenu,
    this.margin,
    this.isCurrent = false,
    this.isPlaying = false,
    this.leadingArtwork = false,
    this.leadingWidth,
    this.queueSwipe,
    this.dense = false,
    this.leadingRadius,
  });

  /// Track number, cover art, or anything else that identifies the row.
  /// `Text` without a colour takes the row's supporting colour, like
  /// [subtitle].
  final Widget leading;

  final String title;

  /// Small badges after the title, for a row without a [subtitle] to
  /// carry them.
  final List<Widget> titleBadges;

  /// Optional duration beside the title, in the row's supporting colour.
  final String? durationLabel;

  /// Secondary line. A widget rather than a string because callers mix in
  /// clickable artist names, quality badges and status text. `Text` without
  /// a colour takes the row's supporting colour: `onSurfaceVariant`, or the
  /// content colour of a filled current or selected row, so leave text
  /// uncoloured rather than reading a colour from outside the row.
  final Widget? subtitle;

  /// Fixed-width information after the text, ahead of the now-playing mark,
  /// so the columns of a list line up on every row. One `bodyMedium` line.
  final Widget? columns;

  /// Hidden while [isSelectionMode] is active, so the row cannot be acted on
  /// while the user is picking items. On a filled Material row it reads a
  /// scheme whose `primary`, `onSurface` and `onSurfaceVariant` are the
  /// fill's content colour, so build its colours inside it.
  final Widget? trailing;

  /// Painted behind the content, clipped to the card.
  final Widget? background;

  final TrackCardStyle style;
  final bool isSelectionMode;
  final bool isSelected;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// Desktop right-click, with the global pointer position. See
  /// [DesktopContextMenuRegion].
  final ValueChanged<Offset>? onContextMenu;

  /// Overrides the default outer margin. Prefer the default so track lists stay
  /// aligned with each other.
  final EdgeInsetsGeometry? margin;

  /// The row is the player's current track. The Material style fills it with
  /// `primaryContainer` of the track's artwork scheme ([PlayerArtworkTheme]),
  /// rounds its ends into a pill and shows a [NowPlayingIndicator] before
  /// [trailing]. Mornye keeps the row plain and shows the title in its
  /// accent.
  final bool isCurrent;

  /// The current track is playing, so the indicator moves.
  final bool isPlaying;

  /// [leading] is square artwork, which the Material style rounds toward a
  /// circle while the row is current.
  final bool leadingArtwork;

  /// The width of a [leading] that is not a list cover, such as a track
  /// number. The Mornye separator then starts under the title.
  final double? leadingWidth;

  /// A sideways swipe that plays the song next or adds it to the queue
  /// ([QueueSwipe]). Pass the same actions the row's menu offers, or null
  /// where the menu has none. Selection mode turns it off.
  final QueueSwipeActions? queueSwipe;

  /// Content 8dp from the top and bottom of the row instead of 12: the
  /// Library rows of a Material phone.
  final bool dense;

  /// Corners of a square [leading] artwork, which the current row rounds
  /// toward a circle. Defaults to the thumbnail radius.
  final BorderRadius? leadingRadius;

  static EdgeInsets _filledMargin(BuildContext context, AppTokens tokens) =>
      TrackCardSegment.marginOf(context) ??
      EdgeInsets.symmetric(horizontal: tokens.gapLg, vertical: tokens.gapXs);

  /// Flat rows keep their content on the 16dp page margin, so the current or
  /// selected fill reaches 12dp past it on either side.
  static EdgeInsets _flatMargin(AppTokens tokens) =>
      EdgeInsets.symmetric(horizontal: tokens.gapXs, vertical: 2);

  static EdgeInsetsDirectional _contentPadding(
    AppTokens tokens, {
    required bool dense,
  }) => EdgeInsetsDirectional.symmetric(
    horizontal: tokens.gapMd,
    vertical: dense ? tokens.gapSm : tokens.gapMd,
  );

  static const _subtitleGap = SizedBox(height: 2);

  static Text _title(
    String title,
    TextTheme theme, {
    bool current = false,
    Color? color,
  }) => Text(
    title,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: theme.bodyLarge?.copyWith(
      fontWeight: current ? FontWeight.w700 : FontWeight.w500,
      color: color,
    ),
  );

  @override
  Widget build(BuildContext context) {
    // A selected current row keeps the app's selection fill, so a
    // selection reads as one colour.
    return CurrentTrackArtworkTheme(
      current: isCurrent && !isSelected,
      child: Builder(builder: _buildCard),
    );
  }

  Widget _buildCard(BuildContext context) {
    final tokens = context.tokens;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final current = isCurrent;
    final filled = style == TrackCardStyle.filled;
    final borderRadius =
        (filled ? TrackCardSegment.radiusOf(context) : null) ??
        tokens.borderRadiusCover;
    // The two styles carry their own outer margin so no call site has to
    // repeat it: flat rows sit tight inside a Mornye list and keep their
    // content on the page margin in Material, filled cards get the Material
    // list margin.
    final cardMargin =
        margin ??
        (filled ? _filledMargin(context, tokens) : _flatMargin(tokens));
    final contentPadding = _contentPadding(tokens, dense: dense);

    // Material selection and the current track use solid roles. A selected
    // current row keeps the selection fill and shows its state through the
    // shape, the glyph and the title weight.
    final Color cardColor;
    final Color? contentColor;
    if (isSelected) {
      cardColor = colorScheme.secondaryContainer;
      contentColor = colorScheme.onSecondaryContainer;
    } else if (current) {
      cardColor = colorScheme.primaryContainer;
      contentColor = colorScheme.onPrimaryContainer;
    } else if (style == TrackCardStyle.flat) {
      // Rest on the fill the row may take, at zero alpha, so becoming
      // current or selected only fades it in instead of passing through
      // the dark tint between transparent black and the fill.
      cardColor =
          (isSelectionMode
                  ? colorScheme.secondaryContainer
                  : colorScheme.primaryContainer)
              .withValues(alpha: 0);
      contentColor = null;
    } else {
      // The fill of every connected list, so a run of rows reads the same
      // whether it holds songs, folders, artists or settings.
      cardColor = settingsGroupColor(context);
      contentColor = null;
    }
    // Text without a colour of its own in the leading slot or the subtitle
    // takes the row's supporting colour, so it stays readable on any fill.
    final supportingStyle = TextStyle(
      color: contentColor ?? colorScheme.onSurfaceVariant,
    );
    // Trailing controls sit directly on the fill: their content roles take
    // its content colour, and a filled control inverts against it.
    final trailingTheme = contentColor == null
        ? theme
        : theme.copyWith(
            colorScheme: colorScheme.copyWith(
              primary: contentColor,
              onPrimary: cardColor,
              onSurface: contentColor,
              onSurfaceVariant: contentColor,
            ),
          );

    // The current row's shapes morph on the spatial spring; reduced motion
    // switches them in place. Non-current rows allocate no AnimationController
    // or Ticker while keeping ClipPath in place so ink ripples never remount.
    final shapeMotion = AppMotion.spatial(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    final textDirection = Directionality.of(context);
    Widget morph(
      Widget child, {
      required ShapeBorder from,
      required ShapeBorder to,
      EdgeInsets inset = EdgeInsets.zero,
    }) => _LazyShapeMorph(
      active: current,
      motion: shapeMotion,
      from: from,
      to: to,
      inset: inset,
      textDirection: textDirection,
      child: child,
    );

    final rowLeading = leadingArtwork
        ? morph(
            leading,
            from: RoundedRectangleBorder(
              borderRadius: leadingRadius ?? tokens.borderRadiusThumb,
            ),
            to: const CircleBorder(),
          )
        : leading;

    final titleText = _title(
      title,
      theme.textTheme,
      current: current,
      color: contentColor,
    );

    final check = isSelectionMode
        ? AnimatedSelectionCheckbox(
            selected: isSelected,
            colorScheme: colorScheme,
            size: 24,
          )
        : null;
    final rowEnd = trailing == null || isSelectionMode
        ? null
        : Theme(data: trailingTheme, child: trailing!);

    final card = _RowBox(
      margin: cardMargin,
      color: cardColor,
      radius: borderRadius,
      onTap: onTap,
      onLongPress: onLongPress,
      child: Stack(
        children: [
          if (background != null) Positioned.fill(child: background!),
          // Inside the card, so the swipe's actions join the row's node.
          if (queueSwipe != null)
            const Positioned.fill(child: QueueSwipeSemantics()),
          Container(
            padding: contentPadding,
            child: SelectionShift(
              selecting: isSelectionMode,
              width: 24 + tokens.gapMd,
              check: check,
              trailing: rowEnd,
              child: Row(
                children: [
                  if (check != null) ...[
                    Semantics(
                      checked: isSelected,
                      label: isSelected
                          ? tr('Deselect song')
                          : tr('Select song'),
                      child: check,
                    ),
                    SizedBox(width: tokens.gapMd),
                  ],
                  DefaultTextStyle.merge(
                    style: supportingStyle,
                    child: rowLeading,
                  ),
                  SizedBox(width: tokens.gapMd),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (titleBadges.isEmpty && durationLabel == null)
                          titleText
                        else
                          Row(
                            children: [
                              Flexible(child: titleText),
                              for (final badge in titleBadges) ...[
                                const SizedBox(width: 6),
                                badge,
                              ],
                              if (durationLabel case final label?) ...[
                                SizedBox(width: tokens.gapSm),
                                Text(
                                  label,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: supportingStyle.color,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ],
                            ],
                          ),
                        if (subtitle != null) ...[
                          _subtitleGap,
                          DefaultTextStyle.merge(
                            style: supportingStyle,
                            child: subtitle!,
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (columns case final columns?) ...[
                    SizedBox(width: tokens.gapLg),
                    DefaultTextStyle.merge(
                      style: theme.textTheme.bodyMedium?.merge(supportingStyle),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      child: columns,
                    ),
                  ],
                  if (current) ...[
                    SizedBox(width: tokens.gapSm),
                    NowPlayingIndicator(
                      playing: isPlaying,
                      color: contentColor,
                    ),
                  ],
                  if (rowEnd != null) ...[
                    SizedBox(width: tokens.gapSm),
                    rowEnd,
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
    // The swipe stays in the tree through selection mode, so the row keeps
    // its state when selection starts or ends.
    Widget swipe(Widget row) => queueSwipe == null
        ? row
        : QueueSwipe(
            actions: queueSwipe,
            enabled: !isSelectionMode,
            margin: cardMargin,
            borderRadius: borderRadius,
            child: row,
          );
    // The card keeps its connected-group corners; a clip inside the margin
    // rounds the current row's ends into a pill, ripple included.
    return swipe(
      morph(
        card,
        from: RoundedRectangleBorder(borderRadius: borderRadius),
        to: const StadiumBorder(),
        inset: cardMargin.resolve(textDirection),
      ),
    );
  }
}

/// Gives the current Material row the colour scheme of the playing track's
/// artwork, like the mini player; other rows keep the app scheme. It stays
/// in the tree either way, so the row's shape morph and ripple survive the
/// switch, and it reads the player only while the row is current, so rows
/// outside a [ProviderScope] still build.
class CurrentTrackArtworkTheme extends StatefulWidget {
  const CurrentTrackArtworkTheme({
    super.key,
    required this.current,
    required this.child,
  });

  final bool current;
  final Widget child;

  @override
  State<CurrentTrackArtworkTheme> createState() =>
      _CurrentTrackArtworkThemeState();
}

class _CurrentTrackArtworkThemeState extends State<CurrentTrackArtworkTheme> {
  ProviderSubscription<String?>? _subscription;
  String? _artUri;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _listen();
  }

  @override
  void didUpdateWidget(CurrentTrackArtworkTheme oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.current != widget.current) _listen();
  }

  @override
  void dispose() {
    _subscription?.close();
    super.dispose();
  }

  void _listen() {
    if (!widget.current) {
      _subscription?.close();
      _subscription = null;
      _artUri = null;
      return;
    }
    if (_subscription != null) return;
    _subscription = ProviderScope.containerOf(context, listen: false).listen(
      currentMediaItemProvider.select((item) => item.value?.artUri?.toString()),
      (_, artUri) {
        if (mounted) setState(() => _artUri = artUri);
      },
    );
    _artUri = _subscription!.read();
  }

  @override
  Widget build(BuildContext context) => PlayerArtworkTheme(
    artUri: widget.current ? _artUri : null,
    animates: false,
    child: widget.child,
  );
}

/// Clips to [shape] laid out inside [inset], so a card's outer margin stays
/// outside its silhouette.
class _InsetShapeClipper extends CustomClipper<Path> {
  const _InsetShapeClipper({
    required this.from,
    required this.to,
    required this.progress,
    required this.inset,
    required this.textDirection,
  }) : super(reclip: progress);

  final ShapeBorder from;
  final ShapeBorder to;
  final Animation<double>? progress;
  final EdgeInsets inset;
  final TextDirection textDirection;

  @override
  Path getClip(Size size) {
    final t = progress?.value ?? 1.0;
    final shape = t == 1 ? to : ShapeBorder.lerp(from, to, t)!;
    return shape.getOuterPath(
      inset.deflateRect(Offset.zero & size),
      textDirection: textDirection,
    );
  }

  @override
  bool shouldReclip(_InsetShapeClipper oldClipper) =>
      progress != oldClipper.progress ||
      from != oldClipper.from ||
      to != oldClipper.to ||
      inset != oldClipper.inset ||
      textDirection != oldClipper.textDirection;
}

/// Morphs a row's clip shape between [from] and [to] without creating an
/// [AnimationController] or [Ticker] for non-current rows, while keeping
/// [ClipPath] at a stable tree slot so ink ripples never remount.
class _LazyShapeMorph extends StatefulWidget {
  const _LazyShapeMorph({
    required this.active,
    required this.motion,
    required this.from,
    required this.to,
    required this.inset,
    required this.textDirection,
    required this.child,
  });

  final bool active;
  final AppMotionSpec motion;
  final ShapeBorder from;
  final ShapeBorder to;
  final EdgeInsets inset;
  final TextDirection textDirection;
  final Widget child;

  @override
  State<_LazyShapeMorph> createState() => _LazyShapeMorphState();
}

// Each morph makes a new controller, so this provides more than one ticker.
class _LazyShapeMorphState extends State<_LazyShapeMorph>
    with TickerProviderStateMixin {
  AnimationController? _controller;

  @override
  void didUpdateWidget(_LazyShapeMorph oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.motion.duration == Duration.zero) {
      _disposeController();
      return;
    }
    if (oldWidget.active == widget.active) return;
    final controller = _controller ??= AnimationController(
      vsync: this,
      value: oldWidget.active ? 1 : 0,
    )..addStatusListener(_onStatus);
    controller.animateTo(
      widget.active ? 1 : 0,
      duration: widget.motion.duration,
      curve: widget.motion.curve,
    );
  }

  void _onStatus(AnimationStatus status) {
    // animateTo completes in both directions, even when targeting zero.
    if (status != AnimationStatus.completed) return;
    _disposeController();
    if (mounted) setState(() {});
  }

  void _disposeController() {
    final controller = _controller;
    if (controller == null) return;
    _controller = null;
    controller
      ..removeStatusListener(_onStatus)
      ..dispose();
  }

  @override
  void dispose() {
    _disposeController();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Keep the same ClipPath above the row and its artwork throughout the
    // move. Its clipper follows the spring without rebuilding the children.
    if (_controller == null && !widget.active) {
      return ClipPath(clipBehavior: Clip.none, child: widget.child);
    }
    return ClipPath(
      clipper: _InsetShapeClipper(
        from: widget.from,
        to: widget.to,
        progress: _controller,
        inset: widget.inset,
        textDirection: widget.textDirection,
      ),
      clipBehavior: Clip.antiAlias,
      child: widget.child,
    );
  }
}

/// The box of one row: its fill fades when its colour changes, and it gives
/// under a press, unless the finger is on one of the row's own buttons.
class _RowBox extends StatelessWidget {
  const _RowBox({
    required this.margin,
    required this.color,
    required this.radius,
    required this.onTap,
    required this.onLongPress,
    required this.child,
  });

  final EdgeInsetsGeometry margin;
  final Color color;
  final BorderRadius radius;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final Widget child;

  // The row's ink and controls stay put while the surface fades beneath them.
  Widget _surface(BuildContext context, ValueChanged<bool>? onPress) {
    final state = Theme.of(context).colorScheme.onSurface;
    return _LazyFilledCardSurface(
      color: color,
      borderRadius: radius,
      child: Material(
        type: MaterialType.transparency,
        borderRadius: radius,
        clipBehavior: Clip.antiAlias,
        child: onTap == null && onLongPress == null
            ? child
            : Semantics(
                container: true,
                button: true,
                child: InkWell(
                  onTap: onTap,
                  onLongPress: onLongPress,
                  onHighlightChanged: onPress,
                  borderRadius: radius,
                  splashFactory: InkSparkle.splashFactory,
                  splashColor: state.withValues(alpha: 0.1),
                  highlightColor: Colors.transparent,
                  child: child,
                ),
              ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: margin,
    child: onTap == null && onLongPress == null
        ? _surface(context, null)
        : PhonePressable(
            pressedGive: ExpressivePressable.defaultPressedGive,
            builder: (context, onPress) => onPress == null
                ? _surface(context, null)
                : PressTracker(
                    yieldToInnerControls: true,
                    onHighlightChanged: onPress,
                    child: _surface(context, onPress),
                  ),
          ),
  );
}

/// Lightweight filled surface for list rows: allocates no controller or ticker
/// while resting, and smoothly fades its fill color only when [color] changes.
class _LazyFilledCardSurface extends StatefulWidget {
  const _LazyFilledCardSurface({
    required this.color,
    required this.borderRadius,
    required this.child,
  });

  final Color color;
  final BorderRadius borderRadius;
  final Widget child;

  @override
  State<_LazyFilledCardSurface> createState() => _LazyFilledCardSurfaceState();
}

class _LazyFilledCardSurfaceState extends State<_LazyFilledCardSurface>
    with TickerProviderStateMixin {
  AnimationController? _controller;
  Curve _curve = Curves.linear;
  Color? _fromColor;
  late Color _currentColor;

  @override
  void initState() {
    super.initState();
    _currentColor = widget.color;
  }

  @override
  void didUpdateWidget(_LazyFilledCardSurface oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.color == widget.color) return;
    final motion = AppMotion.effects(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    if (motion.duration == Duration.zero) {
      _disposeController();
      _currentColor = widget.color;
      return;
    }
    _fromColor = _currentColor;
    _curve = motion.curve;
    final controller = _controller ??= AnimationController(vsync: this)
      ..addListener(_onTick)
      ..addStatusListener(_onStatus);
    controller
      ..duration = motion.duration
      ..forward(from: 0);
  }

  void _onTick() {
    final controller = _controller;
    if (controller == null) return;
    final t = _curve.transform(controller.value);
    final next = Color.lerp(_fromColor, widget.color, t) ?? widget.color;
    if (next != _currentColor && mounted) {
      setState(() => _currentColor = next);
    }
  }

  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) {
      _currentColor = widget.color;
      _fromColor = null;
      _disposeController();
      if (mounted) setState(() {});
    }
  }

  void _disposeController() {
    final controller = _controller;
    if (controller == null) return;
    _controller = null;
    controller
      ..removeListener(_onTick)
      ..removeStatusListener(_onStatus)
      ..dispose();
  }

  @override
  void dispose() {
    _disposeController();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: _controller == null ? widget.color : _currentColor,
        borderRadius: widget.borderRadius,
      ),
      child: widget.child,
    );
  }
}
