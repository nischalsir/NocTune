// From Mornye (lib/widgets/home_feed/feed_button.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune:
// its own names and imports.

import 'package:flutter/material.dart';

import '../../../third_party/mornye/decorative_phase.dart';
import '../../../third_party/mornye/onboarding/onboarding_shapes.dart';
import '../../../third_party/mornye/material/expressive_pressable.dart';
import '../../../third_party/mornye/material/glyph_swap.dart';
import '../../../third_party/mornye/material/material_layer.dart';
import '../../../third_party/mornye/material/on_screen_listener.dart';

/// The round button on a large song, in the shape of the stage's: a flower
/// that fills from below and turns while the song comes in.
class FeedFlowerButton extends StatefulWidget {
  const FeedFlowerButton({
    super.key,
    required this.icon,
    required this.label,
    required this.color,
    required this.ink,
    required this.onPressed,
    this.size = 52,
    this.busy = false,
  });

  final IconData icon;
  final String label;
  final Color color;
  final Color ink;
  final VoidCallback? onPressed;
  final double size;

  /// Turns while what it asked for is on its way.
  final bool busy;

  @override
  State<FeedFlowerButton> createState() => _FeedFlowerButtonState();
}

class _FeedFlowerButtonState extends State<FeedFlowerButton> {
  final _turn = DecorativePhase(
    MotionPace.duration(const Duration(seconds: 9)),
  );
  bool _visible = true;
  bool _enabled = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _enabled =
        TickerMode.valuesOf(context).enabled &&
        MaterialMotionScope.allows(context, MaterialMotionTier.high);
    _follow();
  }

  @override
  void didUpdateWidget(FeedFlowerButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    _follow();
  }

  void _follow() {
    final turns = _enabled && _visible && widget.busy;
    turns ? _turn.start() : _turn.stop();
  }

  @override
  void dispose() {
    _turn.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => OnScreenListener(
    onChanged: (visible) {
      _visible = visible;
      _follow();
    },
    child: _button(context),
  );

  Widget _button(BuildContext context) => Semantics(
    container: true,
    button: true,
    label: widget.label,
    onTap: widget.onPressed,
    excludeSemantics: true,
    child: Tooltip(
      message: widget.label,
      child: ExpressivePressable.tracking(
        pressedScale: 0.9,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onPressed,
          child: CustomPaint(
            painter: _FlowerPainter(turn: _turn, color: widget.color),
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              child: SizedBox.square(
                dimension: widget.size,
                child: Center(
                  child: GlyphSwap(
                    value: widget.icon,
                    child: AppIcon(
                      widget.icon,
                      size: widget.size * 0.44,
                      color: widget.ink,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _FlowerPainter extends CustomPainter {
  _FlowerPainter({required this.turn, required this.color})
    : super(repaint: turn);

  final DecorativePhase turn;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final middle = size.width / 2;
    final path = placePath(
      SoftShape.cookie9.path,
      middle,
      middle,
      middle,
      turn.value * 6.283185307179586,
    );
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_FlowerPainter oldDelegate) => color != oldDelegate.color;
}
