// From Mornye (lib/widgets/tool_button_group.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder's parent. Changed for NocTune:
// its own names and imports.

import 'package:flutter/foundation.dart' show clampDouble;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import 'material_layer.dart';

/// One tool in a [ToolButtonGroup].
class ToolButton {
  const ToolButton({
    required this.icon,
    required this.onPressed,
    this.label,
    this.tooltip,
    this.onLongPress,
  });

  final Widget icon;
  final String? label;
  final String? tooltip;

  /// Receives the tool button's own context, which a menu can anchor below.
  final ValueChanged<BuildContext> onPressed;
  final VoidCallback? onLongPress;
}

/// A page's tools (sort, filter, view) as one connected Material 3
/// Expressive button group, so the related controls read as one object, as
/// on Library pages and search results. The group is 44dp tall on phones
/// and 40dp for desktop pointer input; both keep the 48dp touch target.
class ToolButtonGroup extends StatefulWidget {
  const ToolButtonGroup({super.key, required this.tools});

  final List<ToolButton> tools;

  @override
  State<ToolButtonGroup> createState() => _ToolButtonGroupState();
}

class _ToolButtonGroupState extends State<ToolButtonGroup> {
  // The button group attaches each node to its tool's button, which makes
  // the node's context the button's own.
  final _focusNodes = <FocusNode>[];

  FocusNode _focusNodeAt(int index) {
    while (_focusNodes.length <= index) {
      _focusNodes.add(FocusNode(debugLabel: 'Tool $index'));
    }
    return _focusNodes[index];
  }

  BuildContext _toolContext(int index) =>
      _focusNodeAt(index).context ?? context;

  /// Runs the long press of the tool under the pointer, if it has one.
  void _handleLongPress(LongPressStartDetails details) {
    for (final (index, tool) in widget.tools.indexed) {
      final box = _focusNodeAt(index).context?.findRenderObject();
      if (box is! RenderBox || !box.hasSize) continue;
      final x = box.globalToLocal(details.globalPosition).dx;
      if (x >= 0 && x < box.size.width) {
        tool.onLongPress?.call();
        return;
      }
    }
  }

  @override
  void dispose() {
    for (final node in _focusNodes) {
      node.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tools = widget.tools;
    final height = isDesktopPlatform ? 40.0 : 44.0;
    return GestureDetector(
      onLongPressStart: tools.any((tool) => tool.onLongPress != null)
          ? _handleLongPress
          : null,
      excludeFromSemantics: true,
      child: _TouchTargetPadding(
        minHeight: context.tokens.minTouchTarget,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 2,
          children: [
            for (final (index, tool) in tools.indexed)
              _ToolSegment(
                tool: tool,
                first: index == 0,
                last: index == tools.length - 1,
                height: height,
                focusNode: _focusNodeAt(index),
                onPressed: () => tool.onPressed(_toolContext(index)),
              ),
          ],
        ),
      ),
    );
  }
}

/// One button of the group: round where the group ends, and with tight
/// corners towards its neighbours that tighten further under a finger.
class _ToolSegment extends StatelessWidget {
  const _ToolSegment({
    required this.tool,
    required this.first,
    required this.last,
    required this.height,
    required this.focusNode,
    required this.onPressed,
  });

  final ToolButton tool;
  final bool first;
  final bool last;
  final double height;
  final FocusNode focusNode;
  final VoidCallback onPressed;

  static const _inner = 8.0;
  static const _pressedInner = 4.0;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final label = tool.label;
    final style = ButtonStyle(
      animationDuration: AppMotion.spatialFast(
        context,
        const AppMotionSpec(Duration.zero, Curves.linear),
      ).duration,
      backgroundColor: WidgetStatePropertyAll(colors.surfaceContainer),
      foregroundColor: WidgetStatePropertyAll(colors.onSurfaceVariant),
      iconColor: WidgetStatePropertyAll(colors.onSurfaceVariant),
      elevation: const WidgetStatePropertyAll(0),
      iconSize: const WidgetStatePropertyAll(20),
      minimumSize: WidgetStatePropertyAll(Size(48, height)),
      maximumSize: WidgetStatePropertyAll(Size(double.infinity, height)),
      padding: WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: label == null ? 12 : 16),
      ),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      shape: WidgetStateProperty.resolveWith((states) {
        final round = Radius.circular(height / 2);
        final inner = Radius.circular(
          states.contains(WidgetState.pressed) ? _pressedInner : _inner,
        );
        return RoundedRectangleBorder(
          borderRadius: BorderRadiusDirectional.horizontal(
            start: first ? round : inner,
            end: last ? round : inner,
          ),
        );
      }),
    );
    final button = TextButton(
      focusNode: focusNode,
      style: style,
      onPressed: onPressed,
      child: label == null
          ? tool.icon
          : Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 8,
              children: [tool.icon, Text(label)],
            ),
    );
    final tooltip = tool.tooltip;
    return tooltip == null ? button : Tooltip(message: tooltip, child: button);
  }
}

/// Grows [child] to [minHeight] and sends a touch above or below it to the
/// nearest point of [child], so a compact control keeps its full touch
/// target.
class _TouchTargetPadding extends SingleChildRenderObjectWidget {
  const _TouchTargetPadding({required this.minHeight, required super.child});

  final double minHeight;

  @override
  _RenderTouchTargetPadding createRenderObject(BuildContext context) =>
      _RenderTouchTargetPadding(minHeight);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderTouchTargetPadding renderObject,
  ) {
    renderObject.minHeight = minHeight;
  }
}

class _RenderTouchTargetPadding extends RenderShiftedBox {
  _RenderTouchTargetPadding(this._minHeight) : super(null);

  double _minHeight;

  set minHeight(double value) {
    if (value == _minHeight) return;
    _minHeight = value;
    markNeedsLayout();
  }

  Size _paddedSize(BoxConstraints constraints, Size childSize) =>
      constraints.constrain(
        Size(
          childSize.width,
          childSize.height < _minHeight ? _minHeight : childSize.height,
        ),
      );

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) => _paddedSize(
    constraints,
    child?.getDryLayout(constraints.loosen()) ?? Size.zero,
  );

  @override
  void performLayout() {
    final child = this.child;
    if (child == null) {
      size = _paddedSize(constraints, Size.zero);
      return;
    }
    child.layout(constraints.loosen(), parentUsesSize: true);
    size = _paddedSize(constraints, child.size);
    (child.parentData! as BoxParentData).offset = Offset(
      0,
      (size.height - child.size.height) / 2,
    );
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    final child = this.child;
    if (child == null) return false;
    final offset = (child.parentData! as BoxParentData).offset;
    final bottom = child.size.height - 1;
    final local = Offset(
      position.dx - offset.dx,
      clampDouble(position.dy - offset.dy, 0, bottom < 0 ? 0 : bottom),
    );
    return result.addWithPaintOffset(
      offset: position - local,
      position: position,
      hitTest: (result, transformed) =>
          child.hitTest(result, position: transformed),
    );
  }
}
