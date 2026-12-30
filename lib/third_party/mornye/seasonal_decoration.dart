// From Mornye (lib/utils/seasonal_decoration.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder. Changed for NocTune:
// it snows until 7 January.

import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/kept_options.dart';

/// Whether it snows in the winter holidays, unless it is switched off.
const holidaySnowOption = KeptOption('holiday_snow', true);

/// Whether the winter holiday snow falls on [day]: from 15 December over New
/// Year to 7 January, by the device's own calendar.
bool winterHolidayOn(DateTime day) => switch (day.month) {
  DateTime.december => day.day >= 15,
  DateTime.january => day.day <= 7,
  _ => false,
};

/// Today, read again when the day turns and when the app returns, so the
/// season starts and ends on its own. A test run stays out of season unless
/// a case gives it a date.
final seasonalTodayProvider = Provider<DateTime>((ref) {
  if (Platform.environment.containsKey('FLUTTER_TEST')) {
    return DateTime(2000, DateTime.june);
  }
  final now = DateTime.now();
  final midnight = DateTime(now.year, now.month, now.day + 1);
  final turns = Timer(
    midnight.difference(now) + const Duration(seconds: 1),
    ref.invalidateSelf,
  );
  // A sleeping phone holds the timer back: the return reads the day too.
  final returns = AppLifecycleListener(onResume: ref.invalidateSelf);
  ref.onDispose(() {
    turns.cancel();
    returns.dispose();
  });
  return now;
});

/// Whether the holiday snow is in season: its switch shows only then.
final holidaySeasonProvider = Provider<bool>(
  (ref) => winterHolidayOn(ref.watch(seasonalTodayProvider)),
);

/// Whether the holiday snow falls: in season and not switched off.
final holidayDecorationProvider = Provider<bool>(
  (ref) =>
      ref.watch(holidaySeasonProvider) &&
      ref.watch(
        keptOptionsProvider.select((kept) => kept.of(holidaySnowOption)),
      ),
);
