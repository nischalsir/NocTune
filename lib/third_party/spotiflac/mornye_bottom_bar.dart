// Copied from SpotiFLAC-Mobile (https://github.com/zarzet/SpotiFLAC-Mobile),
// Copyright (c) 2026 zarzet, MIT licence. See LICENSE in this folder.
// Changes for NocTune: imports, app-specific hooks, and
// the folded bar's right-hand button is named after the last destination
// rather than always "Search". The fold is NocTune's own: the bar parts in
// the middle and each half draws back into the round button at its side,
// and unfolding fills it back in from the sides. The tabs and the folded
// side buttons also move down ahead of the player as it opens out of the
// mini-player.

import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liquid_glass_easy/liquid_glass_easy.dart';

import '../../app/providers.dart';
import '../../core/theme/app_look.dart';
import '../mornye/material/floating_navigation_bar.dart';
import '../mornye/material/holiday_snow.dart';
import 'runtime_profile_provider.dart';
import 'mornye_theme.dart';
import '../../features/playback/mini_player.dart';
import '../../features/playback/now_playing_route.dart';
import 'mornye_chrome.dart';

/// Deliberate vertical drags minimize the chrome until the page returns to its
/// top. Horizontal rows, programmatic scrolling and bounce must not minimize it.
class MornyeChromeController extends ValueNotifier<bool> {
  MornyeChromeController() : super(false);

  double _distance = 0;

  void expand() {
    _distance = 0;
    value = false;
  }

  bool handleScroll(ScrollNotification notification) {
    // Library's active list sits inside a PageView and NestedScrollView. Its
    // drag notifications have a greater depth than the outer header's scroll.
    if (notification.metrics.axis != Axis.vertical) {
      return false;
    }
    if (notification is ScrollStartNotification ||
        notification is ScrollEndNotification) {
      _distance = 0;
    }
    if (notification is! ScrollUpdateNotification) return false;
    final metrics = notification.metrics;
    if (metrics.pixels <= metrics.minScrollExtent + 12) {
      // The Library list can reach its start while its outer header is still
      // collapsed. Restore the tabs only when both scroll positions return.
      final outer = notification.context
          ?.findAncestorStateOfType<NestedScrollViewState>()
          ?.outerController;
      if (outer != null &&
          outer.positions.any((p) => p.pixels > p.minScrollExtent + 12)) {
        return false;
      }
      expand();
      return false;
    }
    if (metrics.outOfRange || notification.dragDetails == null) return false;
    final delta = notification.scrollDelta ?? 0;
    if (delta == 0) return false;
    if (_distance.sign != delta.sign) _distance = 0;
    _distance += delta;
    if (_distance >= 28) {
      value = true;
      _distance = 0;
    }
    return false;
  }
}

/// A single mini-player survives the transition, preserving its artwork Hero,
/// playback controls and swipe-to-dismiss state as the tabs fold away.
class MornyeBottomBar extends ConsumerStatefulWidget {
  const MornyeBottomBar({
    super.key,
    required this.collapsed,
    required this.destinations,
    required this.selectedIndex,
    required this.onSelected,
    required this.onHome,
    required this.onSearch,
    required this.blurEnabled,
  });

  final bool collapsed;
  final List<NavigationDestination> destinations;
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final VoidCallback onHome;
  final VoidCallback onSearch;
  final bool blurEnabled;

  @override
  ConsumerState<MornyeBottomBar> createState() => _MornyeBottomBarState();
}

class _MornyeBottomBarState extends ConsumerState<MornyeBottomBar>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 520),
    value: widget.collapsed ? 1 : 0,
  );
  late final _collapse = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeInOutCubic,
  );
  // NocTune: labels are gone before the bar has parted far, and return once
  // it has closed again.
  late final _tabOpacity = CurvedAnimation(
    parent: ReverseAnimation(_controller),
    curve: const Interval(0.6, 1, curve: Curves.easeOut),
  );

  void _updateCollapse() {
    final target = widget.collapsed ? 1.0 : 0.0;
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = target;
    } else {
      _controller.animateTo(target);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _updateCollapse();
  }

  @override
  void didUpdateWidget(MornyeBottomBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.collapsed != widget.collapsed) _updateCollapse();
  }

  @override
  void dispose() {
    _collapse.dispose();
    _tabOpacity.dispose();
    _controller.dispose();
    super.dispose();
  }

  /// NocTune: the Material look's bar and mini-player, which don't fold.
  Widget _materialBar() => BackdropGroup(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      // Bottom-up, so the mini-player is painted over the tabs it opens from.
      verticalDirection: VerticalDirection.up,
      children: [
        _PushedByPlayer(
          // Holiday snow settles on it while no mini-player covers it.
          child: SnowLedge(
            radius: FloatingNavigationBar.height / 2,
            child: FloatingNavigationBar(
              destinations: widget.destinations,
              selectedIndex: widget.selectedIndex,
              onDestinationSelected: (index) =>
                  index == widget.destinations.length - 1
                  ? widget.onSearch()
                  : widget.onSelected(index),
              blur: widget.blurEnabled,
            ),
          ),
        ),
        const MiniPlayer(),
        const SizedBox(height: 8),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    if (context.isMaterialLook) return _materialBar();
    final collapsed = widget.collapsed;
    final destinations = widget.destinations;
    final selectedIndex = widget.selectedIndex;
    final onSelected = widget.onSelected;
    final onHome = widget.onHome;
    final onSearch = widget.onSearch;
    final blurEnabled = widget.blurEnabled;
    final hasPlayer = ref.watch(
      currentMediaItemProvider.select((item) => item.value != null),
    );
    final liquidGlass =
        ref.watch(mornyeLiquidGlassProvider) &&
        !ref.watch(
          mornyeGlassContrastBlockedProvider(
            MediaQuery.highContrastOf(context),
          ),
        );
    final refracts = ref.watch(mornyeFullLiquidGlassProvider);
    // Animated glass tabs already reserve 8px above their visible capsule.
    final glassTabs = MornyeTabBar.usesLiquidGlass(
      context,
      blurEnabled: blurEnabled,
      liquidGlass: liquidGlass,
    );
    final tabGap = glassTabs ? 0.0 : 8.0;
    // These contents do not depend on animation progress. Retain their widget
    // instances so folding only updates geometry and foreground opacity. A
    // backdrop inside a fading layer loses access to the page behind the bar.
    // NocTune: these take over from the two halves of the bar once it has
    // fully folded, so they are shown at full size and only then.
    Widget sideSurface() => RepaintBoundary(
      child: MornyeGlass.navigation(
        blurEnabled: blurEnabled,
        strongTint: true,
        tintOpacity: MornyeTheme.navigationOpacity(context),
        radius: 26,
        refracts: refracts,
        child: const SizedBox.expand(),
      ),
    );
    final leadingSurface = sideSurface();
    final searchSurface = sideSurface();
    final searchSelected = selectedIndex == destinations.length - 1;
    final leadingIndex = searchSelected ? 0 : selectedIndex;
    final scheme = Theme.of(context).colorScheme;
    final inactiveIconColor = scheme.onSurface;
    final player = MiniPlayer(compact: collapsed, bottomPadding: 0);
    Widget tabs({required bool hideMovingIcons}) => TickerMode(
      enabled: !collapsed,
      child: RepaintBoundary(
        child: MornyeTabBar(
          destinations: destinations,
          selectedIndex: selectedIndex,
          onSelected: (index) =>
              index == destinations.length - 1 ? onSearch() : onSelected(index),
          blurEnabled: blurEnabled,
          liquidGlass: liquidGlass,
          refracts: refracts,
          contentOpacity: _tabOpacity,
          hiddenIconIndices: hideMovingIcons
              ? {leadingIndex, destinations.length - 1}
              : const {},
        ),
      ),
    );
    // At rest the glass bar must paint its own active icon: its selected layer
    // follows a dragged pill before the destination is committed. Hand them
    // to the moving overlays only while folding, at the same coordinates.
    final fullTabs = tabs(hideMovingIcons: false);
    final foldingTabs = tabs(hideMovingIcons: true);
    return LayoutBuilder(
      builder: (context, constraints) {
        // Match the tab's actual label height, including accessibility scaling.
        // Both icons stay mounted above the fading capsule for the whole trip.
        final labelStyle = Theme.of(context).textTheme.labelSmall!.copyWith(
          fontSize: glassTabs ? 11 : null,
          fontWeight: FontWeight.w600,
        );
        final labelPainter = TextPainter(
          text: TextSpan(text: destinations.first.label, style: labelStyle),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
          maxLines: 1,
        )..layout();
        final labelHeight = labelPainter.height;
        labelPainter.dispose();
        final fullIconBottom = glassTabs
            ? 8 + math.max(64, 37 + labelHeight) / 2 + (labelHeight + 2) / 2
            : math.max(64.0, 49 + labelHeight) - 23.5;
        final tabInset = glassTabs ? 6.0 : 5.0;
        double fullIconStart(int index) =>
            tabInset +
            (constraints.maxWidth - tabInset * 2) /
                destinations.length *
                (index + 0.5);
        return AnimatedBuilder(
          animation: _collapse,
          builder: (context, _) {
            final amount = _collapse.value;
            Widget movingIcon({
              required bool leading,
              required Widget surface,
            }) {
              final index = leading ? leadingIndex : destinations.length - 1;
              final origin = fullIconStart(index);
              final offset =
                  ((leading ? origin : constraints.maxWidth - origin) - 26) *
                  (1 - amount);
              const size = 52.0;
              return PositionedDirectional(
                start: leading ? offset : null,
                end: leading ? null : offset,
                bottom: fullIconBottom * (1 - amount) + 34 * amount - 26,
                width: size,
                height: size,
                child: _PushedByPlayer(
                  child: IgnorePointer(
                    ignoring: amount < 0.5,
                    child: ExcludeSemantics(
                      excluding: amount < 0.5,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          Positioned.fill(
                            child: Offstage(
                              offstage: amount < 1,
                              child: surface,
                            ),
                          ),
                          Material(
                            color: Colors.transparent,
                            child: IconButton(
                              key: ValueKey(
                                leading
                                    ? 'mornye-compact-leading'
                                    : 'mornye-compact-search',
                              ),
                              tooltip: leading
                                  ? destinations[leadingIndex].label
                                  : destinations.last.label,
                              iconSize: 25,
                              constraints: BoxConstraints.tightFor(
                                width: size,
                                height: size,
                              ),
                              color: index == selectedIndex
                                  ? scheme.primary
                                  : inactiveIconColor,
                              icon: Opacity(
                                opacity: amount == 0 ? 0 : 1,
                                child: destinations[index].icon,
                              ),
                              onPressed: leading
                                  ? leadingIndex == 0
                                        ? onHome
                                        : () => onSelected(leadingIndex)
                                  : onSearch,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            }

            return Stack(
              clipBehavior: Clip.none,
              children: [
                // The player and tab surfaces share a backdrop. The side
                // capsules stay outside this group.
                LiquidGlassBatch(
                  child: BackdropGroup(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      // NocTune: laid out bottom-up, so the mini-player is
                      // painted over the tabs it comes down onto.
                      verticalDirection: VerticalDirection.up,
                      children: [
                        Offstage(
                          // Retain tab state, but drop its backdrop layers only
                          // after the last visible frame of the fold.
                          offstage: amount == 1,
                          // NocTune: the row gives up its height so the
                          // mini-player can come down, and the bar parts in
                          // the middle: each half draws back to its side
                          // until it is the round button left there.
                          child: _PushedByPlayer(
                            child: Align(
                              alignment: Alignment.bottomCenter,
                              heightFactor: 1 - amount,
                              child: IgnorePointer(
                                ignoring: amount > 0.5,
                                child: ExcludeSemantics(
                                  excluding: amount > 0.5,
                                  child: ClipPath(
                                    clipBehavior: amount == 0
                                        ? Clip.none
                                        : Clip.antiAlias,
                                    // On the same clock as the mini-player
                                    // above: the halves have parted exactly
                                    // when it lands, and have met again
                                    // exactly when it is back up.
                                    clipper: _FoldClipper(
                                      progress: amount,
                                      inset: glassTabs ? 8 : 0,
                                    ),
                                    child: amount == 0 ? fullTabs : foldingTabs,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        if (hasPlayer || amount > 0)
                          Align(
                            alignment: Alignment.bottomCenter,
                            // With no track, introducing the row at full height would
                            // make the bar jump taller on the first animation frame.
                            heightFactor: hasPlayer ? 1 : amount,
                            child: Padding(
                              padding: EdgeInsets.only(
                                bottom: hasPlayer
                                    ? tabGap + (8 - tabGap) * amount
                                    : 8,
                              ),
                              child: Row(
                                children: [
                                  SizedBox(
                                    width: 60 * amount,
                                    height: hasPlayer
                                        ? kMiniPlayerHeight + 4 * amount
                                        : 52,
                                  ),
                                  Expanded(child: player),
                                  SizedBox(
                                    width: 60 * amount,
                                    height: hasPlayer
                                        ? kMiniPlayerHeight + 4 * amount
                                        : 52,
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                movingIcon(leading: true, surface: leadingSurface),
                movingIcon(leading: false, surface: searchSurface),
              ],
            );
          },
        );
      },
    );
  }
}

/// NocTune: moves its child down by as far as the opening player has pushed
/// the bar.
class _PushedByPlayer extends StatelessWidget {
  const _PushedByPlayer({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<double>(
    valueListenable: playerBarPush,
    builder: (context, push, child) =>
        Transform.translate(offset: Offset(0, push), child: child),
    child: child,
  );
}

/// NocTune: the shape the tab bar is cut to while it folds. At 0 it is the
/// whole bar, as two halves meeting squarely in the middle; at 1 each half
/// has drawn back into the round button that stays at its side.
class _FoldClipper extends CustomClipper<Path> {
  const _FoldClipper({required this.progress, required this.inset});

  final double progress;

  /// The gap above and below the bar's capsule inside its row.
  final double inset;

  @override
  Path getClip(Size size) {
    final top = lerpDouble(inset, size.height - 60, progress)!;
    final bottom = lerpDouble(size.height - inset, size.height - 8, progress)!;
    final width = lerpDouble(size.width / 2, 52, progress)!;
    final outer = Radius.circular(lerpDouble(32, 26, progress)!);
    // Square where the halves still touch, round as soon as they part.
    final inner = Radius.circular(26 * (progress * 4).clamp(0.0, 1.0));
    return Path()
      ..addRRect(
        RRect.fromLTRBAndCorners(
          0,
          top,
          width,
          bottom,
          topLeft: outer,
          bottomLeft: outer,
          topRight: inner,
          bottomRight: inner,
        ),
      )
      ..addRRect(
        RRect.fromLTRBAndCorners(
          size.width - width,
          top,
          size.width,
          bottom,
          topLeft: inner,
          bottomLeft: inner,
          topRight: outer,
          bottomRight: outer,
        ),
      );
  }

  @override
  bool shouldReclip(_FoldClipper old) =>
      old.progress != progress || old.inset != inset;
}
