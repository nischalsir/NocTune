// From Mornye (lib/widgets/animation_utils.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder's parent. Changed for NocTune:
// its own names and imports.

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../decorative_phase.dart';
import '../shader_mask.dart';
import 'glyph_swap.dart';
import 'material_layer.dart';

/// A shimmer effect widget that can wrap skeleton placeholders. Its sweep
/// advances on a [DecorativePhase], at most 30 times a second, like the
/// other continuous decorations.
class ShimmerLoading extends StatefulWidget {
  final Widget child;

  /// The surface the placeholders sit on; defaults to the page surface. Pass
  /// a card or group color so the placeholders keep their contrast on it.
  final Color? surface;

  const ShimmerLoading({super.key, required this.child, this.surface});

  @override
  State<ShimmerLoading> createState() => _ShimmerLoadingState();
}

class _ShimmerLoadingState extends State<ShimmerLoading>
    with WidgetsBindingObserver {
  final _phase = DecorativePhase(const Duration(milliseconds: 1200));
  bool _shimmer = false;
  bool _motionAllowed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _shimmer = MaterialMotionScope.allows(context, MaterialMotionTier.mid);
    _motionAllowed = _shimmer && TickerMode.valuesOf(context).enabled;
    _syncPhase();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _syncPhase();
  }

  void _syncPhase() {
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    final resumed = lifecycle == null || lifecycle == AppLifecycleState.resumed;
    if (_motionAllowed && resumed) {
      _phase.start();
    } else {
      _phase.stop();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _phase.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Widget content() => widget.surface == null
        ? widget.child
        : _SkeletonSurface(color: widget.surface!, child: widget.child);
    if (!_shimmer) return content();
    final surface = widget.surface ?? Theme.of(context).colorScheme.surface;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final baseColor = isDark
        ? Color.alphaBlend(Colors.white.withValues(alpha: 0.08), surface)
        : Color.alphaBlend(Colors.black.withValues(alpha: 0.10), surface);
    final highlightColor = isDark
        ? Color.alphaBlend(Colors.white.withValues(alpha: 0.14), surface)
        : Color.alphaBlend(Colors.black.withValues(alpha: 0.01), surface);

    Shader shader(Rect bounds) {
      final phase = _phase.value;
      return LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        colors: [baseColor, highlightColor, baseColor],
        stops: [
          (phase - 0.3).clamp(0.0, 1.0),
          phase,
          (phase + 0.3).clamp(0.0, 1.0),
        ],
      ).createShader(bounds);
    }

    // Outer RepaintBoundary keeps 30Hz shimmer ticks from dirtying enclosing
    // grids/lists; inner RepaintBoundary keeps the static skeleton cached.
    return RepaintBoundary(
      child: RepaintingShaderMask(
        repaint: _phase,
        blendMode: BlendMode.srcATop,
        shaderCallback: shader,
        // The mask moves every frame; the skeleton beneath it does not.
        child: RepaintBoundary(child: content()),
      ),
    );
  }
}

/// The surface a [ShimmerLoading] declared, so still placeholders (reduced
/// motion) keep their contrast on a card or group as well.
class _SkeletonSurface extends InheritedWidget {
  const _SkeletonSurface({required this.color, required super.child});

  final Color color;

  static _SkeletonSurface? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_SkeletonSurface>();

  @override
  bool updateShouldNotify(_SkeletonSurface oldWidget) =>
      color != oldWidget.color;
}

/// A skeleton placeholder box used inside [ShimmerLoading].
class SkeletonBox extends StatelessWidget {
  final double width;
  final double height;
  final double borderRadius;

  const SkeletonBox({
    super.key,
    required this.width,
    required this.height,
    this.borderRadius = 8,
  });

  static Color colorFor(BuildContext context) =>
      _colorOn(context, _SkeletonSurface.maybeOf(context));

  static Color _colorOn(BuildContext context, _SkeletonSurface? group) {
    final theme = Theme.of(context);
    final surface = group?.color ?? theme.colorScheme.surface;
    final isDark = theme.brightness == Brightness.dark;
    return isDark
        ? Color.alphaBlend(Colors.white.withValues(alpha: 0.08), surface)
        : Color.alphaBlend(Colors.black.withValues(alpha: 0.06), surface);
  }

  @override
  Widget build(BuildContext context) {
    final group = _SkeletonSurface.maybeOf(context);
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: _colorOn(context, group),
        borderRadius: BorderRadius.circular(borderRadius),
      ),
    );
  }
}

/// Crossfades when the child's runtime type changes: used to swap a loading
/// skeleton for the loaded screen without a single-frame hard cut.
class SkeletonCrossfade extends StatefulWidget {
  final Widget child;

  /// For a part of a page rather than all of it: the child keeps the width
  /// it is given and starts at the top.
  final bool part;

  const SkeletonCrossfade({super.key, required this.child, this.part = false});

  @override
  State<SkeletonCrossfade> createState() => _SkeletonCrossfadeState();
}

class _LoadingLayer {
  _LoadingLayer(
    this.child, {
    this.clock,
    Animation<double> opacity = kAlwaysCompleteAnimation,
  }) : opacity = ProxyAnimation(opacity);

  Widget child;
  final AnimationController? clock;
  final ProxyAnimation opacity;
}

class _SkeletonCrossfadeState extends State<SkeletonCrossfade>
    with TickerProviderStateMixin {
  late final _layers = [_LoadingLayer(widget.child)];

  // Heard rather than depended on: a change of tab must not build every
  // loaded shelf again.
  ValueListenable<TickerModeData>? _tickers;

  /// As [loadedFadeEnabled].
  bool get _fades =>
      _tickers!.value.enabled &&
      !MediaQuery.disableAnimationsOf(context) &&
      (!materialRefreshedLayout(context) ||
          MaterialMotionScope.of(context).atLeast(MaterialMotionTier.mid));

  void _discard(int count) {
    for (final layer in _layers.take(count)) {
      layer.clock?.dispose();
    }
    _layers.removeRange(0, count);
  }

  void _hearTickers() {
    final tickers = TickerMode.getValuesNotifier(context);
    if (identical(tickers, _tickers)) return;
    _tickers?.removeListener(_onTickers);
    _tickers = tickers..addListener(_onTickers);
  }

  /// Hidden mid-fade: what arrived stands complete in this very frame, and
  /// what it covered is taken out after it, since the tree may be building.
  void _onTickers() {
    if (_tickers!.value.enabled || _layers.length < 2) return;
    final arrived = _layers.last;
    for (final covered in _layers.take(_layers.length - 1)) {
      covered.opacity.parent = kAlwaysDismissedAnimation;
    }
    arrived.clock?.value = 1;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final count = _layers.indexOf(arrived);
      if (count > 0) setState(() => _discard(count));
    });
  }

  @override
  void activate() {
    super.activate();
    _hearTickers();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _hearTickers();
    if (!_fades && _layers.length > 1) {
      _layers.last.clock?.value = 1;
      _discard(_layers.length - 1);
    }
  }

  @override
  void didUpdateWidget(SkeletonCrossfade oldWidget) {
    super.didUpdateWidget(oldWidget);
    final previous = _layers.last;
    if (Widget.canUpdate(previous.child, widget.child)) {
      previous.child = widget.child;
      return;
    }
    if (!_fades) {
      _discard(_layers.length);
      _layers.add(_LoadingLayer(widget.child));
      return;
    }

    // Use one clock for both pages. A slow first layout must not consume
    // the dissolve before the first frame with the loaded page can paint.
    final fade = AppMotion.effects(
      context,
      const AppMotionSpec(Duration(milliseconds: 250), Curves.linear),
    );
    final clock = AnimationController(
      vsync: SteadyStartTicks(this),
      duration: fade.duration,
    );
    final opacity = clock.drive(CurveTween(curve: fade.curve));
    final layer = _LoadingLayer(widget.child, clock: clock, opacity: opacity);
    _layers.add(layer);
    clock.forward().then((_) {
      // A retry can bring another page before this one has finished.
      // Discard only the layers this arrival covered.
      if (!mounted) return;
      final covered = _layers.indexOf(layer);
      if (covered <= 0) return;
      setState(() => _discard(covered));
    });
  }

  @override
  void dispose() {
    _tickers?.removeListener(_onTickers);
    _discard(_layers.length);
    super.dispose();
  }

  // A retained page can still contain a Retry button. Only the latest
  // page owns focus, input, tickers and hero flights.
  Widget _page(_LoadingLayer layer) {
    final current = layer == _layers.last;
    return HeroMode(
      enabled: current,
      child: TickerMode(
        enabled: current,
        child: IgnorePointer(
          ignoring: !current,
          child: ExcludeSemantics(
            excluding: !current,
            child: ExcludeFocus(excluding: !current, child: layer.child),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // The loading page stays whole beneath the new one: were both see-through,
    // the page behind them would show and what they share would dim.
    return Stack(
      alignment: widget.part ? Alignment.topCenter : Alignment.center,
      fit: widget.part ? StackFit.passthrough : StackFit.loose,
      children: [
        for (final layer in _layers)
          FadeTransition(
            key: ObjectKey(layer),
            opacity: layer.opacity,
            child: _page(layer),
          ),
      ],
    );
  }
}

/// A grid cell's selection [check], which comes and goes with the mode as
/// a row's check slides in beside it: in the Material style it pops in and
/// shrinks away (the glyph swap); elsewhere it is there or not, as before.
class SelectionCheckSwap extends StatelessWidget {
  const SelectionCheckSwap({
    super.key,
    required this.shown,
    required this.size,
    required this.check,
  });

  final bool shown;
  final double size;
  final Widget check;

  @override
  Widget build(BuildContext context) {
    if (!materialRefreshedLayout(context)) {
      return shown ? check : const SizedBox.shrink();
    }
    return GlyphSwap(
      value: shown,
      kind: GlyphSwapKind.mark,
      child: shown ? check : SizedBox.square(dimension: size),
    );
  }
}

/// An animated selection indicator that crossfades the checked/unchecked
/// state.
class AnimatedSelectionCheckbox extends StatelessWidget {
  final bool selected;
  final ColorScheme colorScheme;
  final double size;

  /// Background color when not selected. Defaults to `Colors.transparent`.
  final Color? unselectedColor;

  const AnimatedSelectionCheckbox({
    super.key,
    required this.selected,
    required this.colorScheme,
    this.size = 20,
    this.unselectedColor,
  });

  @override
  Widget build(BuildContext context) {
    final decoration = BoxDecoration(
      color: selected
          ? colorScheme.primary
          : unselectedColor ?? Colors.transparent,
      shape: BoxShape.circle,
      border: Border.all(
        color: selected ? colorScheme.primary : colorScheme.outline,
        width: 2,
      ),
    );
    final mark = selected
        ? Icon(
            Icons.check,
            key: const ValueKey('checked'),
            size: size - 6,
            color: colorScheme.onPrimary,
          )
        : SizedBox(
            key: const ValueKey('unchecked'),
            width: size - 6,
            height: size - 6,
          );
    if (materialRefreshedLayout(context) &&
        (!MaterialMotionScope.allows(context, MaterialMotionTier.mid) ||
            !TickerMode.valuesOf(context).enabled)) {
      // Selecting the whole list should not start two clocks per check.
      return Container(
        width: size,
        height: size,
        decoration: decoration,
        child: mark,
      );
    }
    final fill = AppMotion.effectsFast(
      context,
      const AppMotionSpec(Duration(milliseconds: 200), Curves.linear),
    );
    final tick = AppMotion.effectsFast(
      context,
      const AppMotionSpec(Duration(milliseconds: 150), Curves.linear),
    );
    return AnimatedContainer(
      duration: fill.duration,
      curve: fill.curve,
      width: size,
      height: size,
      decoration: decoration,
      child: AnimatedSwitcher(
        duration: tick.duration,
        switchInCurve: tick.curve,
        switchOutCurve: tick.leaving,
        child: mark,
      ),
    );
  }
}
