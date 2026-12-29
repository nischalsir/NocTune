// From Mornye (lib/widgets/lyric_scroll_motion.dart and
// lib/utils/synced_lyrics_scroll.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder. Changed for NocTune:
// only the curves and envelopes, as plain functions.

import 'dart:math' as math;

import 'package:flutter/animation.dart';
import 'package:flutter/physics.dart';

/// How long the lyrics take to scroll to a new line, at the usual pace.
const kLyricScrollTime = Duration(milliseconds: 550);

/// How long a line change eases the brightness, size and blur of the lines
/// around it.
const kLyricEmphasis = Duration(milliseconds: 420);

/// The scroll to a new line. It starts from rest with no acceleration either
/// and settles without overshoot. A plain critically damped spring
/// accelerates hardest on its first frame, which read as a jerk, above all
/// when that frame was late; this one arrives just as soon.
///
/// [velocity] is the speed it already has when it sets off, in distances a
/// second, so a scroll that replaces one under way carries on from it.
class LyricScrollCurve extends Curve {
  const LyricScrollCurve({this.velocity = 0});

  final double velocity;

  static const _rate = 20.0;
  static const _seconds = 0.55;

  @override
  double transformInternal(double t) {
    final s = t * _seconds;
    const bend = _rate * _rate / 2;
    return 1 -
        math.exp(-_rate * s) *
            (1 + (_rate - velocity) * s + (bend - _rate * velocity) * s * s);
  }

  /// How fast it moves at [t], in distances a second.
  double speedAt(double t) {
    final s = t * _seconds;
    const bend = _rate * _rate / 2;
    return math.exp(-_rate * s) *
        (velocity +
            _rate * velocity * s +
            _rate * (bend - _rate * velocity) * s * s);
  }
}

// Softer than the scroll, so later rows keep trailing it.
final _following = SpringSimulation(
  SpringDescription.withDampingRatio(mass: 1, stiffness: 121, ratio: 0.85),
  0,
  1,
  0,
);

/// How much of a scroll the line [rows] below the new one has followed
/// [seconds] after it began: each sets off a little after the one above.
double lyricFollowing(int rows, double seconds) {
  final since = seconds - rows.clamp(1, 6) * 0.035;
  return since <= 0 ? 0 : _following.x(since);
}

/// How long the move to a line takes, relative to the usual one, given how
/// long the line is [shown]: quick phrases hurry in, slow songs glide.
double lyricLinePace(Duration? shown) => shown == null
    ? 1
    : (shown.inMilliseconds / 2600).clamp(0.65, 1.3).toDouble();

double _ease(double value) {
  final t = value.clamp(0.0, 1.0);
  return t * t * (3 - 2 * t);
}

/// How far a word sung from [start] to [end] is raised, relative to its
/// place once sung. It starts gently before the colour sweep, whatever the
/// word's length: fast syllables must not snap upwards. A word that is
/// [held] rises further, then settles back to 1.
double lyricWordLift({
  required Duration position,
  required Duration start,
  required Duration end,
  required bool held,
}) {
  final elapsed = (position - start).inMicroseconds / 1000;
  final duration = (end - start).inMicroseconds / 1000;
  final lift = _ease((elapsed + 180) / 720);
  final strength = held ? ((duration - 1000) / 1500).clamp(0.0, 1.0) : 0.0;
  if (strength == 0) return lift;
  final rise = _ease((elapsed - 400) / math.min(1200, (duration - 400) * 0.6));
  final settle = _ease((duration - elapsed) / 600);
  return lift + 1.3 * strength * rise * settle;
}

/// Glow strength from 0 to 1 for a word held for a long time. Short words
/// never glow; a held word brightens while it is sung, then fades shortly
/// after its end instead of switching off with the sweep.
double lyricWordGlow({
  required Duration position,
  required Duration start,
  required Duration end,
}) {
  final duration = (end - start).inMicroseconds / 1000;
  final strength = ((duration - 900) / 1100).clamp(0.0, 1.0);
  if (strength == 0) return 0;
  final elapsed = (position - start).inMicroseconds / 1000;
  final rise = _ease((elapsed - 250) / math.min(900, duration * 0.5));
  final fade = _ease((duration + 500 - elapsed) / 500);
  return strength * rise * fade;
}
