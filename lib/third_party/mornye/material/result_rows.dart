// From Mornye (lib/screens/home_tab_search_results.dart,
// lib/screens/home_tab_widgets.dart, lib/screens/home_tab_recent.dart and
// lib/widgets/animation_utils.dart), https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder's parent. Changed for NocTune: only
// the phone's Material rows, each a widget that is told what to show.

import 'package:flutter/material.dart';

import '../now_playing_indicator.dart';
import '../onboarding/onboarding_shapes.dart';
import '../settings_rows.dart' show settingsGroupColor;
import 'connected_rows.dart';
import 'material_layer.dart';
import 'skeletons.dart';
import 'track_card.dart' show materialRowCoverRadius, materialRowCoverSize;

/// Space above a section's heading, and under it.
const double resultSectionGap = 32;
const double _headingGap = 12;

/// The page's margin, and how far a heading starts inside its rows.
const double _side = 16;
const double _headingInset = 8;

/// The name of a group of results. The run below starts 4 of the 12 down.
class PlainResultHeading extends StatelessWidget {
  const PlainResultHeading(
    this.title, {
    super.key,
    this.first = false,
    this.action,
    this.actionIcon,
    this.onAction,
    this.actionActive = false,
  });

  final String title;

  /// Nothing stands over it but the page's tools.
  final bool first;
  final String? action;
  final IconData? actionIcon;
  final VoidCallback? onAction;

  /// Draws [action] in the accent colour.
  final bool actionActive;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(
        _side + _headingInset,
        first || action != null ? 8 : resultSectionGap,
        4,
        _headingGap - 4,
      ),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                title,
                style: theme.textTheme.titleLarge?.copyWith(
                  color: scheme.onSurface,
                ),
              ),
            ),
          ),
          if (action case final action?)
            TextButton.icon(
              onPressed: onAction,
              style: TextButton.styleFrom(
                foregroundColor: actionActive
                    ? scheme.primary
                    : scheme.onSurfaceVariant,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                minimumSize: const Size.square(48),
              ),
              icon: actionIcon == null ? null : AppIcon(actionIcon!, size: 18),
              label: Text(action),
            ),
        ],
      ),
    );
  }
}

/// Rows in one connected run, built as they come on screen.
class PlainResultRun extends StatelessWidget {
  const PlainResultRun({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
  });

  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;

  @override
  Widget build(BuildContext context) => SliverList.builder(
    itemCount: itemCount,
    itemBuilder: (context, index) => ConnectedGroupRow(
      index: index,
      count: itemCount,
      pressable: true,
      side: _side,
      child: itemBuilder(context, index),
    ),
  );
}

/// A song, album or artist that was found. One without [actions] opens a
/// page, which a quiet arrow says.
class PlainResultRow extends StatelessWidget {
  const PlainResultRow({
    super.key,
    required this.cover,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.onHold,
    this.current = false,
    this.actions = const [],
    this.start = 12,
  });

  final Widget cover;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  /// Given the row's own context, for a menu to open from.
  final ValueChanged<BuildContext>? onHold;
  final bool current;
  final List<Widget> actions;

  /// The space before the cover.
  final double start;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final onHold = this.onHold;
    final opens = actions.isEmpty;
    return Semantics(
      selected: current,
      child: InkWell(
        onTap: onTap,
        onLongPress: onHold == null ? null : () => onHold(context),
        child: Padding(
          padding: EdgeInsetsDirectional.fromSTEB(start, 8, opens ? 12 : 4, 8),
          child: Row(
            children: [
              cover,
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        fontWeight: FontWeight.w500,
                        color: current ? scheme.primary : scheme.onSurface,
                      ),
                    ),
                    if (subtitle.isNotEmpty)
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
              if (opens) ...[
                const SizedBox(width: 8),
                AppIcon(
                  Icons.chevron_right,
                  size: 20,
                  color: scheme.onSurfaceVariant,
                ),
              ] else
                ...actions,
            ],
          ),
        ),
      ),
    );
  }
}

/// The cover of a row: a square with round corners, or a person in the shape
/// people have. The song in the player has its bars over it.
class PlainResultCover extends StatelessWidget {
  const PlainResultCover({
    super.key,
    required this.source,
    required this.icon,
    this.person = false,
    this.current = false,
    this.playing = false,
  });

  final String? source;

  /// Stands for a picture that is not there.
  final IconData icon;
  final bool person;
  final bool current;
  final bool playing;

  static const _size = materialRowCoverSize;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final empty = ColoredBox(
      color: person ? scheme.secondaryContainer : scheme.surfaceContainerHigh,
      child: Center(
        child: AppIcon(
          icon,
          color: person ? scheme.onSecondaryContainer : scheme.onSurfaceVariant,
        ),
      ),
    );
    final image = coverImageProvider(
      source,
      cacheWidth: (_size * MediaQuery.devicePixelRatioOf(context)).round(),
    );
    final face = SizedBox.square(
      dimension: _size,
      child: Stack(
        fit: StackFit.expand,
        children: [
          empty,
          if (image != null)
            Image(
              image: image,
              fit: BoxFit.cover,
              gaplessPlayback: true,
              excludeFromSemantics: true,
              errorBuilder: (_, _, _) => empty,
            ),
          if (current)
            ColoredBox(
              color: Colors.black54,
              child: Center(
                child: NowPlayingIndicator(
                  playing: playing,
                  size: 20,
                  color: Colors.white,
                ),
              ),
            ),
        ],
      ),
    );
    return person
        ? ClipPath(clipper: const _PersonClipper(), child: face)
        : ClipRRect(
            borderRadius: BorderRadius.circular(materialRowCoverRadius),
            child: face,
          );
  }
}

class _PersonClipper extends CustomClipper<Path> {
  const _PersonClipper();

  @override
  Path getClip(Size size) {
    final middle = size.width / 2;
    return placePath(SoftShape.cookie9.path, middle, middle, middle, 0);
  }

  @override
  bool shouldReclip(_PersonClipper oldClipper) => false;
}

/// The shape of the results while they are looked for: people, then songs.
class PlainResultSkeleton extends StatelessWidget {
  const PlainResultSkeleton({super.key, required this.label, this.rows = 6});

  /// What is going on, for assistive technology.
  final String label;
  final int rows;

  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (rows > 4) ...[
          ..._section(70, 2, round: true),
          const SizedBox(height: 8),
        ],
        ..._section(65, rows > 4 ? rows - 2 : rows, round: false),
      ],
    ),
  );

  static List<Widget> _section(
    double width,
    int count, {
    required bool round,
  }) => [
    Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(24, 8, 16, 8),
      child: ShimmerLoading(
        child: SizedBox(
          height: 32,
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: SkeletonBox(width: width, height: 16, borderRadius: 4),
          ),
        ),
      ),
    ),
    for (var index = 0; index < count; index++)
      _RowSkeleton(index: index, count: count, round: round),
  ];
}

/// Rows of songs that are still being read.
class SongRowsSkeleton extends StatelessWidget {
  const SongRowsSkeleton({super.key, required this.count});

  final int count;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (var index = 0; index < count; index++)
        _RowSkeleton(index: index, count: count, round: false),
    ],
  );
}

class _RowSkeleton extends StatelessWidget {
  const _RowSkeleton({
    required this.index,
    required this.count,
    required this.round,
  });

  final int index;
  final int count;
  final bool round;

  @override
  Widget build(BuildContext context) {
    final fill = settingsGroupColor(context);
    return Container(
      margin: EdgeInsets.fromLTRB(_side, index == 0 ? 4 : 2, _side, 0),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      height: materialRowCoverSize + 16,
      decoration: BoxDecoration(
        color: fill,
        borderRadius: connectedRowRadius(
          context,
          first: index == 0,
          last: index == count - 1,
        ),
      ),
      child: ShimmerLoading(
        surface: fill,
        child: Row(
          children: [
            SkeletonBox(
              width: materialRowCoverSize,
              height: materialRowCoverSize,
              borderRadius: round
                  ? materialRowCoverSize / 2
                  : materialRowCoverRadius,
            ),
            const SizedBox(width: 12),
            Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SkeletonBox(
                  width: 100.0 + (index % 3) * 40,
                  height: 16,
                  borderRadius: 4,
                ),
                const SizedBox(height: 8),
                SkeletonBox(
                  width: 60.0 + (index % 2) * 25,
                  height: 13,
                  borderRadius: 4,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
