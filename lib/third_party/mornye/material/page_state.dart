// From Mornye (lib/widgets/error_card.dart and
// lib/widgets/expressive_button.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder's parent. Changed for NocTune:
// only the phone's Material state, with a button of its own.

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../../../core/tr.dart';
import '../settings_rows.dart' show settingsGroupColor;
import 'app_icon_button.dart';
import 'expressive_pressable.dart';
import 'material_layer.dart';
import 'state_badge.dart';

/// An empty or failed page of the Material look: a round badge, a
/// bold title, one quiet line and one action, or one boxed row when [inline].
class PageState extends StatefulWidget {
  const PageState({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.action,
    this.detail,
    this.failure = false,
    this.inline = false,
  });

  final IconData icon;
  final String title;
  final String? message;
  final Widget? action;

  /// A technical message kept behind a Details button, with a copy button.
  final String? detail;

  /// Draws the badge's glyph in the error colour.
  final bool failure;
  final bool inline;

  @override
  State<PageState> createState() => _PageStateState();
}

class _PageStateState extends State<PageState> {
  bool _detailShown = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tokens = context.tokens;
    final inline = widget.inline;
    final align = inline ? TextAlign.start : TextAlign.center;
    final message = widget.message;
    final detail = widget.detail;
    final badge = StateBadge(
      icon: widget.icon,
      failure: widget.failure,
      size: inline ? StateBadge.inlineSize : StateBadge.pageSize,
    );
    final actions = [
      ?widget.action,
      if (detail != null)
        TextButton.icon(
          style: TextButton.styleFrom(
            foregroundColor: colors.onSurfaceVariant,
            minimumSize: const Size.square(48),
          ),
          onPressed: () => setState(() => _detailShown = !_detailShown),
          icon: AppIcon(
            _detailShown ? Icons.expand_less : Icons.expand_more,
            size: 18,
          ),
          label: Text(tr('Details')),
        ),
    ];
    final opening = AppMotion.surface(context);
    final body = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: inline
          ? CrossAxisAlignment.start
          : CrossAxisAlignment.center,
      children: [
        Text(
          widget.title,
          textAlign: align,
          style: inline
              ? theme.textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w600)
              : theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
        ),
        if (message != null) ...[
          SizedBox(height: inline ? 2 : tokens.gapSm),
          Text(
            message,
            textAlign: align,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ],
        if (actions.isNotEmpty) ...[
          SizedBox(height: inline ? tokens.gapMd : tokens.gapXl),
          Wrap(
            alignment: inline ? WrapAlignment.start : WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: tokens.gapSm,
            runSpacing: tokens.gapSm,
            children: actions,
          ),
        ],
        if (detail != null)
          AnimatedSize(
            duration: opening.duration,
            curve: opening.curve,
            alignment: Alignment.topCenter,
            child: _detailShown
                ? Padding(
                    padding: EdgeInsets.only(top: tokens.gapMd),
                    child: _DetailText(detail: detail, filled: !inline),
                  )
                : const SizedBox(width: 0, height: 0),
          ),
      ],
    );

    final Widget state;
    if (inline) {
      state = DecoratedBox(
        decoration: BoxDecoration(
          color: settingsGroupColor(context),
          borderRadius: BorderRadius.circular(tokens.radiusCard),
        ),
        child: Padding(
          padding: EdgeInsets.all(tokens.gapLg),
          child: Row(
            crossAxisAlignment: actions.isEmpty
                ? CrossAxisAlignment.center
                : CrossAxisAlignment.start,
            children: [
              badge,
              SizedBox(width: tokens.gapLg),
              Expanded(child: body),
            ],
          ),
        ),
      );
    } else {
      state = Padding(
        padding: EdgeInsets.all(tokens.gapXl),
        child: _StateColumn(
          gap: tokens.gapLg,
          badge: badge,
          body: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: body,
          ),
        ),
      );
    }
    final fade = AppMotion.effects(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    if (fade.duration == Duration.zero) return state;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: fade.duration,
      curve: fade.curve,
      builder: (context, opacity, child) =>
          Opacity(opacity: opacity, child: child),
      child: state,
    );
  }
}

/// A failure's technical message, selectable, with a button that copies it.
class _DetailText extends StatelessWidget {
  const _DetailText({required this.detail, required this.filled});

  final String detail;

  /// Sets the text on a quiet well, for a centered state on the page.
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tokens = context.tokens;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: filled ? colors.surfaceContainerHigh : null,
        borderRadius: BorderRadius.circular(tokens.radiusControl),
      ),
      child: Padding(
        padding: EdgeInsetsDirectional.only(start: filled ? tokens.gapMd : 0),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Padding(
                padding: EdgeInsets.symmetric(vertical: tokens.gapMd),
                child: SelectableText(
                  detail,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
            ),
            AppIconButton(
              icon: const AppIcon(Icons.copy),
              tooltip: tr('Copy details'),
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: detail));
                if (!context.mounted) return;
                ScaffoldMessenger.of(context)
                  ..hideCurrentSnackBar()
                  ..showSnackBar(
                    SnackBar(content: Text(tr('Copied to clipboard'))),
                  );
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// [badge] over [body], the pair a little above the middle of a bounded
/// space. Where the pair does not fit, the badge steps out and only [body]
/// shows; a parent that measures intrinsic sizes counts [body] alone.
class _StateColumn extends MultiChildRenderObjectWidget {
  _StateColumn({required Widget badge, required Widget body, required this.gap})
    : super(children: [badge, body]);

  final double gap;

  @override
  _RenderStateColumn createRenderObject(BuildContext context) =>
      _RenderStateColumn(gap: gap);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderStateColumn renderObject,
  ) {
    renderObject.gap = gap;
  }
}

class _StateColumnParentData extends ContainerBoxParentData<RenderBox> {}

class _RenderStateColumn extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _StateColumnParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _StateColumnParentData> {
  _RenderStateColumn({required double gap}) : _gap = gap;

  double _gap;
  set gap(double value) {
    if (_gap == value) return;
    _gap = value;
    markNeedsLayout();
  }

  bool _badgeShown = true;

  RenderBox get _badge => firstChild!;
  RenderBox get _body => lastChild!;

  /// How far down the free space the pair sits: a little above the middle.
  static const _rise = 0.4;

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _StateColumnParentData) {
      child.parentData = _StateColumnParentData();
    }
  }

  @override
  double computeMinIntrinsicWidth(double height) => math.max(
    _badge.getMinIntrinsicWidth(double.infinity),
    _body.getMinIntrinsicWidth(height),
  );

  @override
  double computeMaxIntrinsicWidth(double height) => math.max(
    _badge.getMaxIntrinsicWidth(double.infinity),
    _body.getMaxIntrinsicWidth(height),
  );

  @override
  double computeMinIntrinsicHeight(double width) =>
      _body.getMinIntrinsicHeight(width);

  @override
  double computeMaxIntrinsicHeight(double width) =>
      _body.getMaxIntrinsicHeight(width);

  ({Size size, Size badge, Size body, bool badgeShown}) _measure(
    BoxConstraints constraints,
    Size Function(RenderBox child, BoxConstraints constraints) sizeOf,
  ) {
    final inner = BoxConstraints(maxWidth: constraints.maxWidth);
    final badge = sizeOf(_badge, inner);
    final body = sizeOf(_body, inner);
    final full = badge.height + _gap + body.height;
    final badgeShown =
        !constraints.hasBoundedHeight || full <= constraints.maxHeight;
    final used = badgeShown ? full : body.height;
    final size = constraints.constrain(
      Size(
        constraints.hasBoundedWidth
            ? constraints.maxWidth
            : math.max(badge.width, body.width),
        constraints.hasBoundedHeight ? constraints.maxHeight : used,
      ),
    );
    return (size: size, badge: badge, body: body, badgeShown: badgeShown);
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      _measure(constraints, (child, inner) => child.getDryLayout(inner)).size;

  @override
  void performLayout() {
    final measured = _measure(constraints, (child, inner) {
      child.layout(inner, parentUsesSize: true);
      return child.size;
    });
    size = measured.size;
    _badgeShown = measured.badgeShown;
    final used =
        (_badgeShown ? measured.badge.height + _gap : 0) + measured.body.height;
    var y = math.max(0.0, (size.height - used) * _rise);
    if (_badgeShown) {
      (_badge.parentData! as _StateColumnParentData).offset = Offset(
        (size.width - measured.badge.width) / 2,
        y,
      );
      y += measured.badge.height + _gap;
    }
    (_body.parentData! as _StateColumnParentData).offset = Offset(
      (size.width - measured.body.width) / 2,
      y,
    );
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    void paintChild(RenderBox child) => context.paintChild(
      child,
      offset + (child.parentData! as _StateColumnParentData).offset,
    );
    if (_badgeShown) paintChild(_badge);
    paintChild(_body);
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    for (final child in [_body, if (_badgeShown) _badge]) {
      final offset = (child.parentData! as _StateColumnParentData).offset;
      final hit = result.addWithPaintOffset(
        offset: offset,
        position: position,
        hitTest: (result, transformed) =>
            child.hitTest(result, position: transformed),
      );
      if (hit) return true;
    }
    return false;
  }

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {
    if (_badgeShown) visitor(_badge);
    visitor(_body);
  }
}

/// The one button of a [PageState].
class PageStateAction extends StatelessWidget {
  const PageStateAction({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  /// Runs whatever failed again.
  PageStateAction.retry({super.key, required this.onPressed})
    : icon = Icons.refresh,
      label = tr('Retry');

  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => PhonePressGive(
    child: FilledButton.tonalIcon(
      style: FilledButton.styleFrom(minimumSize: const Size.square(48)),
      onPressed: onPressed,
      icon: AppIcon(icon, size: 18),
      label: Text(label),
    ),
  );
}
