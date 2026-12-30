import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/third_party/mornye/download_names.dart';

const _song = NamedSong(
  title: 'Song',
  artist: 'Ann feat. Bob',
  album: 'Album',
  albumArtist: 'Ann, Cy',
  date: '2024-05-06',
  track: 3,
  totalTracks: 12,
  disc: 1,
  playlist: 'Mix/Tape',
  playlistPosition: 7,
  isrc: 'X1',
);

void main() {
  test('tags in a name are filled in, and gaps close up', () {
    String fill(String format, [NamedSong song = _song]) =>
        fillNameTemplate(format, song);
    expect(fill('{track} - {title}'), '03 - Song');
    expect(fill('{track_raw}. {title} [{isrc}]'), '3. Song [X1]');
    expect(fill('{track:3} {date:%Y-%m} {year}'), '003 2024-05 2024');
    const bare = NamedSong(title: 'Song', artist: 'Ann');
    expect(fill('{track} - {title} [{isrc}]', bare), 'Song');
    expect(fill('{artist} - {album} - {title}', bare), 'Ann - Song');
    expect(fill('{artist} - {title}', bare), 'Ann - Song');
  });

  test('names are safe for every storage', () {
    expect(safeName('AC/DC: "Live?"'), 'AC DC Live');
    expect(safeName('..'), 'Unknown');
    expect(safeName('CON'), '_CON');
    expect(safeName('  a  b. '), 'a b');
    // Cut between letters, not inside one.
    expect(safeName('नेपाल' * 40, 120).length, lessThanOrEqualTo(40));
  });

  test('formats that are no names are refused', () {
    expect(isFileNameTemplate('{artist} - {title}'), isTrue);
    expect(isFileNameTemplate('{track:02} {date:%Y}'), isTrue);
    for (final format in ['', '{artist', 'a}', '{nothing}', '{a{title}}']) {
      expect(isFileNameTemplate(format), isFalse, reason: format);
    }
    expect(isFolderTemplate('{album_artist}/{year} {album}'), isTrue);
    for (final format in ['', '/a', '../a', 'a//b', '{x}/a', r'C:\a']) {
      expect(isFolderTemplate(format), isFalse, reason: format);
    }
  });

  test('folders follow the rules', () {
    List<String> of(DownloadNaming naming, [NamedSong song = _song]) =>
        naming.foldersOf(song);
    expect(of(const DownloadNaming()), isEmpty);
    expect(of(const DownloadNaming(folders: 'artist_album')), [
      'Ann, Cy',
      'Album',
    ]);
    expect(of(const DownloadNaming(folders: 'artist', primaryArtist: true)), [
      'Ann',
    ]);
    expect(
      of(
        const DownloadNaming(
          folders: 'artist',
          albumArtist: false,
          primaryArtist: true,
        ),
      ),
      ['Ann'],
    );
    expect(of(const DownloadNaming(folders: 'playlist')), ['Mix Tape']);
    expect(of(const DownloadNaming(folders: 'album', playlistFolder: true)), [
      'Mix Tape',
      'Album',
    ]);
    expect(
      of(
        const DownloadNaming(
          folders: 'custom',
          template: '{year}/{album_artist} x',
        ),
      ),
      ['2024', 'Ann, Cy x'],
    );
  });

  test('singles are kept apart from albums', () {
    const naming = DownloadNaming(
      separateSingles: true,
      singleFileName: '{title}',
    );
    const single = NamedSong(title: 'One', artist: 'Ann', totalTracks: 1);
    expect(naming.foldersOf(_song), ['Albums', 'Ann, Cy', 'Album']);
    expect(naming.foldersOf(single), ['Singles']);
    expect(naming.nameOf(single), 'One');
    expect(naming.nameOf(_song), 'Ann feat. Bob - Song');
    expect(naming.hasAlbumFolder(_song), isTrue);
    expect(naming.hasAlbumFolder(single), isFalse);
    expect(
      const DownloadNaming(folders: 'artist').hasAlbumFolder(_song),
      isFalse,
    );
  });

  test('lists of names part at commas, never inside a name', () {
    expect(joinNames('A, B; C', ' / '), 'A / B / C');
    expect(joinNames('AC/DC, R&B', ''), 'AC/DC, R&B');
    expect(joinNames('A, B', 'x' * 17), 'A, B');
    expect(splitNames('AC/DC, R&B'), ['AC/DC', 'R&B']);
  });
}
