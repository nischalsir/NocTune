// From Mornye (lib/models/lock_player_look.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE and COPYING. Changed for NocTune:
// phones only, without moving covers.

import 'package:flutter/foundation.dart';

/// The looks of the lock screen player.
enum LockPlayerStyle {
  /// The time, large, with the cover seen through it.
  clock,

  /// The whole cover, with the song running along its edge.
  cover,

  /// The line being sung, large.
  lyrics;

  static LockPlayerStyle parse(Object? name) =>
      values.asNameMap()[name] ?? clock;
}

/// What the person set for the lock screen player.
@immutable
class LockPlayerLook {
  const LockPlayerLook({
    this.enabled = false,
    this.style = LockPlayerStyle.clock,
    this.whilePaused = false,
    this.swipeSkips = true,
  });

  factory LockPlayerLook.fromJson(Map<String, dynamic> json) {
    const usual = LockPlayerLook();
    bool flag(String key, bool or) => switch (json[key]) {
      final bool value => value,
      _ => or,
    };
    return LockPlayerLook(
      enabled: flag('enabled', usual.enabled),
      style: LockPlayerStyle.parse(json['style']),
      whilePaused: flag('whilePaused', usual.whilePaused),
      swipeSkips: flag('swipeSkips', usual.swipeSkips),
    );
  }

  final bool enabled;
  final LockPlayerStyle style;

  /// Also shows while the song is paused.
  final bool whilePaused;

  /// A swipe to the side goes to another song.
  final bool swipeSkips;

  LockPlayerLook copyWith({
    bool? enabled,
    LockPlayerStyle? style,
    bool? whilePaused,
    bool? swipeSkips,
  }) => LockPlayerLook(
    enabled: enabled ?? this.enabled,
    style: style ?? this.style,
    whilePaused: whilePaused ?? this.whilePaused,
    swipeSkips: swipeSkips ?? this.swipeSkips,
  );

  Map<String, dynamic> toJson() => {
    'enabled': enabled,
    'style': style.name,
    'whilePaused': whilePaused,
    'swipeSkips': swipeSkips,
  };

  @override
  bool operator ==(Object other) =>
      other is LockPlayerLook &&
      other.enabled == enabled &&
      other.style == style &&
      other.whilePaused == whilePaused &&
      other.swipeSkips == swipeSkips;

  @override
  int get hashCode => Object.hash(enabled, style, whilePaused, swipeSkips);
}
