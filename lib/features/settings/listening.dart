import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/tr.dart';
import '../../data/models/track.dart';

/// The spans of time the statistics can be looked at in.
enum ListeningPeriod {
  week('7 days', 7),
  month('30 days', 30),
  year('Year', 12);

  const ListeningPeriod(this._label, this.parts);

  final String _label;
  String get label => tr(_label);

  /// How many days, or months of a year, it is shown in.
  final int parts;
}

/// One period: the current one for [back] 0, the one before it for 1.
typedef ListeningWindow = ({ListeningPeriod period, int back});

/// Where each part of [window] starts, and where the last one ends. Days
/// start at midnight here, also where the clocks change.
List<DateTime> listeningEdges(ListeningWindow window, DateTime now) {
  final (:period, :back) = window;
  if (period == ListeningPeriod.year) {
    final year = now.year - back;
    return [for (var month = 1; month <= 13; month++) DateTime(year, month)];
  }
  final first = now.day + 1 - period.parts * (back + 1);
  return [
    for (var day = 0; day <= period.parts; day++)
      DateTime(now.year, now.month, first + day),
  ];
}

/// What was played in one period.
@immutable
class ListeningSummary {
  const ListeningSummary({
    required this.edges,
    required this.plays,
    required this.songs,
    required this.artists,
    required this.activeDays,
    required this.hasEarlier,
  });

  /// Counts [log], the plays from the first of [edges] to the last. A song
  /// that has left the library still counts as a play, but can't be listed.
  factory ListeningSummary.of({
    required List<DateTime> edges,
    required Iterable<({int trackId, DateTime at})> log,
    required Map<int, Track> library,
    required bool hasEarlier,
  }) {
    final plays = List.filled(edges.length - 1, 0);
    final songs = <int, int>{};
    final artists = <String, ({int plays, String? artPath})>{};
    final days = <(int, int, int)>{};
    for (final (:trackId, :at) in log) {
      final part = edges.lastIndexWhere((edge) => !at.isBefore(edge));
      if (part < 0 || part >= plays.length) continue;
      plays[part]++;
      days.add((at.year, at.month, at.day));
      songs.update(trackId, (count) => count + 1, ifAbsent: () => 1);
      final track = library[trackId];
      if (track?.artist case final artist?) {
        final before = artists[artist];
        artists[artist] = (
          plays: (before?.plays ?? 0) + 1,
          artPath: before?.artPath ?? track!.artPath,
        );
      }
    }
    return ListeningSummary(
      edges: edges,
      plays: plays,
      songs: [
        for (final MapEntry(:key, :value) in songs.entries)
          if (library[key] case final track?) (track: track, plays: value),
      ]..sort((a, b) => b.plays.compareTo(a.plays)),
      artists: [
        for (final MapEntry(:key, :value) in artists.entries)
          (name: key, plays: value.plays, artPath: value.artPath),
      ]..sort((a, b) => b.plays.compareTo(a.plays)),
      activeDays: days.length,
      hasEarlier: hasEarlier,
    );
  }

  final List<DateTime> edges;

  /// The plays in each part of the period.
  final List<int> plays;

  /// The songs still in the library, most played first.
  final List<({Track track, int plays})> songs;
  final List<({String name, int plays, String? artPath})> artists;
  final int activeDays;

  /// Whether anything was played before this period.
  final bool hasEarlier;

  int get total => plays.fold(0, (sum, count) => sum + count);
}

final listeningSummaryProvider = FutureProvider.autoDispose
    .family<ListeningSummary, ListeningWindow>((ref, window) async {
      // Follows the library, and with it every play as it is recorded.
      final tracks = await ref.watch(allTracksProvider.future);
      final repository = ref.watch(libraryRepositoryProvider);
      final edges = listeningEdges(window, DateTime.now());
      final first = await repository.firstPlay();
      return ListeningSummary.of(
        edges: edges,
        log: await repository.playTimes(edges.first, edges.last),
        library: {for (final track in tracks) track.id: track},
        hasEarlier: first != null && first.isBefore(edges.first),
      );
    });
