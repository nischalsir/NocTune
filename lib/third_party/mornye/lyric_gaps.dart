// From Mornye (lib/widgets/lyric_gap_indicator.dart and
// lib/utils/lyrics_timeline.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder. Changed for NocTune:
// one painter on the lyrics' own clock.

import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../../core/tr.dart';
import '../../features/lyrics/lyrics.dart';

/// [lines] with an empty, bounded row for each instrumental break, to count
/// it down.
///
/// Unmarked breaks in a file that only times its lines cannot be told from
/// held singing: only empty timestamps and known line ends are used, never
/// an estimate. Shorter breaks, and empty lines after the last sung one, are
/// left out.
List<LyricLine> lyricsWithBreaks(List<LyricLine> lines) {
  const least = Duration(seconds: 3);
  final timeline = <LyricLine>[];
  Duration? from = Duration.zero;
  for (final line in lines) {
    final time = line.time!;
    if (line.text.trim().isEmpty) {
      from ??= time;
      continue;
    }
    if (from != null && time - from >= least) {
      timeline.add(LyricLine('', from, const [], time));
    }
    timeline.add(line);
    final end = line.end;
    from = end != null && end >= time ? end : null;
  }
  return timeline;
}

/// Three dots that fill one after another over an instrumental break, and
/// breathe gently meanwhile.
class LyricGapDots extends StatelessWidget {
  const LyricGapDots({
    super.key,
    required this.start,
    required this.end,
    required this.color,
    required this.position,
    required this.breathes,
  });

  final Duration start;
  final Duration end;
  final Color color;
  final ValueListenable<Duration> position;
  final bool breathes;

  @override
  Widget build(BuildContext context) => Semantics(
    label: tr('Instrumental'),
    child: CustomPaint(
      size: const Size(2 * _GapPainter.spacing + _GapPainter.diameter, 24),
      painter: _GapPainter(start, end, color, position, breathes),
    ),
  );
}

class _GapPainter extends CustomPainter {
  _GapPainter(this.start, this.end, this.color, this.position, this.breathes)
    : super(repaint: position);

  final Duration start;
  final Duration end;
  final Color color;
  final ValueListenable<Duration> position;
  final bool breathes;

  static const diameter = 10.0;
  static const spacing = diameter + 8;
  static const _breath = 3.6;

  @override
  void paint(Canvas canvas, Size size) {
    final passed = (position.value - start).inMicroseconds / 1e6;
    final progress = (passed / ((end - start).inMicroseconds / 1e6)).clamp(
      0.0,
      1.0,
    );
    final breath = breathes ? math.sin(math.pi * passed / _breath) : 0.0;
    final radius = diameter / 2 * (1 + 0.24 * breath * breath);
    for (var dot = 0; dot < 3; dot++) {
      canvas.drawCircle(
        Offset(diameter / 2 + dot * spacing, size.height / 2),
        radius,
        Paint()
          ..color = Color.lerp(
            color.withValues(alpha: 0.25),
            color,
            (progress * 3 - dot).clamp(0.0, 1.0),
          )!,
      );
    }
  }

  @override
  bool shouldRepaint(_GapPainter old) =>
      old.start != start ||
      old.end != end ||
      old.color != color ||
      old.position != position ||
      old.breathes != breathes;
}
