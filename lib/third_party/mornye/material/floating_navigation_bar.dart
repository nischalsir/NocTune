// From Mornye (lib/widgets/expressive_navigation_bar.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder. Changed for NocTune:
// only the phone's floating bar and its surface, which stand on NocTune's own
// page, and the opening of a turned tablet is left out.

import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';

import 'material_press.dart';
import 'navigation_pill.dart';

/// The fill of the phone's floating chrome: `surfaceContainerHigh`, frosted
/// over a blur of the page, opaque without the blur.
class FloatingChromeSurface extends StatelessWidget {
  const FloatingChromeSurface({
    super.key,
    required this.borderRadius,
    required this.blur,
    required this.child,
  });

  final BorderRadius borderRadius;
  final bool blur;
  final Widget child;

  /// How much of the fill covers the blurred page: the page's colours still
  /// come through the shapes.
  static const double frostedOpacity = 0.56;

  /// The blur of the page behind the fill.
  static const double blurSigma = 24;

  static final _filter = ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma);

  @override
  Widget build(BuildContext context) {
    final fill = Theme.of(context).colorScheme.surfaceContainerHigh;
    final content = ColoredBox(
      color: blur ? fill.withValues(alpha: frostedOpacity) : fill,
      child: child,
    );
    return ClipRRect(
      borderRadius: borderRadius,
      child: blur
          ? BackdropFilter.grouped(filter: _filter, child: content)
          : content,
    );
  }
}

/// The chosen destination's pill and its content, for the bar, the tablet
/// rail and the computer sidebar; light takes the dim fixed secondary.
({Color fill, Color content}) navigationPillColors(ColorScheme scheme) =>
    scheme.brightness == Brightness.light
    ? (fill: scheme.secondaryFixedDim, content: scheme.onSecondaryFixed)
    : (fill: scheme.secondaryContainer, content: scheme.onSecondaryContainer);

/// The phone's floating navigation bar: a stadium whose selected
/// destination sits in the [navigationPillColors] pill with its filled icon
/// and label. The others show their icon only; each keeps a tooltip and a
/// semantics label.
class FloatingNavigationBar extends StatefulWidget {
  const FloatingNavigationBar({
    super.key,
    required this.destinations,
    required this.selectedIndex,
    required this.onDestinationSelected,
    required this.blur,
  });

  static const double height = 64;

  static const _inset = 8.0;
  static const _iconSize = 24.0;
  static const _labelGap = 8.0;
  static const _pillPadding = 16.0;

  final List<NavigationDestination> destinations;
  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;
  final bool blur;

  static TextStyle _labelStyle(BuildContext context) =>
      Theme.of(context).textTheme.labelLarge!
          .copyWith(fontWeight: FontWeight.w600);

  @override
  State<FloatingNavigationBar> createState() => _FloatingNavigationBarState();
}

class _FloatingNavigationBarState extends State<FloatingNavigationBar>
    with SingleTickerProviderStateMixin {
  static const _inset = FloatingNavigationBar._inset;
  static const _pillHeight = 48.0;
  static const _iconSize = FloatingNavigationBar._iconSize;
  static const _labelGap = FloatingNavigationBar._labelGap;
  static const _pillPadding = FloatingNavigationBar._pillPadding;
  static const _minSlot = 48.0;

  /// Its edges are fractions of the row.
  late final _pill = NavigationPillMotion(
    this,
    count: widget.destinations.length,
    selected: widget.selectedIndex,
  );

  // Label widths are measured once per text, style and scale.
  List<String> _measuredLabels = const [];
  TextStyle? _measuredStyle;
  TextScaler? _measuredScaler;
  TextDirection? _measuredDirection;
  List<double> _labelWidths = const [];
  List<_FloatingDestination> _buttons = const [];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) _pill.settle();
  }

  @override
  void didUpdateWidget(FloatingNavigationBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.destinations.length != widget.destinations.length) {
      _pill.reset(
        count: widget.destinations.length,
        selected: widget.selectedIndex,
      );
    } else if (oldWidget.selectedIndex != widget.selectedIndex) {
      _pill.move(
        context,
        previous: oldWidget.selectedIndex,
        selected: widget.selectedIndex,
      );
    }
  }

  @override
  void dispose() {
    _pill.dispose();
    super.dispose();
  }

  List<double> _measure(BuildContext context, TextStyle style) {
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    final labels = [
      for (final destination in widget.destinations) destination.label,
    ];
    if (listEquals(labels, _measuredLabels) &&
        style == _measuredStyle &&
        scaler == _measuredScaler &&
        direction == _measuredDirection) {
      return _labelWidths;
    }
    _measuredLabels = labels;
    _measuredStyle = style;
    _measuredScaler = scaler;
    _measuredDirection = direction;
    return _labelWidths = [
      for (final label in labels)
        navigationLabelWidth(
          label,
          style: style,
          scaler: scaler,
          direction: direction,
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    return FloatingChromeSurface(
      borderRadius: BorderRadius.circular(FloatingNavigationBar.height / 2),
      blur: widget.blur,
      child: SizedBox(
        height: FloatingNavigationBar.height,
        // The moving pill need not repaint the fill or the mini player
        // sharing the shell's outer repaint boundary.
        child: RepaintBoundary(
          child: LayoutBuilder(
            builder: (context, constraints) =>
                _buildRow(context, constraints.maxWidth),
          ),
        ),
      ),
    );
  }

  Widget _buildRow(BuildContext context, double width) {
    final scheme = Theme.of(context).colorScheme;
    final count = widget.destinations.length;
    final row = math.max(0.0, width - 2 * _inset);
    if (count == 0 || row == 0) return const SizedBox.expand();
    final style = FloatingNavigationBar._labelStyle(context);
    final labels = _measure(context, style);
    final minSlot = math.min(_minSlot, row / count);
    final widest = row - (count - 1) * minSlot;
    const bare = _iconSize + 2 * _pillPadding;
    // A label shows whole or not at all: a chosen pill too narrow for its
    // label keeps its icon alone, never a cut word.
    final room = [
      for (final label in labels)
        label <= widest - bare - _labelGap ? label : 0.0,
    ];
    final pills = [
      for (final labelRoom in room)
        math.min(widest, bare + (labelRoom > 0 ? _labelGap + labelRoom : 0)),
    ];
    final selected = widget.selectedIndex.clamp(0, count - 1);
    final rest = count > 1 ? (row - pills[selected]) / (count - 1) : 0.0;
    final settledLeft = selected * rest;
    _pill.rest = (settledLeft / row, (settledLeft + pills[selected]) / row);
    final weights = _pill.weights(selected);
    final chosen = navigationPillColors(scheme);
    // A tab change moves every slot, but the buttons outside the move
    // can keep their gestures, focus and semantics untouched.
    _FloatingDestination button(int i) {
      final previous = _buttons.elementAtOrNull(i);
      if (previous != null &&
          previous.destination == widget.destinations[i] &&
          previous.selected == (i == selected) &&
          previous.progress == weights[i] &&
          previous.labelRoom == room[i] &&
          previous.labelStyle == style &&
          previous.restColor == scheme.onSurfaceVariant &&
          previous.chosenColor == chosen.content) {
        return previous;
      }
      return _FloatingDestination(
        destination: widget.destinations[i],
        selected: i == selected,
        progress: weights[i],
        labelRoom: room[i],
        labelStyle: style,
        restColor: scheme.onSurfaceVariant,
        chosenColor: chosen.content,
        onTap: () => widget.onDestinationSelected(i),
      );
    }

    _buttons = [for (var i = 0; i < count; i++) button(i)];
    return CustomMultiChildLayout(
      delegate: _FloatingBarLayout(
        motion: _pill.motion,
        pill: () => _pill.pill!,
        rtl: Directionality.of(context) == TextDirection.rtl,
        widths: pills,
        weights: weights,
      ),
      children: [
        LayoutId(
          id: _FloatingBarLayout.indicator,
          child: DecoratedBox(
            decoration: ShapeDecoration(
              shape: const StadiumBorder(),
              color: chosen.fill,
            ),
          ),
        ),
        for (var i = 0; i < count; i++) LayoutId(id: i, child: _buttons[i]),
      ],
    );
  }
}

/// Move the pill and the hit boxes during layout. Their gestures, tooltips
/// and semantics stay mounted without rebuilding the row on each tick.
class _FloatingBarLayout extends MultiChildLayoutDelegate {
  _FloatingBarLayout({
    required Animation<double> motion,
    required this.pill,
    required this.rtl,
    required this.widths,
    required this.weights,
  }) : super(relayout: motion);

  static const indicator = -1;
  final (double, double) Function() pill;
  final bool rtl;
  final List<double> widths;
  final List<Animation<double>> weights;

  @override
  void performLayout(Size size) {
    const inset = _FloatingNavigationBarState._inset;
    const height = _FloatingNavigationBarState._pillHeight;
    final row = size.width - 2 * inset;
    double place(double left, double extent) =>
        inset + (rtl ? row - left - extent : left);
    final (start, end) = pill();
    final width = math.max(0.0, (end - start) * row);
    layoutChild(
      indicator,
      BoxConstraints.tightFor(width: width, height: height),
    );
    positionChild(
      indicator,
      Offset(place(start * row, width), (size.height - height) / 2),
    );

    // A destination takes its pill's width by its weight; the others share
    // what is left.
    final count = widths.length;
    var taken = 0.0;
    for (var i = 0; i < count; i++) {
      taken += weights[i].value * widths[i];
    }
    final rest = count > 1 ? (row - taken) / (count - 1) : 0.0;
    var left = 0.0;
    for (var i = 0; i < count; i++) {
      final weight = weights[i].value;
      final slot = weight * widths[i] + (1 - weight) * rest;
      layoutChild(i, BoxConstraints.tightFor(width: slot, height: size.height));
      positionChild(i, Offset(place(left, slot), 0));
      left += slot;
    }
  }

  @override
  bool shouldRelayout(_FloatingBarLayout oldDelegate) =>
      rtl != oldDelegate.rtl ||
      widths != oldDelegate.widths ||
      weights != oldDelegate.weights;
}

class _FloatingDestination extends StatelessWidget {
  const _FloatingDestination({
    required this.destination,
    required this.selected,
    required this.progress,
    required this.labelRoom,
    required this.labelStyle,
    required this.restColor,
    required this.chosenColor,
    required this.onTap,
  });

  final NavigationDestination destination;
  final bool selected;

  /// How far the pill has reached this destination, 0 to 1.
  final Animation<double> progress;
  final double labelRoom;
  final TextStyle labelStyle;
  final Color restColor;
  final Color chosenColor;
  final VoidCallback onTap;

  /// A small target gives more than a card for the same feel.
  static const _pressedScale = 0.9;

  double get _weight => progress.value.clamp(0.0, 1.0);

  Color _color(double weight) => Color.lerp(restColor, chosenColor, weight)!;

  Widget _content(double weight) {
    final color = _color(weight);
    final icon = selected
        ? destination.selectedIcon ?? destination.icon
        : destination.icon;
    final reveal = labelRoom * weight;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconTheme.merge(
          data: IconThemeData(
            size: _FloatingNavigationBarState._iconSize,
            color: color,
          ),
          child: KeyedSubtree(key: ValueKey(selected), child: icon),
        ),
        if (reveal > 0) ...[
          SizedBox(width: _FloatingNavigationBarState._labelGap * weight),
          // The label is laid out whole and uncovered as the pill arrives.
          SizedBox(
            width: reveal,
            child: ClipRect(
              child: OverflowBox(
                alignment: AlignmentDirectional.centerStart,
                minWidth: labelRoom,
                maxWidth: labelRoom,
                child: Opacity(
                  opacity: weight,
                  child: ExcludeSemantics(
                    child: Text(
                      destination.label,
                      style: labelStyle.copyWith(color: color),
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return MergeSemantics(
      child: Semantics(
        container: true,
        button: true,
        selected: selected,
        label: destination.label,
        child: Tooltip(
          message: destination.label,
          excludeFromSemantics: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            excludeFromSemantics: true,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                vertical:
                    (FloatingNavigationBar.height -
                        _FloatingNavigationBarState._pillHeight) /
                    2,
              ),
              // The icon and label give under a press; the pill stays.
              child: MaterialPressGive(
                pressedScale: _pressedScale,
                builder: (context, onHighlightChanged) => InkWell(
                  onTap: onTap,
                  onHighlightChanged: onHighlightChanged,
                  customBorder: const StadiumBorder(),
                  overlayColor: WidgetStateProperty.resolveWith(
                    (states) => _color(_weight).withValues(
                      alpha: states.contains(WidgetState.pressed)
                          ? 0.10
                          : states.contains(WidgetState.hovered)
                          ? 0.08
                          : states.contains(WidgetState.focused)
                          ? 0.10
                          : 0,
                    ),
                  ),
                  child: Center(
                    child: AnimatedBuilder(
                      animation: progress,
                      builder: (context, _) => _content(_weight),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
