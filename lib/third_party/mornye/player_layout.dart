// From Mornye (lib/widgets/mornye_player_layout.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder. Changed for NocTune:
// the cover, header, panels and controls are passed in, one cover travels
// between its two places, and the footer moves with the controls.

import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../../core/tr.dart';
import 'growing_player.dart';
import 'lyric_edge_fade.dart';
import 'player_background.dart';
import 'track_swipe.dart';

/// How far the lyrics, the small cover and the header's buttons sit from the
/// screen's edges.
const kPlayerContentInset = 36.0;

/// The header's round touch targets, and its icons beside the small cover.
const _headerButton = 48.0;
const _compactIcon = 28.0;

/// How far below the small cover the queue and the lyrics start.
const _panelGap = 16.0;

/// The upright player. On its front page the cover fills the space above the
/// title and the controls; with the lyrics or the queue open the same cover
/// and title travel to the top as a small header, and the panel comes up
/// underneath.
class MornyePlayerLayout extends StatelessWidget {
  const MornyePlayerLayout({
    super.key,
    required this.page,
    required this.playing,
    this.coverScale = 1,
    required this.fullBleed,
    required this.immersive,
    required this.panelRunsUnder,
    required this.roomBelow,
    required this.cover,
    required this.coverKey,
    required this.coverFlying,
    required this.header,
    required this.panel,
    required this.panelOptions,
    required this.controls,
    required this.volume,
    required this.footer,
    required this.onShowPlayer,
  });

  /// 0 is the player; any other page shows [panel].
  final int page;

  /// Paused, the cover on the front page draws back a little.
  final bool playing;

  /// The cover card's part of its full size.
  final double coverScale;

  /// The background draws the cover over the whole width instead.
  final bool fullBleed;

  /// Only the header and the panel stay on screen.
  final bool immersive;

  /// The panel goes on behind the controls, down to the screen's edge, and
  /// shows there when they fade away.
  final bool panelRunsUnder;

  /// What is left of the screen below this.
  final double roomBelow;
  final Widget cover;
  final GlobalKey coverKey;

  /// Set while a copy of the cover flies to or from the mini-player.
  final ValueListenable<bool> coverFlying;

  /// The title and its buttons, from the player's (0) to the panels' (1).
  final Widget Function(double progress) header;
  final Widget? panel;

  /// Buttons over the panel's lower right corner.
  final Widget? panelOptions;
  final Widget controls;
  final Widget? volume;
  final Widget footer;
  final VoidCallback onShowPlayer;

  /// The paused cover's share of its full size.
  static const _pausedScale = 0.73;

  @override
  Widget build(BuildContext context) {
    final motion = mornyePlayerPanelMotion(context);
    final open = page != 0;
    return LayoutBuilder(
      builder: (context, box) {
        final scale = MediaQuery.textScalerOf(context).scale(17) / 17;
        const coverSize = 72.0;
        final headerHeight = (44 * scale + 4).clamp(coverSize, double.infinity);
        // Spare height goes above the volume row, so the transport stays
        // close under the timeline.
        final volumeGap = 8 + (box.maxHeight - 488).clamp(0.0, 24.0);
        final transportShift = ((volumeGap - 16) / 2).clamp(0.0, 8.0);

        final lower = IgnorePointer(
          ignoring: immersive,
          child: ExcludeSemantics(
            excluding: immersive,
            child: AnimatedOpacity(
              opacity: immersive ? 0 : 1,
              duration: motion.duration,
              curve: motion.curve,
              // A tap between the controls is not one on the line of lyrics
              // hidden behind them.
              child: MetaData(
                behavior: HitTestBehavior.opaque,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    controls,
                    if (volume case final volume?) ...[
                      SizedBox(height: volumeGap - transportShift),
                      volume,
                    ],
                    const SizedBox(height: 4),
                    footer,
                  ],
                ),
              ),
            ),
          ),
        );

        // The stage reaches down behind the controls. What they leave free
        // of it is its least height.
        Widget stage(double progress, double hidden) => LayoutBuilder(
          builder: (context, stage) => Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: open ? headerHeight + 8 : stage.minHeight,
                child: const PlayerTrackSwipeRegion(child: SizedBox.expand()),
              ),
              Positioned.fill(
                top: 8 + headerHeight,
                child: IgnorePointer(
                  ignoring: !open,
                  child: AnimatedSwitcher(
                    duration: motion.duration,
                    switchInCurve: motion.curve,
                    switchOutCurve: motion.leaving,
                    transitionBuilder: (child, animation) => FadeTransition(
                      opacity: animation,
                      child: SlideTransition(
                        position: Tween(
                          begin: const Offset(0, 0.035),
                          end: Offset.zero,
                        ).animate(animation),
                        child: child,
                      ),
                    ),
                    layoutBuilder: (current, previous) => Stack(
                      fit: StackFit.expand,
                      children: [...previous, ?current],
                    ),
                    child: open && panel != null
                        ? KeyedSubtree(
                            key: ValueKey(page),
                            child: panelRunsUnder
                                ? LyricsCover(
                                    covered: stage.maxHeight - stage.minHeight,
                                    shown: hidden,
                                    child: panel!,
                                  )
                                : Padding(
                                    padding: EdgeInsets.only(
                                      bottom: stage.maxHeight - stage.minHeight,
                                    ),
                                    child: _FadedEdges(child: panel!),
                                  ),
                          )
                        : null,
                  ),
                ),
              ),
              TweenAnimationBuilder<double>(
                tween: Tween(end: playing ? 1 : _pausedScale),
                duration: motion.duration,
                curve: motion.curve,
                builder: (context, paused, child) {
                  final side =
                      (stage.maxWidth - 48).clamp(
                        0.0,
                        (stage.minHeight - 8).clamp(0.0, double.infinity),
                      ) *
                      coverScale *
                      paused;
                  return Positioned.fromRect(
                    rect: Rect.lerp(
                      Rect.fromLTWH(
                        (stage.maxWidth - side) / 2,
                        (stage.minHeight - side) / 2,
                        side,
                        side,
                      ),
                      const Rect.fromLTWH(
                        kPlayerContentInset,
                        8,
                        coverSize,
                        coverSize,
                      ),
                      progress,
                    )!,
                    child: child!,
                  );
                },
                child: fullBleed && progress == 0
                    ? const SizedBox.shrink()
                    : KeyedSubtree(
                        key: coverKey,
                        child: _CoverCard(
                          flying: coverFlying,
                          opacity: fullBleed ? progress.clamp(0.0, 1.0) : 1,
                          shadow: 1 - progress.clamp(0.0, 1.0),
                          onTap: open ? onShowPlayer : null,
                          child: cover,
                        ),
                      ),
              ),
            ],
          ),
        );

        final content = TweenAnimationBuilder<double>(
          tween: Tween(end: immersive ? 1 : 0),
          duration: motion.duration,
          curve: motion.curve,
          builder: (context, hidden, lower) => TweenAnimationBuilder<double>(
            tween: Tween(end: open ? 1 : 0),
            duration: motion.duration,
            curve: motion.curve,
            builder: (context, progress, lower) => CustomMultiChildLayout(
              delegate: _PlayerDelegate(
                progress: progress,
                roomBelow: roomBelow,
                headerHeight: headerHeight,
                headerStart: kPlayerContentInset + coverSize + 12,
              ),
              children: [
                LayoutId(id: _Slot.stage, child: stage(progress, hidden)),
                LayoutId(id: _Slot.header, child: header(progress)),
                LayoutId(id: _Slot.lower, child: lower!),
                LayoutId(
                  id: _Slot.options,
                  child: AnimatedSwitcher(
                    duration: motion.duration,
                    switchInCurve: motion.curve,
                    switchOutCurve: motion.leaving,
                    child: panelOptions ?? const SizedBox.shrink(),
                  ),
                ),
              ],
            ),
            child: lower,
          ),
          child: lower,
        );

        // Small screens and large text scroll rather than losing the volume
        // row. The panels scroll by themselves.
        final least = 500 + (scale - 1).clamp(0, 3) * 160.0;
        return box.maxHeight < least
            ? SingleChildScrollView(
                child: SizedBox(height: least, child: content),
              )
            : content;
      },
    );
  }
}

/// The square cover, on its shadow.
class _CoverCard extends StatelessWidget {
  const _CoverCard({
    required this.flying,
    required this.opacity,
    required this.shadow,
    required this.onTap,
    required this.child,
  });

  final ValueListenable<bool> flying;
  final double opacity;
  final double shadow;
  final VoidCallback? onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: flying,
    builder: (context, flying, child) =>
        Opacity(opacity: flying ? 0 : opacity, child: child),
    child: Semantics(
      button: onTap != null,
      label: onTap == null ? null : tr('Back to the player'),
      child: Tooltip(
        message: onTap == null ? '' : tr('Back to the player'),
        excludeFromSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: PlayerTrackSwipeRegion(
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                boxShadow: [BoxShadow.lerp(null, kPlayerCoverShadow, shadow)!],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: child,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// A panel's lines pass under the header and the controls before they are
/// gone, instead of being cut off.
class _FadedEdges extends StatelessWidget {
  const _FadedEdges({required this.child});

  final Widget child;

  static const _top = 20.0;
  static const _bottom = 24.0;

  @override
  Widget build(BuildContext context) => ShaderMask(
    blendMode: BlendMode.dstIn,
    shaderCallback: (bounds) {
      final height = bounds.height.clamp(_top + _bottom, double.infinity);
      return LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: const [
          Color(0x00FFFFFF),
          Colors.white,
          Colors.white,
          Color(0x00FFFFFF),
        ],
        stops: [6 / height, _top / height, 1 - _bottom / height, 1],
      ).createShader(bounds);
    },
    child: Padding(
      padding: const EdgeInsets.only(top: _panelGap),
      child: child,
    ),
  );
}

/// The title and the artist over the header's buttons, at [progress] of the
/// way from the player's size to the smaller one beside the small cover.
/// Drawn crisp at both ends and scaled as a picture in between.
class MornyePlayerHeader extends StatelessWidget {
  const MornyePlayerHeader({
    super.key,
    required this.progress,
    required this.titles,
    required this.buttons,
    this.below,
  });

  final double progress;

  /// A line under the artist at the player's size, gone from the smaller one.
  final Widget? below;

  /// The two lines, in the smaller size when `compact`.
  final Widget Function(bool compact) titles;

  /// The buttons, with icons of the given size.
  final List<Widget> Function(double iconSize) buttons;

  static const lineHeight = 1.2;

  @override
  Widget build(BuildContext context) {
    final moving = progress > 0.001 && progress < 0.999;
    final compact = progress >= 0.999;
    final quality = moving ? FilterQuality.low : null;
    final row = Row(
      children: [
        Expanded(
          child: Transform.scale(
            scale: moving ? (20 - 2 * progress) / 20 : 1,
            alignment: AlignmentDirectional.centerStart.resolve(
              Directionality.of(context),
            ),
            filterQuality: quality,
            child: titles(compact),
          ),
        ),
        for (final button in buttons(compact ? _compactIcon : 24))
          SizedBox.square(
            dimension: _headerButton,
            child: Transform.scale(
              scale: moving ? 1 + (_compactIcon - 24) / 24 * progress : 1,
              filterQuality: quality,
              child: button,
            ),
          ),
      ],
    );
    if (below == null) return row;
    return Column(
      // Centred on the small cover, which is taller than the titles.
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        row,
        if (!compact)
          ClipRect(
            child: Align(
              alignment: AlignmentDirectional.topStart,
              heightFactor: 1 - progress.clamp(0.0, 1.0),
              child: Opacity(
                opacity: (1 - progress * 2.5).clamp(0.0, 1.0),
                child: below,
              ),
            ),
          ),
      ],
    );
  }
}

enum _Slot { stage, header, lower, options }

/// Keeps one live header through the change between the cover and a panel.
/// It is measured at its current width, which leaves room for large text
/// without moving the controls below.
class _PlayerDelegate extends MultiChildLayoutDelegate {
  _PlayerDelegate({
    required this.progress,
    required this.roomBelow,
    required this.headerHeight,
    required this.headerStart,
  });

  final double progress;
  final double roomBelow;
  final double headerHeight;
  final double headerStart;

  @override
  void performLayout(Size size) {
    final lower = layoutChild(
      _Slot.lower,
      BoxConstraints.tightFor(width: size.width),
    );
    final content = (size.height - lower.height).clamp(0.0, size.height);
    positionChild(_Slot.lower, Offset(0, content));

    final start = lerpDouble(28, headerStart, progress)!;
    // Lines the last button's icon up with the timeline, while its touch
    // target reaches further.
    const compactEnd = kPlayerContentInset - (_headerButton - _compactIcon) / 2;
    final end = lerpDouble(28, compactEnd, progress)!;
    final width = (size.width - start - end).clamp(0.0, size.width);
    final header = layoutChild(
      _Slot.header,
      BoxConstraints(
        minWidth: width,
        maxWidth: width,
        minHeight: headerHeight * progress.clamp(0.0, 1.0),
      ),
    );
    positionChild(
      _Slot.header,
      Offset(start, lerpDouble(content - header.height - 8, 8, progress)!),
    );

    // Hiding the controls changes nothing here, so nothing in the panel moves.
    final free = (content - (header.height + 20) * (1 - progress)).clamp(
      0.0,
      content,
    );
    layoutChild(
      _Slot.stage,
      BoxConstraints(
        minWidth: size.width,
        maxWidth: size.width,
        minHeight: free,
        maxHeight: free + lower.height + roomBelow,
      ),
    );
    positionChild(_Slot.stage, Offset.zero);

    final options = layoutChild(_Slot.options, BoxConstraints.loose(size));
    positionChild(
      _Slot.options,
      Offset(
        size.width - options.width - kPlayerContentInset,
        content - options.height - 8,
      ),
    );
  }

  @override
  bool shouldRelayout(_PlayerDelegate old) =>
      progress != old.progress ||
      roomBelow != old.roomBelow ||
      headerHeight != old.headerHeight ||
      headerStart != old.headerStart;
}
