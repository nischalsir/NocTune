import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/features/lyrics/lyrics.dart';
import 'package:noctune/third_party/mornye/lyric_gaps.dart';
import 'package:noctune/third_party/mornye/lyric_motion.dart';

Duration _s(double seconds) => Duration(milliseconds: (seconds * 1000).round());

void main() {
  group('the scroll to a line', () {
    test('starts gently, never turns back and ends in its place', () {
      const curve = LyricScrollCurve();
      expect(curve.transform(0), 0);
      expect(curve.transform(1), 1);
      expect(curve.speedAt(0), 0);
      expect(curve.transform(0.999), closeTo(1, 0.002));
      var before = 0.0;
      for (var i = 1; i <= 100; i++) {
        final now = curve.transform(i / 100);
        expect(now, greaterThanOrEqualTo(before));
        before = now;
      }
    });

    test('sets off at the speed the list already has', () {
      const curve = LyricScrollCurve(velocity: 4);
      const step = 1e-4;
      double slope(double t) =>
          (curve.transform(t + step) - curve.transform(t)) / (step * 0.55);
      expect(curve.speedAt(0), 4);
      expect(slope(0), closeTo(4, 0.05));
      expect(slope(0.3), closeTo(curve.speedAt(0.3), 0.05));
    });

    test('hurries for quick lines and glides for slow ones', () {
      expect(lyricLinePace(_s(0.5)), 0.65);
      expect(lyricLinePace(_s(2.6)), 1);
      expect(lyricLinePace(_s(20)), 1.3);
      expect(lyricLinePace(null), 1);
    });

    test('is followed later by each line further down', () {
      expect(lyricFollowing(1, 0.03), 0);
      expect(lyricFollowing(1, 0.2), greaterThan(lyricFollowing(3, 0.2)));
      expect(lyricFollowing(6, 1.2), closeTo(1, 0.01));
    });
  });

  group('a word being sung', () {
    test('rises smoothly to its place, and stays there', () {
      double lift(double at) => lyricWordLift(
        position: _s(at),
        start: _s(10),
        end: _s(10.4),
        held: false,
      );
      expect(lift(9.8), 0);
      expect(lift(10), inExclusiveRange(0, 0.5));
      expect(lift(11), 1);
      expect(lift(60), 1);
    });

    test('goes higher and glows when it is held, then settles', () {
      double lift(double at) => lyricWordLift(
        position: _s(at),
        start: _s(10),
        end: _s(13),
        held: true,
      );
      double glow(double at, {double end = 13}) =>
          lyricWordGlow(position: _s(at), start: _s(10), end: _s(end));
      expect(lift(12), greaterThan(1.5));
      expect(lift(13), closeTo(1, 0.01));
      expect(glow(12), greaterThan(0.9));
      expect(glow(13.6), 0);
      // A short word never glows.
      expect(glow(10.3, end: 10.5), 0);
    });
  });

  group('instrumental breaks', () {
    List<(String, Duration, Duration?)> rows(String file) => [
      for (final line in lyricsWithBreaks(parseLyrics(file)!.lines))
        (line.text, line.time!, line.end),
    ];

    test('get a row where the file marks one of three seconds or more', () {
      expect(
        rows(
          '[00:05.00]One\n[00:08.00]\n[00:20.00]Two\n[00:22.00]\n'
          '[00:24.00]Three\n[00:30.00]',
        ),
        [
          ('', Duration.zero, _s(5)),
          ('One', _s(5), null),
          ('', _s(8), _s(20)),
          // Two seconds is a breath, and nothing follows the last line.
          ('Two', _s(20), null),
          ('Three', _s(24), null),
        ],
      );
    });

    test('are never guessed from a long time between two lines', () {
      expect(rows('[00:01.00]One\n[01:00.00]Two'), [
        ('One', _s(1), null),
        ('Two', _s(60), null),
      ]);
    });
  });
}
