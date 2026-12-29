// See lib/third_party/mornye/LICENSE. Changed for NocTune: after Mornye's
// lib/providers/listening_rewind_provider.dart, read from the play log.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../data/models/track.dart';
import '../../data/repositories/library_repository.dart';
import '../../third_party/mornye/rewind/rewind_history.dart';

/// The play log as time listened to each song on each day, the first day
/// first. The log keeps no time of its own, so a play counts for as long as
/// the song is listened to on average, or for all of it where that isn't
/// known.
List<ListeningDayRow> listeningDayRows({
  required Iterable<({int trackId, DateTime at})> log,
  required Iterable<Track> library,
  required Map<int, Duration> perPlay,
}) {
  // A play is only counted after a while, so less than that is an average
  // over plays from before time was kept.
  const least = Duration(seconds: 30);
  final tracks = {for (final track in library) track.id: track};
  final plays = <(String, int), int>{};
  for (final (:trackId, :at) in log) {
    if (!tracks.containsKey(trackId)) continue;
    plays.update(
      (listeningDay(at), trackId),
      (count) => count + 1,
      ifAbsent: () => 1,
    );
  }
  final known = <int, (ListeningTrack, int)>{};
  (ListeningTrack, int) read(int id) => known[id] ??= () {
    final track = tracks[id]!;
    final length = track.duration;
    final average = perPlay[id] ?? Duration.zero;
    final time = average < least || (length > Duration.zero && average > length)
        ? length
        : average;
    return (
      ListeningTrack(
        key: id,
        title: track.title,
        artist: track.artist ?? '',
        album: track.album ?? '',
        artwork: track.artPath,
      ),
      time.inMilliseconds,
    );
  }();
  return [
    for (final MapEntry(key: (day, id), value: count) in plays.entries)
      if (read(id) case (final track, final time) when time > 0)
        ListeningDayRow(day, track, time * count, count),
  ]..sort((a, b) => a.day.compareTo(b.day));
}

Future<List<ListeningDayRow>> _readDays(LibraryRepository repository) async =>
    listeningDayRows(
      log: await repository.playTimes(
        DateTime(1970),
        DateTime.now().add(const Duration(days: 1)),
      ),
      library: await repository.tracks(),
      perPlay: await repository.listenedPerPlay(),
    );

/// Every day of listening so far. It is read once, not after each song, and
/// again once the history was cleared or brought back.
final listeningDaysProvider = FutureProvider.autoDispose<List<ListeningDayRow>>(
  (ref) async {
    final days = await _readDays(ref.watch(libraryRepositoryProvider));
    // The first song played is worth reading for.
    if (days.isEmpty && ref.mounted) ref.watch(allTracksProvider);
    return days;
  },
);

/// The story of a period. It is read once: what plays meanwhile is not to
/// start it over.
final listeningRewindProvider = FutureProvider.autoDispose
    .family<ListeningRewind, ListeningRewindPeriod>((ref, period) async {
      return listeningRewindOf(
        await _readDays(ref.watch(libraryRepositoryProvider)),
        ListeningRewindRange.of(period, DateTime.now()),
        yearly: period == ListeningRewindPeriod.year,
      );
    });

/// The covers that show inside a Rewind's number, most heard first.
final listeningRewindCoversProvider = FutureProvider.autoDispose
    .family<List<String>, ListeningRewindPeriod>((ref, period) async {
      return listeningRewindCovers(
        await ref.watch(listeningDaysProvider.future),
        ListeningRewindRange.of(period, DateTime.now()),
      );
    });

/// The periods with enough listening for a story, shortest first.
final listeningRewindPeriodsProvider =
    FutureProvider.autoDispose<List<ListeningRewindPeriod>>((ref) async {
      final days = await ref.watch(listeningDaysProvider.future);
      final now = DateTime.now();
      return [
        for (final period in ListeningRewindPeriod.values)
          if (listeningRewindHasStory(
            days,
            ListeningRewindRange.of(period, now),
          ))
            period,
      ];
    });

/// The Rewind the Library advertises today, or null. A window with less
/// listening than a Rewind needs is not advertised, so the card never opens
/// an empty story.
final listeningRewindSpotlightProvider =
    FutureProvider.autoDispose<ListeningRewindSpotlight?>((ref) async {
      final now = DateTime.now();
      final tomorrow = DateTime(now.year, now.month, now.day + 1);
      final refresh = Timer(tomorrow.difference(now), ref.invalidateSelf);
      ref.onDispose(refresh.cancel);
      final spotlight = ListeningRewindSpotlight.at(now);
      if (spotlight == null) return null;
      final periods = await ref.watch(listeningRewindPeriodsProvider.future);
      return periods.contains(spotlight.period) ? spotlight : null;
    });

/// The last year whose Rewind was opened from its Library card, which shows
/// a slim card from then on. Null until one was.
final listeningRewindWatchedProvider =
    NotifierProvider<ListeningRewindWatched, int?>(ListeningRewindWatched.new);

class ListeningRewindWatched extends Notifier<int?> {
  static const _key = 'listening_rewind_watched_year';

  @override
  int? build() => ref.watch(sharedPreferencesProvider).getInt(_key);

  void mark(int year) {
    // The app may have closed over the story.
    if (!ref.mounted || state == year) return;
    state = year;
    ref.read(sharedPreferencesProvider).setInt(_key, year);
  }
}

/// Whether a Rewind plays the listener's songs behind its pages. The sound
/// button in the story remembers the last choice.
final listeningRewindMusicProvider =
    NotifierProvider<ListeningRewindMusic, bool>(ListeningRewindMusic.new);

class ListeningRewindMusic extends Notifier<bool> {
  static const _key = 'listening_rewind_music';

  @override
  bool build() => ref.watch(sharedPreferencesProvider).getBool(_key) ?? true;

  void set(bool on) {
    state = on;
    ref.read(sharedPreferencesProvider).setBool(_key, on);
  }
}
