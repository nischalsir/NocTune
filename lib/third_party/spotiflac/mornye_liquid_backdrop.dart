// Copied from SpotiFLAC-Mobile (https://github.com/zarzet/SpotiFLAC-Mobile),
// Copyright (c) 2026 zarzet, MIT licence. See LICENSE in this folder.
// Changes for NocTune: imports, app-specific hooks, and the body of a held
// lens, which the glass package draws empty.

import 'package:flutter/material.dart';
import 'package:liquid_glass_easy/liquid_glass_easy.dart';

/// A bounded package lens without a captured-screen view or a touch ticker.
class MornyeLiquidBackdrop extends StatelessWidget {
  const MornyeLiquidBackdrop({
    super.key,
    required this.borderRadius,
    required this.clarity,
    required this.blurSigma,
    required this.child,
    this.interaction = false,
    this.progress = 1,
    this.refractionDepth = 0.30,
    this.refractionWidth = 20,
    this.outlines = true,
  });

  final BorderRadius borderRadius;
  final double clarity;
  final double blurSigma;
  final Widget child;
  final bool interaction;
  final double progress;
  final double refractionDepth;
  final double refractionWidth;

  /// Whether light catches its edge.
  final bool outlines;

  @override
  Widget build(BuildContext context) {
    if (interaction && progress <= 0) return child;
    final effect = interaction ? progress : 1.0;
    return LiquidGlassLens(
      style: LiquidGlassStyle(
        shape: LiquidGlassShape.roundedRectangle(
          cornerRadius: borderRadius.topLeft.x,
          borderWidth: outlines && !interaction ? 0.75 : 0,
          lightDirection: 0,
          lightIntensity: outlines ? 0.25 * effect : 0,
          lightColor: Colors.white,
          borderType: OpticalBorder(
            ambientIntensity: outlines ? 0.05 : 0,
            lightSpread: 0.2,
          ),
        ),
        appearance: LiquidGlassAppearance(
          blur: LiquidGlassBlur(sigmaX: blurSigma, sigmaY: blurSigma),
        ),
        // Translate Figma percentages into this package's optical controls.
        // Keep color separation subtle instead of copying its contrast demo.
        refraction: LiquidGlassRefraction(
          refractionType: OpticalRefraction(
            refraction: 1.7,
            depth: refractionDepth * effect,
            refractionWidth: refractionWidth,
          ),
          chromaticAberration: 0.002 * clarity * effect,
        ),
      ),
      child: interaction
          ? CustomPaint(
              painter: _HeldGlassPainter(
                radius: borderRadius.topLeft.x,
                amount: effect,
                outlines: outlines,
              ),
              child: child,
            )
          : child,
    );
  }
}

/// NocTune: the faint light inside a lens a finger holds, brighter towards
/// its lower edge, and the fine rim around it. The values are measured from
/// Mornye's own lens on a phone.
class _HeldGlassPainter extends CustomPainter {
  const _HeldGlassPainter({
    required this.radius,
    required this.amount,
    required this.outlines,
  });

  final double radius;
  final double amount;
  final bool outlines;

  static const _stops = [0.0, 0.06, 0.18, 0.4, 0.6, 0.88, 1.0];
  static const _light = [0.13, 0.08, 0.05, 0.08, 0.10, 0.12, 0.17];

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final shape = RRect.fromRectAndRadius(rect, Radius.circular(radius));
    canvas.drawRRect(
      shape,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: _stops,
          colors: [
            for (final light in _light)
              Colors.white.withValues(alpha: light * amount),
          ],
        ).createShader(rect),
    );
    if (!outlines) return;
    canvas.drawRRect(
      shape.deflate(0.75),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.6
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(alpha: 0.16 * amount),
            Colors.white.withValues(alpha: 0.05 * amount),
            Colors.white.withValues(alpha: 0.28 * amount),
          ],
          stops: const [0, 0.5, 1],
        ).createShader(rect),
    );
    canvas.drawRRect(
      shape.deflate(0.2),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.4
        ..color = Colors.black.withValues(alpha: 0.5 * amount),
    );
  }

  @override
  bool shouldRepaint(_HeldGlassPainter old) =>
      old.radius != radius || old.amount != amount || old.outlines != outlines;
}
