// From Mornye (lib/widgets/library_fast_scroller.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder. Changed for NocTune:
// only the phone's thumb, driven by the page's own controller.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'motion.dart';

/// A draggable scroll thumb for long lists, with a bubble naming the section
/// under it (a letter or a month). It shows while scrolling, and only for
/// lists several screens long.
class MornyeFastScroller extends StatefulWidget {
  const MornyeFastScroller({
    super.key,
    required this.controller,
    required this.labelAt,
    required this.child,
  });

  final ScrollController controller;

  /// Label for the row at a fraction of the scrollable content, or null.
  final String? Function(double fraction) labelAt;
  final Widget child;

  @override
  State<MornyeFastScroller> createState() => _MornyeFastScrollerState();
}

class _MornyeFastScrollerState extends State<MornyeFastScroller> {
  static const _thumb = Size(32, 52);
  static const _minScreens = 4;

  final _fraction = ValueNotifier<double>(0);
  Timer? _hide;
  bool _visible = false;
  bool _dragging = false;
  String? _label;

  @override
  void dispose() {
    _hide?.cancel();
    _fraction.dispose();
    super.dispose();
  }

  bool _onScroll(ScrollNotification notification) {
    final metrics = notification.metrics;
    if (notification.depth != 0 || metrics.axis != Axis.vertical) return false;
    if (metrics.maxScrollExtent < _minScreens * metrics.viewportDimension) {
      return false;
    }
    _fraction.value = (metrics.pixels / metrics.maxScrollExtent).clamp(
      0.0,
      1.0,
    );
    if (notification is ScrollUpdateNotification && !_visible) {
      setState(() => _visible = true);
    }
    _hide?.cancel();
    if (!_dragging) _hide = Timer(const Duration(milliseconds: 1200), _fade);
    return false;
  }

  void _fade() {
    if (mounted) setState(() => _visible = false);
  }

  void _start(DragStartDetails _) {
    _hide?.cancel();
    HapticFeedback.selectionClick();
    setState(() {
      _dragging = true;
      _label = widget.labelAt(_fraction.value);
    });
  }

  // The list moves by the finger's travel, so taking the thumb never moves
  // it by itself.
  void _drag(DragUpdateDetails details, double track) {
    final position = widget.controller.position;
    position.jumpTo(
      (position.pixels +
              details.delta.dy /
                  (track - _thumb.height) *
                  position.maxScrollExtent)
          .clamp(0.0, position.maxScrollExtent),
    );
    final label = widget.labelAt(position.pixels / position.maxScrollExtent);
    if (label == _label) return;
    HapticFeedback.selectionClick();
    setState(() => _label = label);
  }

  void _end() {
    if (!_dragging) return;
    setState(() => _dragging = false);
    _hide = Timer(const Duration(milliseconds: 1200), _fade);
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final inset = MediaQuery.paddingOf(context);
    final shown = _visible || _dragging;
    final still = MediaQuery.disableAnimationsOf(context);
    final duration = still ? Duration.zero : MornyeMotion.fast.duration;
    return NotificationListener<ScrollNotification>(
      onNotification: _onScroll,
      child: Stack(
        children: [
          widget.child,
          PositionedDirectional(
            end: 0,
            // Between the page's buttons and the bars over its foot.
            top: inset.top + 64,
            bottom: inset.bottom + 8,
            width: 200,
            child: IgnorePointer(
              ignoring: !shown,
              child: ExcludeSemantics(
                child: AnimatedOpacity(
                  opacity: shown ? 1 : 0,
                  duration: still
                      ? Duration.zero
                      : MornyeMotion.effects.duration,
                  child: LayoutBuilder(
                    builder: (context, constraints) => ValueListenableBuilder(
                      valueListenable: _fraction,
                      builder: (context, fraction, thumb) => Align(
                        alignment: AlignmentDirectional(1, fraction * 2 - 1),
                        child: thumb,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (_dragging && _label != null)
                            Flexible(
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 18,
                                  vertical: 12,
                                ),
                                decoration: ShapeDecoration(
                                  color: colors.primary,
                                  shape: const StadiumBorder(),
                                ),
                                child: Text(
                                  _label!,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.titleMedium
                                      ?.copyWith(
                                        color: colors.onPrimary,
                                        fontWeight: FontWeight.w700,
                                      ),
                                ),
                              ),
                            ),
                          GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onVerticalDragStart: _start,
                            onVerticalDragUpdate: (details) =>
                                _drag(details, constraints.maxHeight),
                            onVerticalDragEnd: (_) => _end(),
                            onVerticalDragCancel: _end,
                            child: SizedBox.fromSize(
                              size: _thumb,
                              child: Align(
                                alignment: AlignmentDirectional.centerEnd,
                                child: AnimatedContainer(
                                  duration: duration,
                                  curve: MornyeMotion.fast.curve,
                                  margin: const EdgeInsetsDirectional.only(
                                    end: 4,
                                  ),
                                  width: _dragging ? 8 : 5,
                                  decoration: ShapeDecoration(
                                    color: _dragging
                                        ? colors.primary
                                        : colors.onSurfaceVariant,
                                    shape: const StadiumBorder(),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
