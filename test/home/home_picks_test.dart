import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/data/models/track.dart';
import 'package:noctune/features/home/home_picks.dart';

Track _track(int id, {String? album}) => Track(
  id: id,
  uri: 'content://audio/$id',
  fileName: '$id.flac',
  folder: 'Music',
  title: 'Song $id',
  artist: 'Artist',
  album: album,
  dateAdded: DateTime(2026),
  dateModified: DateTime(2026),
);

List<int> _ids(List<Track> tracks) => [for (final track in tracks) track.id];

void main() {
  final pool = [for (var i = 0; i < 40; i++) _track(i, album: 'Album $i')];

  test('Quick play leads with what was played, then fills to nine', () {
    final picks = quickPicks(
      played: [pool[7], pool[3]],
      pool: pool,
      day: '2026-12-28',
    );

    expect(_ids(picks).take(2), [7, 3]);
    expect(_ids(picks).toSet(), hasLength(9));
  });

  test('Quick play keeps its order all day and changes the next', () {
    List<int> on(String day) =>
        _ids(quickPicks(played: const [], pool: pool, day: day));

    expect(on('2026-12-28'), on('2026-12-28'));
    expect(on('2026-12-28'), isNot(on('2026-12-29')));
  });

  test('Quick play takes one song per album while albums are left', () {
    final picks = quickPicks(
      played: const [],
      pool: [
        for (var i = 0; i < 20; i++) _track(i, album: 'One'),
        _track(20, album: 'Two'),
        _track(21, album: 'Three'),
      ],
      day: '2026-12-28',
      limit: 4,
    );

    expect(picks, hasLength(4));
    expect(picks.take(3).map((track) => track.album).toSet(), hasLength(3));
  });

  test('a library of three songs fills three places', () {
    expect(
      quickPicks(played: const [], pool: pool.take(3).toList(), day: 'x'),
      hasLength(3),
    );
  });

  test('Recently Played shows an album once, latest first', () {
    final played = [
      _track(1, album: 'B'),
      _track(2, album: 'A'),
      _track(3, album: 'B'),
      _track(4),
      _track(5),
    ];

    expect(_ids(recentAlbumTracks(played)), [1, 2, 4, 5]);
  });

  test('Top Picks take their lists by turns', () {
    expect(
      takeByTurns([
        ['mix 1', 'mix 2', 'mix 3'],
        ['album 1'],
      ]),
      ['mix 1', 'album 1', 'mix 2', 'mix 3'],
    );
  });
}
