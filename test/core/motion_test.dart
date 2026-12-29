import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/core/motion.dart';

void main() {
  group('a spring that never overshoots', () {
    const curve = SpringCurve(frequency: 11.4, seconds: 1);

    test('starts at rest, and ends on its target', () {
      expect(curve.transform(0), 0);
      expect(curve.transform(1), 1);
      // All but there well before the end, so the end is no visible step.
      expect(curve.transform(0.999), closeTo(1, 0.001));
    });

    test('only ever moves towards its target', () {
      var before = 0.0;
      for (var i = 1; i <= 200; i++) {
        final now = curve.transform(i / 200);
        expect(now, greaterThanOrEqualTo(before));
        expect(now, lessThanOrEqualTo(1));
        before = now;
      }
    });

    test('is quick away: half way in about 150 ms, there in 600', () {
      expect(curve.transform(0.15), closeTo(0.5, 0.08));
      expect(curve.transform(0.6), greaterThan(0.99));
    });
  });

  test('a springy one passes its target a little and comes back', () {
    const curve = SpringCurve(frequency: 16.1, damping: 0.62, seconds: 0.7);

    final values = [for (var i = 0; i <= 200; i++) curve.transform(i / 200)];
    final highest = values.reduce((a, b) => a > b ? a : b);

    expect(highest, greaterThan(1.03));
    expect(highest, lessThan(1.15));
    expect(curve.transform(0.99), closeTo(1, 0.005));
  });
}
