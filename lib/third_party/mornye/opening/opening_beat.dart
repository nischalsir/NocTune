// From Mornye (lib/widgets/opening/opening_beat.dart and
// lib/screens/onboarding/onboarding_motion.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder's parent. Changed for NocTune:
// it plays the bars of NocTune's own icon, in the colours of the chosen one.

import 'dart:ui';

import '../app_icon/app_icon_variant.dart';

double segment(double t, double a, double b) =>
    ((t - a) / (b - a)).clamp(0.0, 1.0);

double smooth(double x) {
  final t = x.clamp(0.0, 1.0);
  return t * t * (3 - 2 * t);
}

double mix(double a, double b, double t) => a + (b - a) * t;

/// How far the three bars beside the moon reach beyond their rest at both
/// ends, in the units of the app's icon: the outer two and the middle one.
typedef MarkReach = ({double left, double right, double middle});

/// The bars of the mark while the app loads. The same beat as Android's
/// splash screen, `res/drawable/opening_mark_playing.xml`.
abstract final class OpeningBeat {
  /// Seconds until the beat starts over.
  static const length = 1.8;

  static const left = [
    (0.0, 0.0),
    (0.3, 7.5),
    (0.6, -3.0),
    (0.9, 5.5),
    (1.2, -1.5),
    (1.5, 8.0),
    (1.8, 0.0),
  ];
  static const right = [
    (0.0, 0.0),
    (0.15, -2.5),
    (0.45, 6.5),
    (0.75, -1.0),
    (1.05, 8.0),
    (1.35, -3.0),
    (1.65, 5.0),
    (1.8, 0.0),
  ];
  static const middle = [
    (0.0, 0.0),
    (0.3, 3.0),
    (0.6, -1.0),
    (0.9, 2.4),
    (1.2, -0.6),
    (1.5, 3.2),
    (1.8, 0.0),
  ];

  static MarkReach at(double seconds, [double strength = 1]) {
    final t = seconds % length;
    return (
      left: _of(left, t) * strength,
      right: _of(right, t) * strength,
      middle: _of(middle, t) * strength,
    );
  }

  static double _of(List<(double, double)> keys, double t) {
    for (var i = 1; i < keys.length; i++) {
      final (end, to) = keys[i];
      if (t > end) continue;
      final (start, from) = keys[i - 1];
      return mix(from, to, smooth((t - start) / (end - start)));
    }
    return 0;
  }
}

/// The app's icon, as `tool/generate_app_icon.dart` draws it in a box of 100.
class OpeningMark {
  const OpeningMark(this.icon);

  /// Whose colours it has.
  final AppIconVariant icon;

  /// The field of the first screen: the top of the icon's own background.
  Color get field => icon.top;

  /// The moon is this tall.
  static const _height = 72.0;

  static final _crescent = Path.combine(
    PathOperation.difference,
    Path()..addOval(Rect.fromCircle(center: const Offset(46, 51), radius: 36)),
    Path()..addOval(Rect.fromCircle(center: const Offset(60, 42), radius: 31)),
  );

  /// Paints the moon [height] tall with its bars at [reach], as far in the
  /// colour of [tint] as it says.
  void paint(
    Canvas canvas,
    Offset center,
    double height,
    double opacity,
    MarkReach reach, {
    (Color, double)? tint,
  }) {
    if (height <= 0 || opacity <= 0) return;
    Color tone(Color own) {
      final color = tint == null ? own : Color.lerp(own, tint.$1, tint.$2)!;
      return color.withValues(alpha: color.a * opacity);
    }

    final bars = Paint()..color = tone(icon.bars);
    canvas
      ..save()
      ..translate(center.dx, center.dy)
      ..scale(height / _height)
      ..translate(-50, -50)
      ..drawPath(_crescent, Paint()..color = tone(icon.moon));
    for (final (x, top, bottom, by) in [
      (54.0, 36.0, 58.0, reach.left),
      (65.0, 26.0, 64.0, reach.middle),
      (76.0, 38.0, 56.0, reach.right),
    ]) {
      canvas.drawRRect(
        RRect.fromLTRBR(
          x - 3.6,
          top - by,
          x + 3.6,
          bottom + by,
          const Radius.circular(3.6),
        ),
        bars,
      );
    }
    canvas.restore();
  }

  /// The icon's background in [tile], with its glow in the corner.
  void paintTile(Canvas canvas, RRect tile, double opacity) {
    if (opacity <= 0) return;
    final box = tile.outerRect;
    canvas
      ..drawRRect(
        tile,
        Paint()
          ..shader = Gradient.linear(box.topLeft, box.bottomRight, [
            field.withValues(alpha: opacity),
            icon.bottom.withValues(alpha: opacity),
          ]),
      )
      ..drawRRect(
        tile,
        Paint()
          ..shader = Gradient.radial(
            box.center + Offset(box.width * .45, box.height * .45),
            box.shortestSide * .9,
            [
              icon.bars.withValues(alpha: icon.glow * opacity),
              icon.bars.withValues(alpha: 0),
            ],
          ),
      );
  }
}
