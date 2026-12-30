// From Mornye (lib/widgets/home_feed/feed_picks.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder's parent. Changed for NocTune:
// its own songs, and phones only.

import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'feed_snap.dart';
import 'skeletons.dart';

const double _rowGap = 2;
const double _columnGap = 12;
const _outer = Radius.circular(20);
const _inner = Radius.circular(4);

/// How tall a row of a song is: two lines of text, or its cover.
double feedSongHeight(BuildContext context) =>
    math.max(64, MediaQuery.textScalerOf(context).scale(38) + 20);

/// How songs are set in columns of rows, the first of each large or not.
@immutable
class PicksLayout {
  const PicksLayout._({
    required this.sizes,
    required this.shown,
    required this.column,
    required this.lead,
    required this.row,
  });

  /// For a space this [width], rows this tall. Larger text needs [more] room
  /// on the large songs.
  factory PicksLayout.of({
    required int count,
    required double width,
    required double row,
    double more = 0,
    bool large = true,
  }) {
    const most = 4;
    final fits = width >= 1040
        ? 3
        : width >= 640
        ? 2
        : 1;
    // Few songs still fill the space.
    final columns = math.max((count / most).ceil(), math.min(fits, count));
    final shown = math.min(fits, columns);
    // The next column shows at the edge.
    final rest = columns > shown ? (shown == 1 ? 22 : 34) : 0;
    final column = (width - _columnGap * (shown - 1) - rest) / shown;
    final sizes = [
      for (var i = 0; i < columns; i++)
        count ~/ columns + (i < count % columns ? 1 : 0),
    ];
    final alone = sizes.first == 1;
    final lead = alone
        ? (column * 0.6).clamp(170.0, 260.0)
        : shown == 1
        ? (column * 0.48).clamp(150.0, 190.0)
        : (column * 0.46).clamp(164.0, 210.0);
    return PicksLayout._(
      sizes: sizes,
      shown: shown,
      column: column,
      lead: large ? lead + more : row,
      row: row,
    );
  }

  /// How many songs each column has. The first ones have one more where they
  /// do not come out even.
  final List<int> sizes;

  /// How many columns are in sight at once.
  final int shown;
  final double column;

  /// The first song of the longest column. A large one in a shorter column is
  /// as much taller as that has fewer rows.
  final double lead;
  final double row;

  double get height => lead + (sizes.first - 1) * (row + _rowGap);

  double leadIn(int column) => height - (sizes[column] - 1) * (row + _rowGap);

  int startOf(int column) => sizes.take(column).fold(0, (sum, n) => sum + n);
}

/// Builds the song at [index] with the corners its place gives it.
typedef PickBuilder = Widget Function(
  BuildContext context,
  int index,
  BorderRadius corners,
);

/// Songs chosen for one person, in columns of joined rows that a finger pages
/// through. With [leadBuilder] each column starts with a large one.
class PicksRows extends StatelessWidget {
  const PicksRows({
    super.key,
    required this.count,
    required this.rowBuilder,
    required this.padding,
    this.leadBuilder,
  });

  final int count;
  final PickBuilder rowBuilder;
  final PickBuilder? leadBuilder;

  /// Space beside the page's content.
  final EdgeInsetsDirectional padding;

  static PicksLayout _layoutOf(
    BuildContext context, {
    required int count,
    required double width,
    required bool large,
  }) => PicksLayout.of(
    count: count,
    width: width,
    row: feedSongHeight(context),
    more: math.max(0, (MediaQuery.textScalerOf(context).scale(40) - 40) * 2),
    large: large,
  );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      if (count == 0) return const SizedBox.shrink();
      final layout = _layoutOf(
        context,
        count: count,
        width: constraints.maxWidth - padding.horizontal,
        large: leadBuilder != null,
      );
      final step = layout.column + _columnGap;
      return SizedBox(
        height: layout.height,
        child: ListView.builder(
          scrollDirection: Axis.horizontal,
          padding: EdgeInsetsDirectional.only(
            start: padding.start,
            end: math.max(0, padding.end - _columnGap),
          ),
          physics: FeedSnapPhysics(extent: step),
          itemExtent: step,
          itemCount: layout.sizes.length,
          itemBuilder: (context, index) => Padding(
            padding: const EdgeInsetsDirectional.only(end: _columnGap),
            child: _column(context, layout, index),
          ),
        ),
      );
    },
  );

  Widget _column(BuildContext context, PicksLayout layout, int index) {
    final leadBuilder = this.leadBuilder;
    final start = layout.startOf(index);
    final first = leadBuilder == null ? 0 : 1;
    final rows = layout.sizes[index] - first;
    return Column(
      spacing: _rowGap,
      children: [
        if (leadBuilder != null)
          SizedBox(
            height: layout.leadIn(index),
            child: leadBuilder(
              context,
              start,
              BorderRadius.vertical(
                top: _outer,
                bottom: rows == 0 ? _outer : _inner,
              ),
            ),
          ),
        for (var i = 0; i < rows; i++)
          SizedBox(
            height: layout.row,
            child: rowBuilder(
              context,
              start + first + i,
              BorderRadius.vertical(
                top: i == 0 && first == 0 ? _outer : _inner,
                bottom: i == rows - 1 ? _outer : _inner,
              ),
            ),
          ),
      ],
    );
  }
}

/// Stands where [PicksRows] will while its songs are asked for.
class PicksRowsSkeleton extends StatelessWidget {
  const PicksRowsSkeleton({
    super.key,
    required this.padding,
    this.large = false,
  });

  final EdgeInsetsDirectional padding;
  final bool large;

  static const _expected = 12;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final layout = PicksRows._layoutOf(
        context,
        count: _expected,
        width: constraints.maxWidth - padding.horizontal,
        large: large,
      );
      Widget box(double height) =>
          SkeletonBox(width: layout.column, height: height, borderRadius: 12);
      return ExcludeSemantics(
        child: ShimmerLoading(
          child: SizedBox(
            height: layout.height,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              physics: const NeverScrollableScrollPhysics(),
              padding: padding,
              itemCount: layout.sizes.length,
              separatorBuilder: (_, _) => const SizedBox(width: _columnGap),
              itemBuilder: (_, index) => Column(
                spacing: _rowGap,
                children: [
                  box(layout.lead),
                  for (var i = 1; i < layout.sizes[index]; i++) box(layout.row),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}
