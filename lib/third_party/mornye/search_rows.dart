// From Mornye (lib/screens/home_tab_search_results.dart,
// lib/screens/home_tab_widgets.dart, lib/screens/home_tab_recent.dart and
// lib/widgets/animation_utils.dart), https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder. Changed for NocTune:
// only the phone layout of the glass style is kept, every part is a widget of
// its own that is told what to show, cards keep the app's page margin, and the
// card of a failed search is tinted instead of filled with red.

import 'dart:math' as math;

import 'package:flutter/cupertino.dart' show CupertinoButton, CupertinoIcons;
import 'package:flutter/material.dart';

import '../../core/theme/app_look.dart';
import '../../core/tr.dart';
import '../../core/widgets/light_effects.dart';
import '../../core/widgets/page_in_front.dart';
import 'action_button.dart';
import 'decorative_phase.dart';
import 'material/look_icon.dart';
import 'material/page_state.dart';
import 'material/result_rows.dart';
import 'motion.dart';

const _pageMargin = 20.0;
const _cardRadius = Radius.circular(20);

/// The name of a group of results, with the page's Sort on the first one.
class MornyeResultHeading extends StatelessWidget {
  const MornyeResultHeading(
    this.title, {
    super.key,
    this.first = false,
    this.action,
    this.onAction,
  }) : actionActive = false,
       _sorts = false;

  const MornyeResultHeading.sorted(
    this.title, {
    super.key,
    required String this.action,
    required VoidCallback this.onAction,
    required this.actionActive,
  }) : first = true,
       _sorts = true;

  final String title;

  /// Nothing stands over it but the page's tools.
  final bool first;
  final bool _sorts;
  final String? action;
  final VoidCallback? onAction;

  /// Draws [action] in the accent colour.
  final bool actionActive;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    if (context.isMaterialLook) {
      return PlainResultHeading(
        title,
        first: first,
        action: action,
        actionIcon: _sorts ? Icons.sort : null,
        onAction: onAction,
        actionActive: actionActive,
      );
    }
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(_pageMargin, 16, 12, 2),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 40),
        child: Row(
          children: [
            Expanded(
              child: Semantics(
                header: true,
                child: Text(
                  title,
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            if (action != null)
              CupertinoButton(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                minimumSize: const Size(44, 40),
                onPressed: onAction,
                child: Text(
                  action!,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: actionActive
                        ? colors.primary
                        : colors.onSurfaceVariant,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Rows on one card, built as they come on screen.
class MornyeResultCard extends StatelessWidget {
  const MornyeResultCard({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
  });

  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    if (context.isMaterialLook) {
      return PlainResultRun(itemCount: itemCount, itemBuilder: itemBuilder);
    }
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: _pageMargin),
      sliver: SliverList.builder(
        itemCount: itemCount,
        itemBuilder: (context, index) {
          final last = index == itemCount - 1;
          return Material(
            color: colors.surfaceContainer,
            borderRadius: BorderRadius.vertical(
              top: index == 0 ? _cardRadius : Radius.zero,
              bottom: last ? _cardRadius : Radius.zero,
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                itemBuilder(context, index),
                if (!last)
                  Divider(
                    height: 1,
                    thickness: 1,
                    indent: 80,
                    endIndent: 12,
                    color: colors.outlineVariant.withValues(alpha: 0.3),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// A song, album or artist that was found: its cover, two lines and what can
/// be done with it at the end.
class MornyeResultRow extends StatelessWidget {
  const MornyeResultRow({
    super.key,
    required this.cover,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.onHold,
    this.current = false,
    this.actions = const [],
    this.margin = 12,
  });

  static const coverSize = 56.0;
  static const coverRadius = 10.0;

  final Widget cover;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  /// Given the row's own context, for a menu to open from.
  final ValueChanged<BuildContext>? onHold;

  /// Whether it is the song in the player.
  final bool current;
  final List<Widget> actions;

  /// The space before the cover.
  final double margin;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final onHold = this.onHold;
    if (context.isMaterialLook) {
      return PlainResultRow(
        cover: cover,
        title: title,
        subtitle: subtitle,
        onTap: onTap,
        onHold: onHold,
        current: current,
        actions: actions,
        start: margin,
      );
    }
    return Semantics(
      selected: current,
      child: InkWell(
        onTap: onTap,
        onLongPress: onHold == null ? null : () => onHold(context),
        splashColor: colors.primary.withValues(alpha: 0.12),
        highlightColor: colors.primary.withValues(alpha: 0.08),
        child: Padding(
          padding: EdgeInsetsDirectional.fromSTEB(
            margin,
            10,
            actions.isEmpty ? margin : math.max(4, margin - 8),
            10,
          ),
          child: Row(
            children: [
              cover,
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: current ? colors.primary : null,
                      ),
                    ),
                    if (subtitle.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              ...actions,
            ],
          ),
        ),
      ),
    );
  }
}

/// A search made before: a tap makes it again, the cross forgets it.
class MornyeRecentRow extends StatelessWidget {
  const MornyeRecentRow({
    super.key,
    required this.label,
    required this.onTap,
    required this.onRemove,
  });

  final String label;
  final VoidCallback onTap;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(_pageMargin, 4, 12, 4),
        child: Row(
          children: [
            LookIcon(
              CupertinoIcons.clock,
              size: 20,
              color: colors.onSurfaceVariant,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyLarge?.copyWith(
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            CupertinoButton(
              padding: EdgeInsets.zero,
              minimumSize: const Size.square(44),
              onPressed: onRemove,
              child: LookIcon(
                CupertinoIcons.xmark,
                size: 16,
                semanticLabel: tr('Remove {label}', {'label': label}),
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Fills what is left of the page with one thing to say.
class MornyeSearchMessage extends StatelessWidget {
  const MornyeSearchMessage({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
  });

  final IconData icon;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    if (context.isMaterialLook) {
      return SliverFillRemaining(
        hasScrollBody: false,
        child: Padding(
          // Above the bar and the mini-player.
          padding: EdgeInsets.only(
            bottom: MediaQuery.paddingOf(context).bottom,
          ),
          child: PageState(icon: icon, title: title, message: message),
        ),
      );
    }
    return SliverFillRemaining(
      hasScrollBody: false,
      child: Center(
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            24,
            24,
            24,
            // Above the bar and the mini-player.
            48 + MediaQuery.paddingOf(context).bottom,
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 340),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 86,
                  height: 86,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: colors.surfaceContainerHighest,
                  ),
                  child: LookIcon(icon, size: 40, color: colors.primary),
                ),
                const SizedBox(height: 16),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  message,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Says why a search failed, and tries it again.
class MornyeSearchError extends StatelessWidget {
  const MornyeSearchError({
    super.key,
    required this.title,
    required this.message,
    required this.onRetry,
  });

  final String title;
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    if (context.isMaterialLook) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: PageState(
          inline: true,
          failure: true,
          icon: Icons.error_outline,
          title: title,
          message: message,
          action: PageStateAction.retry(onPressed: onRetry),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(_pageMargin, 16, _pageMargin, 0),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Color.alphaBlend(
            colors.error.withValues(alpha: 0.14),
            colors.surfaceContainer,
          ),
          borderRadius: const BorderRadius.all(_cardRadius),
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              LookIcon(
                CupertinoIcons.exclamationmark_circle,
                color: colors.error,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      message,
                      maxLines: 4,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 12),
                    MornyeActionButton(
                      icon: CupertinoIcons.arrow_clockwise,
                      label: tr('Retry'),
                      kind: MornyeActionKind.tonal,
                      onPressed: onRetry,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Songs five to a page, turned sideways, with a dot for each page.
class MornyeQuickPicks extends StatefulWidget {
  const MornyeQuickPicks({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
  });

  static const perPage = 5;

  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;

  @override
  State<MornyeQuickPicks> createState() => _MornyeQuickPicksState();
}

class _MornyeQuickPicksState extends State<MornyeQuickPicks> {
  final _page = ValueNotifier(0);

  @override
  void dispose() {
    _page.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const perPage = MornyeQuickPicks.perPage;
    final colors = Theme.of(context).colorScheme;
    final count = widget.itemCount;
    final pages = (count / perPage).ceil();
    final rowHeight = math.max(
      76.0,
      MediaQuery.textScalerOf(context).scale(40) + 20,
    );
    final still = MediaQuery.disableAnimationsOf(context);
    return Column(
      children: [
        SizedBox(
          height: math.min(count, perPage) * rowHeight,
          child: PageView.builder(
            itemCount: pages,
            onPageChanged: (page) => _page.value = page,
            itemBuilder: (context, page) => Column(
              children: [
                for (
                  var index = page * perPage;
                  index < math.min(count, (page + 1) * perPage);
                  index++
                )
                  SizedBox(
                    height: rowHeight,
                    child: widget.itemBuilder(context, index),
                  ),
              ],
            ),
          ),
        ),
        if (pages > 1)
          Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 4),
            child: ValueListenableBuilder(
              valueListenable: _page,
              builder: (context, current, _) => Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var page = 0; page < pages; page++)
                    AnimatedContainer(
                      duration: still
                          ? Duration.zero
                          : MornyeMotion.fast.duration,
                      curve: MornyeMotion.fast.curve,
                      width: page == current ? 8 : 6,
                      height: page == current ? 8 : 6,
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: page == current
                            ? colors.primary
                            : colors.onSurfaceVariant.withValues(alpha: 0.3),
                      ),
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// The shape of the results while they are looked for.
class MornyeSearchSkeleton extends StatelessWidget {
  const MornyeSearchSkeleton({super.key, required this.label, this.rows = 6});

  /// What is going on, for assistive technology.
  final String label;
  final int rows;

  @override
  Widget build(BuildContext context) => context.isMaterialLook
      ? PlainResultSkeleton(label: label, rows: rows)
      : _glass();

  Widget _glass() => Semantics(
    label: label,
    child: _Shimmer(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(_pageMargin, 24, _pageMargin, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const _Box(width: 110, height: 20),
            const SizedBox(height: 14),
            for (var row = 0; row < rows; row++)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                child: Row(
                  children: [
                    const _Box(width: 56, height: 56, radius: 10),
                    const SizedBox(width: 12),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _Box(width: 100.0 + (row % 3) * 40, height: 14),
                        const SizedBox(height: 6),
                        _Box(width: 60.0 + (row % 2) * 25, height: 12),
                      ],
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

/// The shape of a sideways row of covers, as many as fill the screen, while
/// its songs are looked for.
class MornyeShelfSkeleton extends StatelessWidget {
  const MornyeShelfSkeleton({
    super.key,
    required this.label,
    required this.coverSize,
    required this.gap,
    required this.inset,
    required this.radius,
  });

  /// What is going on, for assistive technology.
  final String label;
  final double coverSize;
  final double gap;
  final double inset;
  final double radius;

  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    child: _Shimmer(
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        physics: const NeverScrollableScrollPhysics(),
        padding: EdgeInsets.symmetric(horizontal: inset),
        itemCount: 6,
        separatorBuilder: (_, _) => SizedBox(width: gap),
        itemBuilder: (_, _) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _Box(width: coverSize, height: coverSize, radius: radius),
            const SizedBox(height: 12),
            _Box(width: coverSize * 0.7, height: 12),
            const SizedBox(height: 8),
            _Box(width: coverSize * 0.45, height: 10),
          ],
        ),
      ),
    ),
  );
}

class _Box extends StatelessWidget {
  const _Box({required this.width, required this.height, this.radius = 4});

  final double width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      // Solid: the shimmer around it sets how much of it shows.
      color: Theme.of(context).colorScheme.onSurface,
      borderRadius: BorderRadius.circular(radius),
    ),
    child: SizedBox(width: width, height: height),
  );
}

/// A light that sweeps over the boxes in [child].
class _Shimmer extends StatefulWidget {
  const _Shimmer({required this.child});

  final Widget child;

  @override
  State<_Shimmer> createState() => _ShimmerState();
}

class _ShimmerState extends State<_Shimmer> {
  final _phase = DecorativePhase(const Duration(milliseconds: 1200));
  bool _moves = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _moves =
        !LightEffects.of(context) &&
        isPageInFront(context) &&
        !MediaQuery.disableAnimationsOf(context) &&
        TickerMode.valuesOf(context).enabled;
    _moves ? _phase.start() : _phase.stop();
  }

  @override
  void dispose() {
    _phase.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final still = RepaintBoundary(child: widget.child);
    if (!_moves) return Opacity(opacity: 0.08, child: still);
    final ink = Theme.of(context).colorScheme.onSurface;
    final base = ink.withValues(alpha: 0.08);
    return RepaintBoundary(
      child: ListenableBuilder(
        listenable: _phase,
        builder: (context, child) {
          final at = _phase.value;
          return ShaderMask(
            blendMode: BlendMode.srcIn,
            shaderCallback: (bounds) => LinearGradient(
              colors: [base, ink.withValues(alpha: 0.18), base],
              stops: [
                (at - 0.3).clamp(0.0, 1.0),
                at,
                (at + 0.3).clamp(0.0, 1.0),
              ],
            ).createShader(bounds),
            child: child,
          );
        },
        child: still,
      ),
    );
  }
}
