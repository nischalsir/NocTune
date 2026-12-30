// From Mornye (lib/services/listening_chart.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in lib/third_party/mornye. Changed for NocTune:
// read from NocTune's play log.

import 'dart:math' as math;

import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../third_party/mornye/rewind/rewind_history.dart';
import '../../rewind/rewind.dart';

/// A calendar day as a number, so days can be counted without time zones or
/// daylight saving time in the way.
int calendarDay(DateTime date) =>
    DateTime.utc(date.year, date.month, date.day).millisecondsSinceEpoch ~/
    Duration.millisecondsPerDay;

DateTime calendarDate(int day) {
  final date = DateTime.fromMillisecondsSinceEpoch(
    day * Duration.millisecondsPerDay,
    isUtc: true,
  );
  return DateTime(date.year, date.month, date.day);
}

/// What a [ListeningWindow] covers.
enum ListeningSpan { week, thirtyDays, month, year }

/// The stretch of days a listening chart shows, cut into one bar per day, or
/// per month for a year.
@immutable
class ListeningWindow {
  const ListeningWindow._(this.span, this.start, this.end);

  /// The seven days up to [last].
  ListeningWindow.week(DateTime last) : this._days(ListeningSpan.week, 7, last);

  /// The thirty days up to [last].
  ListeningWindow.thirtyDays(DateTime last)
    : this._days(ListeningSpan.thirtyDays, 30, last);

  ListeningWindow._days(ListeningSpan span, int days, DateTime last)
    : this._(
        span,
        DateTime(last.year, last.month, last.day - days + 1),
        DateTime(last.year, last.month, last.day + 1),
      );

  ListeningWindow.month(int year, int month)
    : this._(
        ListeningSpan.month,
        DateTime(year, month),
        DateTime(year, month + 1),
      );

  ListeningWindow.year(int year)
    : this._(ListeningSpan.year, DateTime(year), DateTime(year + 1));

  final ListeningSpan span;

  /// The first day.
  final DateTime start;

  /// The day after the last one.
  final DateTime end;

  bool get byMonth => span == ListeningSpan.year;

  int get days => calendarDay(end) - calendarDay(start);

  int get bars => byMonth ? 12 : days;

  /// The days of one bar.
  ({DateTime start, DateTime end}) bar(int index) => byMonth
      ? (
          start: DateTime(start.year, index + 1),
          end: DateTime(start.year, index + 2),
        )
      : (
          start: DateTime(start.year, start.month, start.day + index),
          end: DateTime(start.year, start.month, start.day + index + 1),
        );

  /// The bar [date] falls in. It is outside the window below 0 and from
  /// [bars] on.
  int barOf(DateTime date) => byMonth
      ? (date.year - start.year) * 12 + date.month - 1
      : calendarDay(date) - calendarDay(start);

  bool contains(DateTime date) => !date.isBefore(start) && date.isBefore(end);

  /// The window [by] of its own lengths later, or earlier below 0.
  ListeningWindow step(int by) => switch (span) {
    ListeningSpan.month => ListeningWindow.month(start.year, start.month + by),
    ListeningSpan.year => ListeningWindow.year(start.year + by),
    _ => ListeningWindow._(
      span,
      DateTime(start.year, start.month, start.day + days * by),
      DateTime(end.year, end.month, end.day + days * by),
    ),
  };

  /// The next window. Seven or thirty days never run past [today].
  ListeningWindow later(DateTime today) {
    final next = step(1);
    final endsToday =
        (span == ListeningSpan.week || span == ListeningSpan.thirtyDays) &&
        next.contains(today);
    return endsToday ? ListeningWindow._days(span, days, today) : next;
  }

  /// What the total is compared with: the window before this one. A month or
  /// a year that is still going on [today] is compared with as many days of
  /// the one before, so its first days do not read as a drop.
  ({DateTime start, DateTime end}) before(DateTime today) {
    final previous = step(-1);
    if (!goesOn(today)) return (start: previous.start, end: previous.end);
    final end = byMonth
        ? DateTime(previous.start.year, today.month, today.day + 1)
        : DateTime(previous.start.year, previous.start.month, today.day + 1);
    return (
      start: previous.start,
      end: end.isAfter(previous.end) ? previous.end : end,
    );
  }

  /// Whether this is a month or a year with days still to come [today].
  bool goesOn(DateTime today) =>
      (span == ListeningSpan.month || byMonth) &&
      contains(today) &&
      calendarDay(today) + 1 < calendarDay(end);

  @override
  bool operator ==(Object other) =>
      other is ListeningWindow &&
      other.span == span &&
      other.start == start &&
      other.end == end;

  @override
  int get hashCode => Object.hash(span, start, end);
}

/// One [window] of the listening record, with what its chart needs.
class ListeningChart {
  ListeningChart({
    required this.window,
    required this.summary,
    this.mostPlayed = const {},
    this.beforeMilliseconds,
    this.firstDay,
    this.hasRewind = false,
  });

  final ListeningWindow window;
  final ListeningSummary summary;

  /// The song heard longest in each bar that has one.
  final Map<int, ListeningTrack> mostPlayed;

  /// The time listened in [ListeningWindow.before], or null when the record
  /// does not reach back that far and a comparison would be unfair.
  final int? beforeMilliseconds;

  /// The first day with music of the whole record, or null when it is empty.
  final DateTime? firstDay;

  /// Whether a recent period has enough music for a Rewind.
  final bool hasRewind;

  /// Time listened by [calendarDay].
  late final Map<int, int> days = {
    for (final MapEntry(:key, :value) in summary.days.entries)
      calendarDay(DateTime.parse(key)): value,
  };

  /// Time listened by bar.
  late final List<int> bars = () {
    final bars = List.filled(window.bars, 0);
    for (final MapEntry(:key, :value) in days.entries) {
      final bar = window.barOf(calendarDate(key));
      if (bar >= 0 && bar < bars.length) bars[bar] += value;
    }
    return bars;
  }();

  late final int longestBar = bars.fold(0, math.max);
}

/// The chart of [window], from every day of the record.
ListeningChart listeningChartOf(
  List<ListeningDayRow> rows,
  ListeningWindow window,
  DateTime today,
) {
  final heard = [
    for (final row in rows)
      if (row.milliseconds > 0) row,
  ];
  final shown = listeningRowsWithin(heard, window.start, window.end).toList();
  final songs = <int, Map<ListeningTrack, int>>{};
  for (final row in shown) {
    final bar = songs[window.barOf(DateTime.parse(row.day))] ??= {};
    bar[row.track] = (bar[row.track] ?? 0) + row.milliseconds;
  }
  final firstDay = heard.isEmpty ? null : DateTime.parse(heard.first.day);
  final before = window.before(today);
  return ListeningChart(
    window: window,
    summary: ListeningSummary.of(shown),
    mostPlayed: {
      for (final MapEntry(key: bar, value: heard) in songs.entries)
        bar: heard.entries.reduce((a, b) => b.value > a.value ? b : a).key,
    },
    beforeMilliseconds: firstDay == null || firstDay.isAfter(before.start)
        ? null
        : listeningRowsWithin(
            heard,
            before.start,
            before.end,
          ).fold(0, (sum, row) => sum! + row.milliseconds),
    firstDay: firstDay,
    hasRewind: listeningRewindHasStory(
      heard,
      ListeningRewindRange.of(ListeningRewindPeriod.halfYear, today),
    ),
  );
}

/// A window of the record as the page's chart shows it.
final listeningChartProvider = FutureProvider.autoDispose
    .family<ListeningChart, ListeningWindow>(
      (ref, window) async => listeningChartOf(
        await ref.watch(listeningDaysProvider.future),
        window,
        DateTime.now(),
      ),
    );

/// The songs and artists of a day or a month chosen in the chart.
final listeningBarProvider = FutureProvider.autoDispose
    .family<ListeningSummary, ({DateTime start, DateTime end})>(
      (ref, bar) async => ListeningSummary.of(
        listeningRowsWithin(
          await ref.watch(listeningDaysProvider.future),
          bar.start,
          bar.end,
        ),
      ),
    );
