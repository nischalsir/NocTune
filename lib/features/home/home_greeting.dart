// From Mornye (lib/utils/home_greeting.dart and lib/utils/arrival_day.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune: its own
// words.

import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show DateFormat, toBeginningOfSentenceCase;

import '../../core/tr.dart';

/// Picked once per launch: the greeting holds still while browsing and
/// changes the next time the app opens.
final int _sessionVariant = Random().nextInt(1 << 16);

/// The hours the morning, afternoon, evening and night start at.
const _greetingHours = [5, 12, 17, 21];

/// The hour the current part of the day started at, read again when the next
/// one starts and when the app returns, so an open Home never greets late.
final greetingHourProvider = Provider<int>((ref) {
  final now = DateTime.now();
  final hour = _greetingHours.lastWhere(
    (start) => start <= now.hour,
    orElse: () => _greetingHours.last,
  );
  // A test would wait for the timer.
  if (Platform.environment.containsKey('FLUTTER_TEST')) return hour;
  final next = DateTime(
    now.year,
    now.month,
    now.day,
    _greetingHours.firstWhere(
      (start) => start > now.hour,
      orElse: () => 24 + _greetingHours.first,
    ),
  );
  final turns = Timer(
    next.difference(now) + const Duration(seconds: 1),
    ref.invalidateSelf,
  );
  // A sleeping phone holds the timer back: the return reads the time too.
  final returns = AppLifecycleListener(onResume: ref.invalidateSelf);
  ref.onDispose(() {
    turns.cancel();
    returns.dispose();
  });
  return hour;
});

/// Home's greeting at [hour], addressed by the profile's first name when one
/// is set.
String homeGreeting({required int hour, String name = '', int? variant}) {
  final options = switch (hour) {
    >= 5 && < 12 => [
      tr('Good morning'),
      tr('Rise and shine'),
      tr('Fresh start'),
    ],
    >= 12 && < 17 => [
      tr('Good afternoon'),
      tr('Afternoon groove'),
      tr('Keep the vibe going'),
    ],
    >= 17 && < 21 => [
      tr('Good evening'),
      tr('Time to unwind'),
      tr('Golden hour'),
    ],
    _ => [tr('Good night'), tr('Late-night session'), tr('Quiet hours')],
  };
  final phrase = options[(variant ?? _sessionVariant) % options.length];
  final trimmed = name.trim();
  if (trimmed.isEmpty) return phrase;
  // A full name reads stiff in a headline.
  return tr('{greeting}, {name}', {
    'greeting': phrase,
    'name': trimmed.split(RegExp(r'\s+')).first,
  });
}

/// When a song arrived, as short as it stays clear: today, yesterday, the
/// day of the week for the last seven, then its month.
String arrivalDay(DateTime at, {DateTime? now}) {
  final day = at.toLocal();
  final today = now ?? DateTime.now();
  // Calendar days, so late yesterday is not today.
  final days = DateTime.utc(
    today.year,
    today.month,
    today.day,
  ).difference(DateTime.utc(day.year, day.month, day.day)).inDays;
  String named(DateFormat format) =>
      toBeginningOfSentenceCase(format.format(day));
  return switch (days) {
    <= 0 => tr('Today'),
    1 => tr('Yesterday'),
    < 7 => named(DateFormat('cccc', dateLanguage)),
    _ when day.year == today.year => named(DateFormat('LLLL', dateLanguage)),
    _ => named(DateFormat.yMMMM(dateLanguage)),
  };
}
