import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/app/providers.dart';
import 'package:noctune/data/models/track.dart';
import 'package:noctune/features/library/playlist_import.dart';
import 'package:noctune/features/library/song_match.dart';
import 'package:noctune/features/library/wishlist.dart';
import 'package:shared_preferences/shared_preferences.dart';

Track _track(int id, String uri, String title, String? artist, [String? on]) =>
    Track(
      id: id,
      uri: uri,
      fileName: uri.split('/').last,
      folder: '',
      title: title,
      artist: artist,
      album: on,
      dateAdded: DateTime(2026),
      dateModified: DateTime(2026),
    );

void main() {
  final matcher = SongMatcher([
    _track(1, '/sd/Music/Rock/01.flac', 'Low Tide', 'Marlowe, Ines', 'Sea'),
    _track(2, '/sd/Music/Jazz/01.flac', 'Déjà Vu', 'Nora', 'Live'),
    _track(3, '/sd/Music/x.mp3', 'Déjà vu', 'Nora', 'Studio'),
    _track(4, '/sd/Music/y.mp3', 'Alone', null),
  ]);
  int? find(String line, {String name = 'a.m3u8'}) =>
      matcher.find(parsePlaylistFile(name, utf8.encode(line)).single)?.id;

  test('an M3U song is found by its place, its file or its name', () {
    expect(find('/sd/Music/x.mp3'), 3);
    expect(find('file:///sd/Music/x.mp3'), 3);
    expect(find(r'D:\Old\Jazz\01.flac'), 2);
    expect(find('../Rock/01.flac'), 1);
    expect(find('#EXTM3U\n#EXTINF:200,Marlowe - Low Tide\nother.mp3'), 1);
    expect(find('#EXTINF:1,Nora - Low Tide\nother.mp3'), isNull);
    expect(find('#EXTINF:1,Alone\nother.mp3'), 4);
  });

  test('a table gives its songs by the names of its columns', () {
    const head = '\ufeff"Track Name",Extra,"Artist Name(s)",Album\r\n';
    int? row(String text) => find('$head$text', name: 'list.CSV');
    expect(row('"Low Tide (feat. Ines)",1,"Marlowe",Sea'), 1);
    expect(row('deja vu,1,NORA,Studio'), 3);
    expect(row('deja vu,1,NORA,Live'), 2);
    expect(row('"Say ""Hi"", you",1,Nobody,None'), isNull);
    final songs = parsePlaylistFile(
      'a.csv',
      utf8.encode('$head"Say ""Hi"", you",1,Nobody,None'),
    );
    expect(songs.single.title, 'Say "Hi", you');
    expect(parsePlaylistFile('a.csv', utf8.encode('')), isEmpty);
  });

  test('the wishlist keeps a song once and lasts', () async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    ProviderContainer open() {
      final container = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(preferences)],
      );
      addTearDown(container.dispose);
      return container;
    }

    final wishlist = open().read(wishlistProvider.notifier);
    const song = WishedSong(title: 'Déjà Vu', artist: 'Nora');
    expect(
      wishlist.add(const [
        song,
        WishedSong(title: 'deja vu', artist: 'NORA'),
        WishedSong(title: 'Other'),
      ]),
      2,
    );
    expect(wishlist.has(song), isTrue);
    final again = open();
    expect(
      [for (final song in again.read(wishlistProvider)) song.title],
      ['Déjà Vu', 'Other'],
    );
    again.read(wishlistProvider.notifier).remove(const [song]);
    expect(open().read(wishlistProvider).single.title, 'Other');
    await preferences.setString(Wishlist.key, '{broken');
    expect(open().read(wishlistProvider), isEmpty);
  });
}
