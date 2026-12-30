// From Mornye (lib/widgets/mornye_page_sheet.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder. Changed for NocTune:
// built on NocTune's glass button, and used by pages outside a sheet too.

import 'dart:math' as math;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

import '../../core/widgets/glass_circle.dart';
import '../../core/widgets/glass_tap.dart';
import 'page_sheet.dart';

/// The fixed header of a page in a sheet. The first page shows its title at
/// the leading edge and a round glass Close button; a page opened from it
/// shows a round glass Back button and its title centred.
class MornyePageSheetHeader extends StatelessWidget {
  const MornyePageSheetHeader({
    super.key,
    required this.title,
    this.actions = const [],
    this.closes = false,
  });

  final String title;
  final List<Widget> actions;

  /// The way back is a cross, while it ends a selection rather than the page.
  final bool closes;

  static const double _button = 44;
  static const double _top = 16;
  static const double _bottom = 12;

  @override
  Widget build(BuildContext context) {
    final scope = MornyePageSheetScope.maybeOf(context);
    final root = ModalRoute.of(context)?.isFirst ?? true;
    final theme = Theme.of(context);
    final style =
        (root ? theme.textTheme.titleLarge : theme.textTheme.titleMedium)!
            .copyWith(
              fontSize: root ? 22 : 17,
              fontWeight: FontWeight.w600,
              letterSpacing: root ? -0.3 : null,
              color: theme.colorScheme.onSurface,
            );
    final rowHeight = math.max(
      _button,
      MediaQuery.textScalerOf(context).scale(style.fontSize!) * 1.35,
    );
    final text = Semantics(
      header: true,
      child: Text(
        title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: style,
      ),
    );
    final Widget row;
    if (root) {
      row = Row(
        children: [
          const SizedBox(width: 4),
          Expanded(child: text),
          ...actions,
          const SizedBox(width: 12),
          GlassTap(
            label: MaterialLocalizations.of(context).closeButtonTooltip,
            onTap: scope?.close ?? () => Navigator.maybePop(context),
            child: const GlassCircle(CupertinoIcons.xmark, blurBackdrop: true),
          ),
        ],
      );
    } else {
      row = NavigationToolbar(
        leading: GlassTap(
          label: closes
              ? MaterialLocalizations.of(context).closeButtonTooltip
              : MaterialLocalizations.of(context).backButtonTooltip,
          onTap: () => Navigator.maybePop(context),
          child: GlassCircle(
            closes ? CupertinoIcons.xmark : CupertinoIcons.back,
            blurBackdrop: true,
          ),
        ),
        middle: text,
        trailing: actions.isEmpty
            ? null
            : Row(mainAxisSize: MainAxisSize.min, children: actions),
        middleSpacing: 12,
      );
    }
    return SliverPersistentHeader(
      pinned: true,
      delegate: _SheetHeaderDelegate(
        extent: _top + rowHeight + _bottom,
        color: theme.scaffoldBackgroundColor,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, _top, 16, _bottom),
          child: SizedBox(height: rowHeight, child: row),
        ),
      ),
    );
  }
}

class _SheetHeaderDelegate extends SliverPersistentHeaderDelegate {
  const _SheetHeaderDelegate({
    required this.extent,
    required this.color,
    required this.child,
  });

  final double extent;
  final Color color;
  final Widget child;

  @override
  double get minExtent => extent;

  @override
  double get maxExtent => extent;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) => DecoratedBox(
    // The scroll edge effect: content fades out as it passes under the
    // controls, and nothing at rest is covered.
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        stops: [0, 1 - MornyePageSheetHeader._bottom / extent, 1],
        colors: [color, color, color.withValues(alpha: 0)],
      ),
    ),
    child: child,
  );

  @override
  bool shouldRebuild(_SheetHeaderDelegate oldDelegate) =>
      oldDelegate.extent != extent ||
      oldDelegate.color != color ||
      oldDelegate.child != child;
}
