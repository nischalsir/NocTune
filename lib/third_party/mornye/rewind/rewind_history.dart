// From Mornye (lib/services/listening_rewind.dart and
// lib/services/listening_statistics.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in the folder above. Changed for NocTune:
// read from the daily rows of the play history, without SQL of its own.

import '../artist_names.dart';

String listeningDay(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-'
    '${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';

class ListeningTrack {
  const ListeningTrack({
    required this.key,
    required this.title,
    required this.artist,
    required this.album,
    this.artwork,
    this.online,
  });

  /// The song's id in the library; below zero for a song from the internet.
  final int key;

  /// Where a song from the internet is: its source and its id there.
  final String? online;
  final String title;
  final String artist;
  final String album;
  final String? artwork;
}

class ListeningTotal {
  const ListeningTotal(this.track, this.milliseconds, this.plays);

  final ListeningTrack track;
  final int milliseconds;
  final int plays;
}

class ListeningSummary {
  const ListeningSummary({
    this.milliseconds = 0,
    this.plays = 0,
    this.tracks = const [],
    this.artists = const {},
    this.days = const {},
  });

  final int milliseconds;
  final int plays;
  final List<ListeningTotal> tracks;
  final Map<String, int> artists;
  final Map<String, int> days;

  static final Expando<Map<String, String>> _artistArtworkCache =
      Expando<Map<String, String>>('ListeningSummary.artistArtwork');

  Map<String, String> get artistArtwork {
    final cached = _artistArtworkCache[this];
    if (cached != null) return cached;
    final artwork = <String, String>{};
    final listeningTime = <String, int>{};
    for (final total in tracks) {
      final cover = total.track.artwork;
      if (cover == null) continue;
      for (final artist in splitArtistNames(total.track.artist)) {
        if (listeningTime.containsKey(artist) &&
            total.milliseconds <= listeningTime[artist]!) {
          continue;
        }
        artwork[artist] = cover;
        listeningTime[artist] = total.milliseconds;
      }
    }
    _artistArtworkCache[this] = artwork;
    return artwork;
  }

  factory ListeningSummary.of(Iterable<ListeningDayRow> rows) {
    final tracks = <int, ListeningTotal>{};
    final artists = <String, int>{};
    final days = <String, int>{};
    var milliseconds = 0;
    var plays = 0;
    for (final row in rows) {
      final before = tracks[row.track.key];
      milliseconds += row.milliseconds;
      plays += row.plays;
      tracks[row.track.key] = ListeningTotal(
        row.track,
        (before?.milliseconds ?? 0) + row.milliseconds,
        (before?.plays ?? 0) + row.plays,
      );
      for (final name in splitArtistNames(row.track.artist)) {
        artists[name] = (artists[name] ?? 0) + row.milliseconds;
      }
      days[row.day] = (days[row.day] ?? 0) + row.milliseconds;
    }
    final ranked = tracks.values.toList()
      ..sort((a, b) => b.milliseconds.compareTo(a.milliseconds));
    return ListeningSummary(
      milliseconds: milliseconds,
      plays: plays,
      tracks: ranked,
      artists: artists,
      days: days,
    );
  }
}

/// One song's listening on one day.
class ListeningDayRow {
  const ListeningDayRow(this.day, this.track, this.milliseconds, this.plays);

  /// As [listeningDay] writes it.
  final String day;
  final ListeningTrack track;
  final int milliseconds;
  final int plays;
}

/// Windows a Rewind can look back over. Rolling windows end today; [year]
/// covers the calendar year so far.
enum ListeningRewindPeriod {
  weeks(28),
  quarter(91),
  halfYear(182),
  year(0);

  const ListeningRewindPeriod(this.days);

  final int days;
}

/// The Rewind the Library advertises right now, if any.
enum ListeningRewindSpotlight {
  /// The last four weeks, offered for a week at the start of every four-week
  /// cycle.
  monthly(ListeningRewindPeriod.weeks),

  /// The calendar year, offered through December.
  yearly(ListeningRewindPeriod.year);

  const ListeningRewindSpotlight(this.period);

  final ListeningRewindPeriod period;

  static const cycleDays = 28;
  static const visibleDays = 7;

  /// December shows the year; otherwise the monthly Rewind appears during the
  /// first [visibleDays] of each [cycleDays] cycle and is hidden in between.
  static ListeningRewindSpotlight? at(DateTime now) {
    if (now.month == DateTime.december) return yearly;
    // Cycles start on Mondays counted from Monday 1 January 2024. UTC dates
    // count calendar days, immune to daylight-saving hour shifts.
    final days = DateTime.utc(
      now.year,
      now.month,
      now.day,
    ).difference(DateTime.utc(2024)).inDays;
    return days % cycleDays < visibleDays ? monthly : null;
  }
}

/// Local calendar days. Both ends are exclusive of [end] and [previousEnd].
///
/// The previous window is the same span immediately before a rolling window,
/// or the same dates last year for [ListeningRewindPeriod.year].
class ListeningRewindRange {
  const ListeningRewindRange({
    required this.start,
    required this.end,
    required this.previousStart,
    required this.previousEnd,
  });

  factory ListeningRewindRange.of(ListeningRewindPeriod period, DateTime now) {
    final end = DateTime(now.year, now.month, now.day + 1);
    if (period == ListeningRewindPeriod.year) {
      return ListeningRewindRange(
        start: DateTime(now.year),
        end: end,
        previousStart: DateTime(now.year - 1),
        previousEnd: DateTime(now.year - 1, now.month, now.day + 1),
      );
    }
    final start = DateTime(end.year, end.month, end.day - period.days);
    return ListeningRewindRange(
      start: start,
      end: end,
      previousStart: DateTime(start.year, start.month, start.day - period.days),
      previousEnd: start,
    );
  }

  final DateTime start;
  final DateTime end;
  final DateTime previousStart;
  final DateTime previousEnd;

  DateTime get lastDay => DateTime(end.year, end.month, end.day - 1);
}

class ListeningAlbumTotal {
  const ListeningAlbumTotal({
    required this.album,
    required this.artist,
    required this.milliseconds,
    required this.plays,
    this.artwork,
  });

  final String album;
  final String artist;
  final String? artwork;
  final int milliseconds;
  final int plays;

  bool holds(ListeningTrack track) =>
      _albumKey(track) == (album.toLowerCase(), artist.toLowerCase());
}

(String, String) _albumKey(ListeningTrack track) =>
    (track.album.trim().toLowerCase(), track.artist.toLowerCase());

/// The most plays one song received on a single day.
class ListeningReplay {
  const ListeningReplay(this.track, this.day, this.plays);

  final ListeningTrack track;
  final DateTime day;
  final int plays;
}

/// The first song heard in a window: the most played on its first day.
class ListeningFirstPlay {
  const ListeningFirstPlay(this.track, this.day);

  final ListeningTrack track;
  final DateTime day;
}

/// Year-in-review extras, read only for a calendar-year Rewind.
class ListeningYearDetails {
  const ListeningYearDetails({
    this.monthlyTopArtists = const {},
    this.loyalArtist,
    this.loyalArtistDates = const {},
    this.firstPlay,
  });

  /// Month (1 to 12) to the artist heard longest that month.
  final Map<int, String> monthlyTopArtists;

  /// The artist heard on the most different days, and those days.
  final String? loyalArtist;
  final Set<DateTime> loyalArtistDates;
  final ListeningFirstPlay? firstPlay;

  int get loyalArtistDays => loyalArtistDates.length;
}

/// Highlights of one Rewind window, derived from the daily listening table.
class ListeningRewind {
  const ListeningRewind({
    required this.range,
    required this.summary,
    required this.previousMilliseconds,
    required this.topArtists,
    required this.topAlbums,
    required this.newArtists,
    required this.longestStreak,
    this.peakDay,
    this.peakDayMilliseconds = 0,
    this.favoriteWeekday,
    this.weekdayMilliseconds = const {},
    this.replay,
    this.monthlyMilliseconds = const {},
    this.year,
  });

  /// Songs replayed fewer times than this in one day are not highlighted.
  static const minimumReplays = 3;

  /// [newArtistNames] holds artists first heard inside the window; pass null
  /// when nothing was recorded before it, since every artist would be "new".
  factory ListeningRewind.compute({
    required ListeningRewindRange range,
    required ListeningSummary summary,
    required int previousMilliseconds,
    Set<String>? newArtistNames,
    ListeningReplay? replay,
    ListeningYearDetails? year,
  }) {
    final artists = summary.artists.entries.where((e) => e.value > 0).toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    final albums = <(String, String), ListeningAlbumTotal>{};
    for (final total in summary.tracks) {
      final album = total.track.album.trim();
      if (album.isEmpty) continue;
      final key = _albumKey(total.track);
      final existing = albums[key];
      albums[key] = ListeningAlbumTotal(
        album: existing?.album ?? album,
        artist: existing?.artist ?? total.track.artist,
        // Tracks arrive most listened first, so the first cover wins.
        artwork: existing?.artwork ?? total.track.artwork,
        milliseconds: (existing?.milliseconds ?? 0) + total.milliseconds,
        plays: (existing?.plays ?? 0) + total.plays,
      );
    }
    final topAlbums = albums.values.toList()
      ..sort((a, b) => b.milliseconds.compareTo(a.milliseconds));

    final days = <DateTime, int>{
      for (final entry in summary.days.entries)
        if (entry.value > 0) DateTime.parse(entry.key): entry.value,
    };
    final ordered = days.keys.toList()..sort();
    DateTime? peakDay;
    var peakMilliseconds = 0;
    final weekdays = <int, int>{};
    final months = <int, int>{};
    var longestStreak = 0;
    var streak = 0;
    DateTime? previous;
    for (final day in ordered) {
      final time = days[day]!;
      if (time > peakMilliseconds) {
        peakDay = day;
        peakMilliseconds = time;
      }
      weekdays[day.weekday] = (weekdays[day.weekday] ?? 0) + time;
      months[day.month] = (months[day.month] ?? 0) + time;
      final expected = previous == null
          ? null
          : DateTime(previous.year, previous.month, previous.day + 1);
      streak = expected == day ? streak + 1 : 1;
      if (streak > longestStreak) longestStreak = streak;
      previous = day;
    }
    int? favoriteWeekday;
    for (final entry in weekdays.entries) {
      if (favoriteWeekday == null || entry.value > weekdays[favoriteWeekday]!) {
        favoriteWeekday = entry.key;
      }
    }

    return ListeningRewind(
      range: range,
      summary: summary,
      previousMilliseconds: previousMilliseconds,
      topArtists: artists,
      topAlbums: topAlbums,
      newArtists: newArtistNames == null
          ? const []
          : [
              for (final artist in artists)
                if (newArtistNames.contains(artist.key)) artist.key,
            ],
      longestStreak: longestStreak,
      peakDay: peakDay,
      peakDayMilliseconds: peakMilliseconds,
      favoriteWeekday: favoriteWeekday,
      weekdayMilliseconds: weekdays,
      replay: replay != null && replay.plays >= minimumReplays ? replay : null,
      monthlyMilliseconds: months,
      year: year,
    );
  }

  final ListeningRewindRange range;
  final ListeningSummary summary;
  final int previousMilliseconds;

  /// Artists by listening time, most first.
  final List<MapEntry<String, int>> topArtists;
  final List<ListeningAlbumTotal> topAlbums;

  /// Artists first heard in this window, most listened first.
  final List<String> newArtists;
  final DateTime? peakDay;
  final int peakDayMilliseconds;

  /// [DateTime.monday] to [DateTime.sunday].
  final int? favoriteWeekday;

  /// [DateTime.monday] to [DateTime.sunday] to listening time.
  final Map<int, int> weekdayMilliseconds;
  final int longestStreak;
  final ListeningReplay? replay;

  /// Month (1 to 12) to listening time. Only meaningful within one year.
  final Map<int, int> monthlyMilliseconds;

  /// Present for a calendar-year Rewind.
  final ListeningYearDetails? year;

  /// A few seconds of listening would tell a story of zeros.
  bool get isEmpty =>
      summary.milliseconds < listeningRewindMinimumMilliseconds ||
      summary.plays <= 0;

  /// The month with the most listening, or null without any.
  int? get biggestMonth {
    int? best;
    for (final entry in monthlyMilliseconds.entries) {
      if (best == null || entry.value > monthlyMilliseconds[best]!) {
        best = entry.key;
      }
    }
    return best;
  }

  /// Calendar days the window covers, up to today. Rounded so a
  /// daylight-saving day of 23 or 25 hours still counts once.
  int get dayCount => (range.end.difference(range.start).inHours / 24).round();

  /// Share of the window's days with any listening, in percent.
  int get activeDayShare =>
      dayCount <= 0 ? 0 : (activeDays * 100 / dayCount).round().clamp(0, 100);

  int get activeDays => summary.days.values.where((time) => time > 0).length;

  int get minutes => (summary.milliseconds / 60000).round();

  /// Signed change from the previous window, or null without earlier
  /// listening to compare against.
  int? get changePercent => previousMilliseconds <= 0
      ? null
      : ((summary.milliseconds - previousMilliseconds) *
                100 /
                previousMilliseconds)
            .round();

  /// The top artist's share of all listening, in percent.
  int get topArtistShare => topArtists.isEmpty || summary.milliseconds <= 0
      ? 0
      : (topArtists.first.value * 100 / summary.milliseconds).round();
}

/// The rows of [range], which [rows] may go beyond on both sides.
/// The days from [start] to the one before [end].
Iterable<ListeningDayRow> listeningRowsWithin(
  List<ListeningDayRow> rows,
  DateTime start,
  DateTime end,
) {
  final from = listeningDay(start);
  final to = listeningDay(end);
  return rows.where(
    (row) => row.day.compareTo(from) >= 0 && row.day.compareTo(to) < 0,
  );
}

/// Year-in-review extras of the [rows] of one year, first day first.
ListeningYearDetails listeningYearDetailsOf(List<ListeningDayRow> rows) {
  final monthly = <int, Map<String, int>>{};
  final days = <String, Set<String>>{};
  final listeningTime = <String, int>{};
  for (final row in rows) {
    final totals = monthly.putIfAbsent(
      int.parse(row.day.substring(5, 7)),
      () => <String, int>{},
    );
    for (final artist in splitArtistNames(row.track.artist)) {
      totals[artist] = (totals[artist] ?? 0) + row.milliseconds;
      days.putIfAbsent(artist, () => <String>{}).add(row.day);
      listeningTime[artist] = (listeningTime[artist] ?? 0) + row.milliseconds;
    }
  }
  final monthlyTopArtists = <int, String>{};
  for (final month in monthly.entries) {
    for (final artist in month.value.entries) {
      final best = monthlyTopArtists[month.key];
      if (best == null || artist.value > month.value[best]!) {
        monthlyTopArtists[month.key] = artist.key;
      }
    }
  }
  String? loyalArtist;
  var loyalDays = 0;
  var loyalTime = 0;
  for (final artist in days.entries) {
    final time = listeningTime[artist.key]!;
    if (artist.value.length > loyalDays ||
        (artist.value.length == loyalDays && time > loyalTime)) {
      loyalArtist = artist.key;
      loyalDays = artist.value.length;
      loyalTime = time;
    }
  }
  ListeningDayRow? first;
  for (final row in rows.where((row) => row.day == rows.first.day)) {
    if (first == null || _more(row, first)) first = row;
  }
  return ListeningYearDetails(
    monthlyTopArtists: monthlyTopArtists,
    loyalArtist: loyalArtist,
    loyalArtistDates: {
      for (final day in days[loyalArtist] ?? const <String>{})
        DateTime.parse(day),
    },
    firstPlay: first == null
        ? null
        : ListeningFirstPlay(first.track, DateTime.parse(first.day)),
  );
}

/// Whether [a] was played more often than [b], or as often for longer.
bool _more(ListeningDayRow a, ListeningDayRow b) =>
    a.plays != b.plays ? a.plays > b.plays : a.milliseconds > b.milliseconds;

/// The listening a Rewind needs before it has anything to tell.
const listeningRewindMinimumMilliseconds = 60000;

/// Whether [range] holds enough listening for a Rewind that is not empty.
bool listeningRewindHasStory(
  List<ListeningDayRow> rows,
  ListeningRewindRange range,
) =>
    listeningRowsWithin(
      rows,
      range.start,
      range.end,
    ).fold(0, (sum, row) => sum + row.milliseconds) >=
    listeningRewindMinimumMilliseconds;

/// The covers heard longest in [range], each once, at most [limit].
List<String> listeningRewindCovers(
  List<ListeningDayRow> rows,
  ListeningRewindRange range, {
  int limit = 16,
}) => {
  for (final total in ListeningSummary.of(
    listeningRowsWithin(rows, range.start, range.end),
  ).tracks)
    ?total.track.artwork,
}.take(limit).toList();

/// Reads one Rewind window out of [rows], every day listened to so far, the
/// first day first. [yearly] adds the year-in-review extras.
ListeningRewind listeningRewindOf(
  List<ListeningDayRow> rows,
  ListeningRewindRange range, {
  bool yearly = false,
}) {
  final start = listeningDay(range.start);
  final window = listeningRowsWithin(rows, range.start, range.end).toList();
  // Without any earlier listening every artist would be new.
  Set<String>? newArtistNames;
  if (rows.isNotEmpty && rows.first.day.compareTo(start) < 0) {
    final known = {
      for (final row in rows)
        if (row.day.compareTo(start) < 0) ...splitArtistNames(row.track.artist),
    };
    newArtistNames = {
      for (final row in window)
        for (final artist in splitArtistNames(row.track.artist))
          if (!known.contains(artist)) artist,
    };
  }
  ListeningDayRow? replay;
  for (final row in window) {
    if (replay == null || _more(row, replay)) replay = row;
  }
  return ListeningRewind.compute(
    range: range,
    summary: ListeningSummary.of(window),
    previousMilliseconds: listeningRowsWithin(
      rows,
      range.previousStart,
      range.previousEnd,
    ).fold(0, (sum, row) => sum + row.milliseconds),
    newArtistNames: newArtistNames,
    replay: replay == null
        ? null
        : ListeningReplay(
            replay.track,
            DateTime.parse(replay.day),
            replay.plays,
          ),
    year: yearly ? listeningYearDetailsOf(window) : null,
  );
}
