import 'package:flutter/material.dart';

/// NocTune's mark, the moon with three bars, drawn so it is sharp at any
/// size and on screen in the first frame that asks for it.
abstract final class BrandMark {
  /// Width over height of the mark's box.
  static const double aspectRatio = _width / _height;

  // The app icon's strokes, in its own units.
  static const double _left = 16;
  static const double _top = 15;
  static const double _width = 64;
  static const double _height = 72;

  static final Path _moon = Path()
    ..moveTo(44.72872, 15.02245)
    ..arcToPoint(
      const Offset(78.20269, 67.09307),
      radius: const Radius.circular(36),
      largeArc: true,
      clockwise: false,
    )
    ..arcToPoint(
      const Offset(44.72872, 15.02245),
      radius: const Radius.circular(31),
      largeArc: true,
    )
    ..close();

  static final Path _bars = Path()
    ..moveTo(54, 39.6)
    ..lineTo(54, 54.4)
    ..moveTo(65, 29.6)
    ..lineTo(65, 60.4)
    ..moveTo(76, 41.6)
    ..lineTo(76, 52.4);

  /// Paints the mark [height] tall with its box's top left at [topLeft].
  /// A [blurSigma] above zero softens it, in logical pixels.
  static void paint(
    Canvas canvas,
    Offset topLeft,
    double height,
    Color color, {
    double blurSigma = 0,
  }) {
    if (height <= 0 || color.a == 0) return;
    final scale = height / _height;
    final paint = Paint()..color = color;
    if (blurSigma > 0.05) {
      paint.maskFilter = MaskFilter.blur(BlurStyle.normal, blurSigma / scale);
    }
    canvas
      ..save()
      ..translate(topLeft.dx, topLeft.dy)
      ..scale(scale)
      ..translate(-_left, -_top)
      ..drawPath(_moon, paint)
      ..drawPath(
        _bars,
        paint
          ..style = PaintingStyle.stroke
          ..strokeWidth = 7.2
          ..strokeCap = StrokeCap.round,
      )
      ..restore();
  }
}
