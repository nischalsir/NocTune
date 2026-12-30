// From Mornye (lib/widgets/app_sliver_header.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder's parent. Changed for NocTune:
// its own names and imports.

import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'app_icon_button.dart';
import 'bar_back_button.dart';
import 'mark_title_latch.dart';
import 'material_layer.dart';
import 'sliver_layout_info_builder.dart';
import 'top_bar_frost.dart';

/// The fade a Mornye phone tab root lays over the status bar's band.
const statusBarFadeKey = ValueKey('app-sliver-header-status-bar-fade');

/// The collapsing header used by every top-level tab and every settings-style
/// sub-page.
///
/// Expanded titles use [AppTokens.headerExpandedTitleSize], except on a
/// Material phone, which sets them at 34/40.
class AppSliverHeader extends StatelessWidget {
  /// Root of a navigation tab: no back button, and the title stays aligned with
  /// the content margin at every collapse ratio.
  const AppSliverHeader.tabRoot({
    super.key,
    required this.title,
    this.actions,
    this.titleTrailing,
    this.titleTrailingWidth,
    this.markTitle,
    this.headingEnd,
    this.headingEndFills = false,
    this.headingNote,
    this.arrival = kAlwaysCompleteAnimation,
    this.opacity = kAlwaysCompleteAnimation,
    this.ground = kAlwaysCompleteAnimation,
  }) : leading = null,
       onBack = null,
       _showLeading = false;

  /// A pushed page: shows [leading] (a back button by default) and slides the
  /// title clear of it as the header collapses.
  const AppSliverHeader.page({
    super.key,
    required this.title,
    this.actions,
    this.leading,
    this.onBack,
    this.headingEnd,
    this.headingEndFills = false,
    this.headingNote,
    this.opacity = kAlwaysCompleteAnimation,
    this.ground = kAlwaysCompleteAnimation,
  }) : titleTrailing = null,
       titleTrailingWidth = null,
       markTitle = null,
       arrival = kAlwaysCompleteAnimation,
       _showLeading = true;

  final String title;
  final List<Widget>? actions;

  /// One button on the title's line at its trailing end, such as Home's
  /// account avatar, as beside iOS large titles. It follows the title as the
  /// header collapses and ends centered in the bar; [actions] stay in the top
  /// row. It must fit a [_titleTrailingExtent] square, or a slot of
  /// [titleTrailingWidth] at that height, where it sits at the trailing end.
  final Widget? titleTrailing;

  /// Widens the [titleTrailing] slot for a group of controls; the title
  /// ellipsizes before it.
  final double? titleTrailingWidth;

  /// Overrides the default back button. Only used by the page variant.
  final Widget? leading;

  /// What the default back button does, in place of popping the page.
  final VoidCallback? onBack;

  /// A Material phone's Home: the app's mark starts the top row, with
  /// [titleTrailing] at its end, and turns into this word in the bar once
  /// the page is scrolled; [title] is a large line under the row that
  /// leaves with the page. Other layouts show [title] as usual.
  final String? markTitle;

  /// A refreshed Material page's controls at the end of the large title's
  /// line. They leave with it, unlike [titleTrailing].
  final Widget? headingEnd;

  /// Gives [headingEnd] the whole line after the title, not just its end.
  final bool headingEndFills;

  /// A few quiet words right after a refreshed Material page's large title,
  /// on its baseline, such as how much the page holds. They leave with it.
  /// Not shown when [headingEndFills].
  final Widget? headingNote;

  /// How far a refreshed Material tab's large line, with its controls, has
  /// risen into its place.
  final Animation<double> arrival;

  /// How visible the title and the controls are while they leave with the
  /// page. A refreshed bar's frost stays outside this fade: in a faded layer
  /// it could not see the page, which would show sharp under the bar.
  final Animation<double> opacity;

  /// How solid the page's color is behind a refreshed Material page's large
  /// title. Content that moves up over that room would be cut along its edge.
  final Animation<double> ground;

  final bool _showLeading;

  /// Content margin the expanded title aligns to.
  static const double _contentMargin = 24;

  /// Square slot for [titleTrailing]: a 44pt avatar in a 56pt touch target.
  static const double _titleTrailingExtent = 56;

  /// The tallest [headingEnd]: a finger needs the whole target.
  static double get _headingEndExtent => isDesktopPlatform ? 40 : 48;

  /// [titleTrailing]'s size beside [markTitle]'s word.
  static const double _trailingLatchedScale = 0.9;

  /// Under this height a window gives the large title less headroom.
  static const double _lowWindowHeight = 720;

  /// The Material phone's expanded page title: 34/40, bold and tight.
  static const double _materialTitleSize = 34;
  static const double _materialTitleLineHeight = 40;
  static const double _materialTitleTracking = -0.8;

  static final _titleExtentCache = <Object, Size>{};

  /// Size of the title on one unbroken line. The title inherits the style
  /// [FlexibleSpaceBar] gives it under Material 3.
  static Size _titleExtent(BuildContext context, String text, TextStyle style) {
    final resolvedStyle = Theme.of(context).textTheme.titleLarge!.merge(style);
    final direction = Directionality.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    final locale = Localizations.maybeLocaleOf(context);
    final key = (text, resolvedStyle, direction, scaler, locale);
    final cached = _titleExtentCache[key];
    if (cached != null) return cached;
    final painter = TextPainter(
      text: TextSpan(text: text, style: resolvedStyle),
      textDirection: direction,
      textScaler: scaler,
      locale: locale,
      maxLines: 1,
    )..layout();
    final extent = painter.size;
    painter.dispose();
    if (_titleExtentCache.length >= 32) {
      _titleExtentCache.remove(_titleExtentCache.keys.first);
    }
    _titleExtentCache[key] = extent;
    return extent;
  }

  @override
  Widget build(BuildContext context) {
    final leading = this.leading;
    final top = MediaQuery.paddingOf(context).top;
    return _latchHeader(
      context,
      maxHeight: context.tokens.headerExpandedHeight + math.min(top, 24),
      titleStyle: Theme.of(context).textTheme.titleLarge!.merge(
        TextStyle(
          fontSize: _materialTitleSize,
          height: _materialTitleLineHeight / _materialTitleSize,
          fontWeight: FontWeight.bold,
          letterSpacing: _materialTitleTracking,
          color: Theme.of(context).colorScheme.onSurface,
        ),
      ),
      contentMargin: _contentMargin,
      edgeInset: detailHeaderEdgeInset(context),
      trailingInset: detailHeaderEdgeInset(context),
      leading: !_showLeading
          ? null
          : _fading(
              leading == null
                  ? BarBackButton(
                      onPressed: onBack ?? () => Navigator.maybePop(context),
                      leavesPage: onBack == null,
                    )
                  : Padding(
                      padding: EdgeInsetsDirectional.only(
                        start: detailHeaderEdgeInset(context),
                      ),
                      child: barLeadingCircle(
                        AppIconButtonTone(
                          style: barControlStyle(Theme.of(context).colorScheme),
                          child: leading,
                        ),
                      ),
                    ),
            ),
    );
  }

  Widget _fading(Widget child) => opacity == kAlwaysCompleteAnimation
      ? child
      : FadeTransition(opacity: opacity, child: child);

  /// Out of reach, and unsaid, until it starts to come in.
  Widget _rising(Widget child) => arrival == kAlwaysCompleteAnimation
      ? child
      : AnimatedBuilder(
          animation: arrival,
          child: child,
          builder: (context, child) {
            final hidden = arrival.value <= 0;
            return ExcludeFocus(
              excluding: hidden,
              child: IgnorePointer(
                ignoring: hidden,
                child: ExcludeSemantics(
                  excluding: hidden,
                  child: Opacity(
                    opacity: arrival.value.clamp(0.0, 1.0),
                    child: Transform.translate(
                      offset: Offset(0, 14 * (1 - arrival.value)),
                      child: child,
                    ),
                  ),
                ),
              ),
            );
          },
        );

  /// A Material phone's header: the large [title] leaves with the page,
  /// under the pinned row, and once its middle has passed under the row the
  /// row's word comes into focus on the latch's spring. With a [markTitle]
  /// the app's mark holds that place at rest and turns into that word.
  /// [titleTrailing] ends the row, after [actions].
  Widget _latchHeader(
    BuildContext context, {
    required double maxHeight,
    required TextStyle titleStyle,
    required double contentMargin,
    required double edgeInset,
    required double trailingInset,
    required Widget? leading,
  }) {
    final tokens = context.tokens;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final band = MediaQuery.paddingOf(context).top;
    final markTitle = this.markTitle;
    final wordStyle = theme.textTheme.titleLarge!.merge(
      TextStyle(
        fontSize: tokens.headerCollapsedTitleSize,
        fontWeight: FontWeight.bold,
        color: colorScheme.onSurface,
      ),
    );
    final trailing = titleTrailing;
    final trailingWidth = titleTrailingWidth ?? _titleTrailingExtent;
    // A shrunk long line keeps the same line height.
    final line = _titleExtent(context, title, titleStyle);
    final lineHeight = line.height;
    // The controls center on the line, which keeps its place.
    final headingEnd = this.headingEnd;
    final headingRow = headingEnd == null
        ? lineHeight
        : math.max(lineHeight, _headingEndExtent);
    // A tab root in a short portrait window, as a small phone or a large
    // Interface size makes, sets its large line right under the row.
    final size = MediaQuery.sizeOf(context);
    final low =
        leading == null &&
        !isDesktopPlatform &&
        size.height >= size.width &&
        size.height < _lowWindowHeight;
    // At rest the large line paints whole below the row, also where a short
    // landscape, computer or scaled header would tuck it under. The window
    // buttons, taller than the row at a small Interface size, also need the
    // line's controls whole below them.
    final underRow = kToolbarHeight + tokens.gapLg + lineHeight;
    final expandedHeight = low ? underRow : math.max(maxHeight, underRow);
    // Scrolled this far, the large line's middle is under the row.
    final latchAt =
        expandedHeight - kToolbarHeight - tokens.gapLg - lineHeight / 2;
    // The line fits the width of its slot. Only its opacity depends on the
    // changing height of the bar, including when the word takes over.
    final bar = band + kToolbarHeight;
    final titleSize = titleStyle.fontSize!;
    final heading = LayoutBuilder(
      builder: (context, constraints) {
        // A long line shrinks toward the bar's size before it ellipsizes.
        final room = constraints.maxWidth;
        final fontSize = line.width > room
            ? math.max(
                tokens.headerCollapsedTitleSize,
                (titleSize * room / line.width).floorToDouble(),
              )
            : titleSize;
        return Text(
          title,
          style: fontSize == titleSize
              ? titleStyle
              : titleStyle.copyWith(
                  fontSize: fontSize,
                  height: switch (titleStyle.height) {
                    null => null,
                    final height => height * titleSize / fontSize,
                  },
                ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        );
      },
    );

    final fadingHeading = Semantics(
      header: true,
      namesRoute: switch (theme.platform) {
        TargetPlatform.iOS || TargetPlatform.macOS => false,
        _ => true,
      },
      child: _FadesUnderRow(
        row: bar,
        line: lineHeight,
        below: tokens.gapLg,
        child: heading,
      ),
    );

    Widget fadingHeadingEnd(BuildContext context) {
      final opacity = _FadesUnderRow.opacityOf(
        context,
        row: bar,
        line: lineHeight,
        below: tokens.gapLg,
      );
      return ExcludeFocus(
        excluding: opacity == 0,
        child: IgnorePointer(
          ignoring: opacity == 0,
          child: Opacity(opacity: opacity, child: headingEnd),
        ),
      );
    }

    final note = headingNote;
    final notedHeading = note == null
        ? fadingHeading
        : Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Flexible(child: fadingHeading),
              SizedBox(width: tokens.gapMd),
              _FadesUnderRow(
                row: bar,
                line: lineHeight,
                below: tokens.gapLg,
                child: note,
              ),
            ],
          );

    final flexibleSpace = FrostedBarSpace(
      lead: tokens.gapLg + lineHeight,
      page: opacity,
      child: _fading(
        Stack(
          children: [
            Positioned(
              top: bar,
              left: 0,
              right: 0,
              bottom: 0,
              child: ground == kAlwaysCompleteAnimation
                  ? ColoredBox(color: colorScheme.surface)
                  : FadeTransition(
                      opacity: ground,
                      child: ColoredBox(color: colorScheme.surface),
                    ),
            ),
            PositionedDirectional(
              start: contentMargin,
              end: headingEnd == null ? tokens.gapLg : _contentMargin,
              bottom: tokens.gapLg - (headingRow - lineHeight) / 2,
              height: headingEnd == null ? null : headingRow,
              child: _rising(
                Row(
                  children: [
                    if (headingEndFills)
                      fadingHeading
                    else
                      Expanded(
                        child: Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: notedHeading,
                        ),
                      ),
                    if (headingEnd != null) ...[
                      SizedBox(width: tokens.gapXl),
                      if (headingEndFills)
                        Expanded(child: Builder(builder: fadingHeadingEnd))
                      else
                        Builder(builder: fadingHeadingEnd),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
    final barEnd = trailing == null ? edgeInset : trailingInset;
    final header = SliverLayoutInfoBuilder<bool>(
      select: (constraints) =>
          constraints.scrollOffset > 0 && constraints.scrollOffset >= latchAt,
      builder: (context, latched) => MarkTitleLatch(
        latched: latched,
        builder: (context, progress) => SliverAppBar(
          expandedHeight: expandedHeight,
          collapsedHeight: kToolbarHeight,
          pinned: true,
          backgroundColor: Colors.transparent,
          surfaceTintColor: Colors.transparent,
          scrolledUnderElevation: 0,
          automaticallyImplyLeading: false,
          // The large line is the page's one heading.
          excludeHeaderSemantics: true,
          leadingWidth: leading == null ? null : kToolbarHeight + edgeInset,
          leading: leading,
          centerTitle: false,
          titleSpacing: leading == null ? contentMargin : 0,
          title: _fading(
            ExcludeSemantics(
              child: _WordWhileLatching(
                progress: progress,
                // A wide window's rail or sidebar already carries the app;
                // there the word arrives alone.
                mark: markTitle != null && materialPhoneLayout(context),
                word: Text(
                  markTitle ?? title,
                  style: wordStyle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ),
          actionsPadding: EdgeInsetsDirectional.only(end: barEnd),
          actions: [
            ...?barActions(context, actions)?.map(_fading),
            if (trailing != null)
              // A picture gives way slightly to the word.
              _fading(
                ScaleTransition(
                  scale: progress.drive(
                    Tween(begin: 1.0, end: _trailingLatchedScale),
                  ),
                  child: SizedBox(
                    width: trailingWidth,
                    height: _titleTrailingExtent,
                    child: Align(
                      alignment: titleTrailingWidth == null
                          ? Alignment.center
                          : AlignmentDirectional.centerEnd,
                      child: RepaintBoundary(child: trailing),
                    ),
                  ),
                ),
              ),
          ],
          flexibleSpace: flexibleSpace,
        ),
      ),
    );
    return header;
  }
}

/// Fades a header's large title out as it passes under the pinned [row].
class _FadesUnderRow extends StatelessWidget {
  const _FadesUnderRow({
    required this.row,
    required this.line,
    required this.below,
    required this.child,
  });

  final double row;

  /// The title's line height, and the space under it in the header.
  final double line;
  final double below;
  final Widget child;

  static double opacityOf(
    BuildContext context, {
    required double row,
    required double line,
    required double below,
  }) {
    final settings = context
        .dependOnInheritedWidgetOfExactType<FlexibleSpaceBarSettings>()!;
    // Whole at rest, also where it starts within the row.
    final under = math.min(
      row - (settings.currentExtent - below - line),
      settings.maxExtent - settings.currentExtent,
    );
    return (1 - (under / line - 0.25) / 0.65).clamp(0.0, 1.0);
  }

  @override
  Widget build(BuildContext context) => Opacity(
    opacity: opacityOf(context, row: row, line: line, below: below),
    // Still the page's heading for a screen reader.
    alwaysIncludeSemantics: true,
    child: child,
  );
}

/// The bar's [MarkTitle]. Without the mark nothing is painted at rest, so the
/// word leaves the tree there and the large line is the page's one title.
class _WordWhileLatching extends StatefulWidget {
  const _WordWhileLatching({
    required this.progress,
    required this.mark,
    required this.word,
  });

  final Animation<double> progress;
  final bool mark;
  final Text word;

  @override
  State<_WordWhileLatching> createState() => _WordWhileLatchingState();
}

class _WordWhileLatchingState extends State<_WordWhileLatching> {
  late bool _moved = widget.progress.value > 0;

  @override
  void initState() {
    super.initState();
    widget.progress.addListener(_follow);
  }

  @override
  void didUpdateWidget(_WordWhileLatching oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (identical(widget.progress, oldWidget.progress)) return;
    oldWidget.progress.removeListener(_follow);
    widget.progress.addListener(_follow);
    _moved = widget.progress.value > 0;
  }

  @override
  void dispose() {
    widget.progress.removeListener(_follow);
    super.dispose();
  }

  void _follow() {
    final moved = widget.progress.value > 0;
    if (moved != _moved) setState(() => _moved = moved);
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.mark && !_moved) return const SizedBox.shrink();
    return MarkTitle(
      progress: widget.progress,
      mark: widget.mark,
      child: widget.word,
    );
  }
}
