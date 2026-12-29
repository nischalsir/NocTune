import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/features/home/home_mixes.dart';
import 'package:noctune/third_party/mornye/autoplay_rank.dart';
import 'package:noctune/third_party/mornye/library_mixes.dart';

final _day = DateTime(2026, 12, 28, 9);

/// [count] songs of twelve artists in three genres; the artist's number
/// decides the genre, so artists of one genre are alike.
List<MixSong> _songs(int count) => [
  for (var i = 0; i < count; i++)
    MixSong(
      id: '$i',
      source: 'content://audio/$i',
      title: 'Song $i',
      artist: 'Artist ${i % 12}',
      album: 'Album ${i % 40}',
      genre: ['Rock', 'Hip-Hop', 'Jazz'][i % 3],
    ),
];

LibraryMixRequest _request(int count, {DateTime? at}) => LibraryMixRequest(
  songs: _songs(count),
  at: at ?? _day,
  plays: {for (var i = 0; i < count ~/ 2; i++) '$i': 1 + (i % 7).toDouble()},
  years: {for (var i = 0; i < count; i++) '$i': 1990 + i % 30},
);

void main() {
  test('a library of fewer than 30 songs gets no mixes', () {
    expect(buildLibraryMixes(_request(29)), isEmpty);
  });

  test('mixes hold 20 to 40 different songs, at most twelve of them', () {
    final mixes = buildLibraryMixes(_request(600));

    expect(mixes, isNotEmpty);
    expect(mixes.length, lessThanOrEqualTo(12));
    for (final mix in mixes) {
      expect(mix.songIds.toSet(), hasLength(mix.songIds.length));
      expect(mix.songIds.length, inInclusiveRange(20, 40), reason: mix.key);
    }
    expect(
      mixes.map((mix) => mix.kind),
      containsAll([
        LibraryMixKind.favorites,
        LibraryMixKind.genre,
        LibraryMixKind.discover,
        LibraryMixKind.artistRadio,
      ]),
    );
  });

  test('no artist takes over a fifth of a mix, nor plays twice in a row', () {
    for (final mix in buildLibraryMixes(_request(600))) {
      if (mix.kind == LibraryMixKind.artistRadio) continue;
      final artists = [for (final id in mix.songIds) int.parse(id) % 12];
      for (final artist in artists.toSet()) {
        expect(
          artists.where((other) => other == artist).length,
          lessThanOrEqualTo(8),
          reason: mix.key,
        );
      }
      for (var i = 1; i < artists.length; i++) {
        expect(artists[i], isNot(artists[i - 1]), reason: mix.key);
      }
    }
  });

  test('the same day gives the same mixes, another day others', () {
    List<Object?> made(DateTime at) => [
      for (final mix in buildLibraryMixes(_request(600, at: at))) mix.toJson(),
    ];

    expect(made(_day), made(_day.add(const Duration(hours: 10))));
    expect(made(_day), isNot(made(_day.add(const Duration(days: 1)))));
  });

  test('songs without artist, album or genre are no obstacle', () {
    final mixes = buildLibraryMixes(
      LibraryMixRequest(
        songs: [
          for (var i = 0; i < 200; i++)
            MixSong(
              id: '$i',
              source: 'content://audio/$i',
              title: 'Song $i',
              artist: '',
              album: '',
            ),
        ],
        at: _day,
        plays: const {'1': 4, '2': 3},
      ),
    );
    for (final mix in mixes) {
      expect(libraryMixTitle(mix).trim(), isNot('Mix'));
    }
  });

  test('a mix is kept and read back as it was', () {
    for (final mix in buildLibraryMixes(_request(600))) {
      expect(LibraryMix.fromJson(mix.toJson())!.toJson(), mix.toJson());
    }
    expect(LibraryMix.fromJson(const {'kind': 'nonsense'}), isNull);
  });

  test('kept mixes give way on a new day or to a changed library', () {
    bool stale({String day = 'a', int count = 100, bool empty = false}) =>
        libraryMixesStale(
          cachedDay: 'a',
          cachedCount: 100,
          cachedEmpty: empty,
          day: day,
          count: count,
        );

    expect(stale(), isFalse);
    expect(stale(day: 'b'), isTrue);
    expect(stale(count: 109), isFalse);
    expect(stale(count: 110), isTrue);
    expect(stale(count: 90), isTrue);
    expect(stale(empty: true), isFalse);
    expect(stale(count: 101, empty: true), isTrue);
  });

  test('mixes are named as Mornye names them', () {
    LibraryMix mix(
      LibraryMixKind kind, [
      String label = '',
      List<String> artists = const [],
      String key = '',
    ]) => LibraryMix(
      kind: kind,
      key: key,
      label: label,
      artists: artists,
      songIds: const [],
    );

    expect(libraryMixTitle(mix(LibraryMixKind.favorites)), 'Favorites Mix');
    expect(
      libraryMixTitle(mix(LibraryMixKind.genre, 'x', const [], 'rnb')),
      'R&B Mix',
    );
    expect(libraryMixTitle(mix(LibraryMixKind.decade, '1990')), '1990s Mix');
    final radio = mix(LibraryMixKind.artistRadio, 'Nina', ['Nina', 'Etta']);
    expect(libraryMixTitle(radio), 'Nina & Similar Artists');
    expect(libraryMixSubtitle(radio), 'Radio Station');
    expect(
      libraryMixSubtitle(mix(LibraryMixKind.favorites, '', ['A', 'B', 'C'])),
      'A, B and more',
    );
  });
}
