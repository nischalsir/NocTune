import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/data/models/track.dart';
import 'package:noctune/features/settings/listening.dart';
import 'package:noctune/features/settings/settings_controller.dart';

Track _track(int id, String? artist) => Track(
  id: id,
  uri: '/music/$id.flac',
  fileName: '$id.flac',
  folder: '/music',
  title: 'Song $id',
  artist: artist,
  duration: const Duration(minutes: 3),
  dateAdded: DateTime(2026),
  dateModified: DateTime(2026),
);

void main() {
  final now = DateTime(2026, 3, 2, 15);

  test('a week ends with today, and the one before it the day before', () {
    final week = listeningEdges((period: ListeningPeriod.week, back: 0), now);
    expect(week.length, 8);
    expect(week.first, DateTime(2026, 2, 24));
    expect(week.last, DateTime(2026, 3, 3));
    final before = listeningEdges((period: ListeningPeriod.week, back: 1), now);
    expect(before.last, week.first);
  });

  test('a year has twelve months', () {
    final year = listeningEdges((period: ListeningPeriod.year, back: 1), now);
    expect(year.length, 13);
    expect(year.first, DateTime(2025));
    expect(year.last, DateTime(2026));
  });

  test('counts plays by day, song and artist', () {
    final summary = ListeningSummary.of(
      edges: listeningEdges((period: ListeningPeriod.week, back: 0), now),
      log: [
        (trackId: 1, at: DateTime(2026, 3, 2)),
        (trackId: 2, at: DateTime(2026, 3, 2, 23, 59)),
        (trackId: 2, at: DateTime(2026, 2, 24)),
        (trackId: 9, at: DateTime(2026, 2, 25)), // No longer in the library.
        (trackId: 1, at: DateTime(2026, 2, 23)), // Before the week.
      ],
      library: {1: _track(1, null), 2: _track(2, 'Asha')},
      hasEarlier: true,
    );
    expect(summary.plays, [1, 1, 0, 0, 0, 0, 2]);
    expect(summary.total, 4);
    expect(summary.activeDays, 3);
    expect(summary.songs.map((s) => (s.track.id, s.plays)), [(2, 2), (1, 1)]);
    expect(summary.artists.single.name, 'Asha');
  });

  test('a scan is due by its interval', () {
    DateTime ago(Duration time) => now.subtract(time);
    expect(AutoScan.off.isDue(null, now), isFalse);
    expect(AutoScan.daily.isDue(null, now), isTrue);
    expect(AutoScan.daily.isDue(ago(const Duration(hours: 23)), now), isFalse);
    expect(AutoScan.weekly.isDue(ago(const Duration(days: 7)), now), isTrue);
    expect(AutoScan.weekly.isDue(ago(-const Duration(days: 1)), now), isTrue);
  });
}
