// From Mornye (lib/screens/listening_statistics/listening_words.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in lib/third_party/mornye. Changed for NocTune:
// its own names and imports.

import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';

import '../../../core/tr.dart';
import '../../../third_party/mornye/rewind/rewind_history.dart';
import 'listening_chart.dart';

/// Listening time as "38 min", "2 h 46 min" or, under a minute, its seconds.
String listeningTime(int milliseconds) {
  if (milliseconds >= 1000 && milliseconds < 60000) {
    return tr('{count, plural, =1{1 second} other{{count} seconds}}', {
      'count': milliseconds ~/ 1000,
    });
  }
  final minutes = (milliseconds / 60000).round();
  return minutes < 60
      ? tr('{minutes} min', {'minutes': minutes})
      : tr('{hours} h {minutes} min', {
          'hours': minutes ~/ 60,
          'minutes': minutes % 60,
        });
}

/// What the listening statistics say about their days, in the language of
/// the page and as seen from [today].
class ListeningWords {
  ListeningWords.of(BuildContext context, this.today) : _locale = dateLanguage;

  final DateTime today;
  final String _locale;

  static final _formats = <(String, String), DateFormat>{};

  String format(String skeleton, DateTime date) =>
      (_formats[(_locale, skeleton)] ??= DateFormat(
        skeleton,
        _locale,
      )).format(date);

  String time(int milliseconds) => listeningTime(milliseconds);

  String artist(ListeningTrack track) =>
      track.artist.trim().isEmpty ? tr('Unknown Artist') : track.artist;

  /// A bar in words: "Thursday, 24 December", "Today" or "July".
  String bar(ListeningWindow window, int bar, {bool short = false}) {
    final date = window.bar(bar).start;
    if (window.byMonth) return format('LLLL', date);
    if (calendarDay(date) == calendarDay(today)) return tr('Today');
    final year = date.year == today.year ? '' : 'y';
    return format('${year}MMMM${short ? '' : 'EEEE'}d', date);
  }

  /// The bars [from] to [to] in words: a bar's own name, "Tuesday to today",
  /// "9 Dec to 18 Dec" or "March to July".
  String span(ListeningWindow window, int from, int to, {bool short = false}) {
    if (from == to) return bar(window, from, short: short);
    final first = window.bar(from).start;
    final last = window.bar(to).start;
    if (window.byMonth) {
      return tr('{from} to {to}', {
        'from': format('LLLL', first),
        'to': format('LLLL', last),
      });
    }
    if (window.span == ListeningSpan.week && !short) {
      final weekday = format('EEEE', first);
      return calendarDay(last) == calendarDay(today)
          ? tr('{from} to today', {'from': weekday})
          : tr('{from} to {to}', {'from': weekday, 'to': format('EEEE', last)});
    }
    return tr('{from} to {to}', {
      'from': format('MMMd', first),
      'to': format(last.year == today.year ? 'MMMd' : 'yMMMd', last),
    });
  }

  String window(ListeningWindow window) {
    switch (window.span) {
      case ListeningSpan.month:
        return format('yMMMM', window.start);
      case ListeningSpan.year:
        return window.start.year == today.year
            ? tr('This year')
            : '${window.start.year}';
      case ListeningSpan.week || ListeningSpan.thirtyDays:
        if (window.contains(DateTime(today.year, today.month, today.day))) {
          return tr('Last {days} days', {'days': window.days});
        }
        final last = window.bar(window.bars - 1).start;
        final form = last.year == today.year ? 'MMMd' : 'yMMMd';
        return '${format(form, window.start)} – ${format(form, last)}';
    }
  }

  /// How the window compares with the one before, or null without one.
  String? comparison(ListeningChart chart) {
    final before = chart.beforeMilliseconds;
    if (before == null || before == 0) return null;
    final window = chart.window;
    final change = chart.summary.milliseconds - before;
    if (change.abs() < math.max(60000, before * .02)) {
      return tr('About the same as before');
    }
    final more = change > 0;
    final time = listeningTime(change.abs());
    final goesOn = window.goesOn(today);
    return switch (window.span) {
      ListeningSpan.month when goesOn =>
        more
            ? tr('{time} more than by this day last month', {'time': time})
            : tr('{time} less than by this day last month', {'time': time}),
      ListeningSpan.month =>
        more
            ? tr('{time} more than the month before', {'time': time})
            : tr('{time} less than the month before', {'time': time}),
      ListeningSpan.year when goesOn =>
        more
            ? tr('{time} more than by this day last year', {'time': time})
            : tr('{time} less than by this day last year', {'time': time}),
      ListeningSpan.year =>
        more
            ? tr('{time} more than the year before', {'time': time})
            : tr('{time} less than the year before', {'time': time}),
      _ =>
        more
            ? tr('{time} more than the {days} days before', {
                'time': time,
                'days': window.days,
              })
            : tr('{time} less than the {days} days before', {
                'time': time,
                'days': window.days,
              }),
    };
  }

  String totals(ListeningSummary summary) => tr(
    '{plays, plural, =1{1 play} other{{plays} plays}} · {tracks, plural, =1{1 song} other{{tracks} songs}} · {days, plural, =1{1 active day} other{{days} active days}}',
    {
      'plays': summary.plays,
      'tracks': summary.tracks.length,
      'days': summary.days.length,
    },
  );

  /// The line under the time of a whole window: the comparison, else what
  /// else there is to say about it.
  String details(ListeningChart chart) => chart.summary.milliseconds == 0
      ? tr('No music')
      : comparison(chart) ??
            (chart.firstDay!.isAfter(
                  DateTime(today.year, today.month, today.day - 1),
                )
                ? tr('Your first day')
                : totals(chart.summary));

  /// The line under the time of a chosen bar or span, led by [song].
  String mostly(ListeningTrack? song) => song == null
      ? tr('No music')
      : tr('Mostly {title} by {artist}', {
          'title': song.title,
          'artist': artist(song),
        });
}
