// From Mornye (lib/widgets/sleep_timer/sleep_timer_reading.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder's parent. Changed for NocTune:
// its own names and imports.

import 'package:flutter/material.dart';

import '../../../core/tr.dart';
import '../../../features/playback/player_host.dart';
import 'sleep_flower.dart';

/// The minutes the flower shows for an item that ends the timer: its whole
/// length opens every petal, and they fold at most once a minute.
double sleepFlowerMinutesOf(({Duration left, Duration total})? rest) {
  if (rest == null) return 60;
  final steps = (rest.total.inSeconds / 60).ceil().clamp(1, 12);
  final share = rest.left.inMicroseconds / rest.total.inMicroseconds;
  return 60 * (share * steps).ceil() / steps;
}

/// "11:47 PM", in the clock the system uses.
String sleepTimerClock(BuildContext context, DateTime time) =>
    MaterialLocalizations.of(context).formatTimeOfDay(
      TimeOfDay.fromDateTime(time),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );

/// What the sleep timer shows around its flower: the player's own values, or
/// the minutes a hand that still turns it is at.
class SleepTimerReading {
  const SleepTimerReading(this.player, {this.turned, this.rest});

  final MusicPlayerController player;
  final int? turned;

  /// [playerSleepRestProvider]'s value.
  final ({Duration left, Duration total})? rest;

  bool get runs => player.sleepTimerMode != SleepTimerMode.off;

  /// Null without a timed one.
  int? get minutesLeft {
    final end = player.sleepTimerEndsAt;
    return end == null ? null : (sleepTimerLeft(end).inSeconds / 60).ceil();
  }

  double get petals {
    if (turned case final turned?) return turned.toDouble();
    final end = player.sleepTimerEndsAt;
    if (end != null) return sleepTimerLeft(end).inSeconds / 60;
    return runs ? sleepFlowerMinutesOf(rest) : 0;
  }

  /// The middle of the flower.
  ({String number, String unit}) get words {
    if (turned case final turned?) {
      return (
        number: '$turned',
        unit: tr('{minutes, plural, =1{minute} other{minutes}}', {'minutes': turned}),
      );
    }
    final end = player.sleepTimerEndsAt;
    final left = end != null ? sleepTimerLeft(end) : rest?.left;
    if (!runs || left == null) {
      return (number: '0', unit: tr('off'));
    }
    if (end != null && left > const Duration(minutes: 1)) {
      return (
        number: '${left.inMinutes}',
        unit: tr('{minutes, plural, =1{minute} other{minutes}}', {'minutes': left.inMinutes}),
      );
    }
    return (
      number: formatPlayerClock(left.inSeconds),
      unit: tr('left'),
    );
  }

  /// "Music stops at 11:47 PM", null without a time to stop at.
  String? stopsAt(BuildContext context) {
    final end = turned == null
        ? player.sleepTimerEndsAt
        : DateTime.now().add(Duration(minutes: turned!));
    if (end == null) return null;
    final time = sleepTimerClock(context, end);
    return tr('Music stops at {time}', {'time': time});
  }

  /// The choice a step of five minutes up or down leads to; 0 turns the
  /// timer off.
  static int step(int minutes, int petals) {
    final next = petals > 0
        ? minutes ~/ 5 + petals
        : (minutes + 4) ~/ 5 + petals;
    return (next * 5).clamp(0, sleepFlowerMaxMinutes);
  }
}
