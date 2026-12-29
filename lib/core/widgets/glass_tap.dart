import 'package:flutter/material.dart';

import '../../third_party/mornye/glass_press.dart';

/// Makes a piece of glass a button: it swells and lights up under the
/// finger. [radius] is that of the glass.
class GlassTap extends StatelessWidget {
  const GlassTap({
    super.key,
    this.radius = 22,
    required this.label,
    required this.onTap,
    required this.child,
  });

  final double radius;
  final String label;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: label,
    excludeFromSemantics: true,
    child: Semantics(
      button: true,
      label: label,
      child: MornyeGlassPress(
        radius: radius,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: ExcludeSemantics(child: child),
        ),
      ),
    ),
  );
}
