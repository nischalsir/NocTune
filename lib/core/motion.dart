import 'dart:math' as math;

import 'package:flutter/animation.dart';

/// The path of a spring that is let go: from 0 it heads for 1 and settles
/// there, as a curve for an animation lasting [seconds].
///
/// [frequency] is how stiff the spring is, in radians a second: higher gets
/// there sooner. With [damping] at 1 it never passes its target; below 1 it
/// overshoots a little and comes back.
class SpringCurve extends Curve {
  const SpringCurve({
    required this.frequency,
    required this.seconds,
    this.damping = 1,
  });

  final double frequency;
  final double seconds;
  final double damping;

  @override
  double transformInternal(double t) {
    final s = t * seconds;
    if (damping >= 1) {
      return 1 - (1 + frequency * s) * math.exp(-frequency * s);
    }
    final ringing = frequency * math.sqrt(1 - damping * damping);
    final swing = damping * frequency / ringing;
    return 1 -
        math.exp(-damping * frequency * s) *
            (math.cos(ringing * s) + swing * math.sin(ringing * s));
  }
}
