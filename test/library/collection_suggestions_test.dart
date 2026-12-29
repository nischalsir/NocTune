import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/data/models/track.dart';
import 'package:noctune/features/extensions/extension_models.dart';
import 'package:noctune/features/library/collection_related.dart';
import 'package:noctune/third_party/mornye/collection_artwork.dart';
import 'package:noctune/third_party/mornye/collection_suggestions.dart';

SuggestionSeed _seed(String title, String artist) => (
  id: '',
  providerId: '',
  title: title,
  artist: artist,
  album: '',
  duration: Duration.zero,
);

ExtensionTrackResult _song(String title, String artist) =>
    ExtensionTrackResult(id: title, title: title, artist: artist);

void main() {
  final album = [
    _seed('One', 'Nina'),
    _seed('Two', 'Nina'),
    _seed('Three', 'Etta'),
    _seed('Four', 'Otis'),
    _seed('Five', 'Nina'),
  ];

  test('seeds are of different artists, and move on with each round', () {
    List<String> titles(int round) => [
      for (final seed in collectionSuggestionSeeds(album, round: round))
        seed.title,
    ];
    expect(titles(0), ['One', 'Three', 'Four']);
    expect(titles(1), ['Four', 'Five', 'Three']);
    expect(collectionSuggestionSeeds(const []), isEmpty);
  });

  test('songs of the collection and repeats are not suggested', () {
    final found = filterCollectionSuggestions([
      _song('one (Remastered)', 'Nina, Someone'),
      _song('New', 'Nina'),
      _song('New', 'Nina'),
      _song('One', 'Another'),
      const ExtensionTrackResult(
        id: 'a',
        title: 'Album',
        artist: 'Nina',
        itemType: 'album',
      ),
    ], album);
    expect(
      [for (final song in found) '${song.title} ${song.artist}'],
      ['New Nina', 'One Another'],
    );
  });

  test(
    'related songs come first, the artists\' own when there are none',
    () async {
      final related = await loadCollectionSuggestions(
        tracks: album,
        round: 0,
        related: (seeds, limit) async => [_song('Alike', 'Bill')],
        search: (artist) async => fail('Not needed'),
      );
      expect(related.related, isTrue);
      expect(related.tracks.single.title, 'Alike');

      final searched = await loadCollectionSuggestions(
        tracks: album,
        round: 0,
        related: (_, _) async => throw Exception('No answer'),
        search: (artist) async => artist == 'Etta'
            ? throw StateError('No answer')
            : [
                _song('$artist 1', artist),
                _song('Cover', 'X'),
                _song('$artist 2', artist),
              ],
      );
      expect(searched.related, isFalse);
      expect(
        [for (final song in searched.tracks) song.title],
        ['Nina 1', 'Otis 1', 'Nina 2', 'Otis 2'],
      );
    },
  );

  test('a mix shows four covers, or one while it has fewer', () {
    expect(mixCovers([('a', '1'), ('a', '2'), ('b', '3')]), ['1']);
    expect(
      mixCovers([
        for (final (index, name) in ['a', 'b', 'b', 'c', 'd', 'e'].indexed)
          (name, '$index'),
        ('f', null),
      ]),
      ['0', '1', '3', '4'],
    );
    expect(mixCovers([('a', null)]), isEmpty);
  });

  test('the genre most songs have', () {
    Track track(String? genre) => Track(
      uri: '',
      fileName: '',
      folder: '',
      title: '',
      genre: genre,
      dateAdded: DateTime(2026),
      dateModified: DateTime(2026),
    );
    expect(
      mostCommonGenre([track('Folk'), track('Rock'), track('Rock'), track('')]),
      'Rock',
    );
    expect(mostCommonGenre([track(null)]), isNull);
  });
}
