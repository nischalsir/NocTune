// From Mornye (lib/screens/settings/places/pictures/picture_words.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder's parent. Changed for NocTune:
// its own names and imports.

import 'package:flutter/foundation.dart';

import '../../../core/tr.dart';

/// Every word a picture shows. The defaults are English;
/// [PictureWords.here] has them in the app's language.
@immutable
class PictureWords {
  const PictureWords({
    this.locale = 'en',
    this.greeting = 'Good evening',
    this.library = 'Library',
    this.home = 'Home',
    this.extensions = 'Repo',
    this.search = 'Search',
    this.exampleTitle = 'Track',
    this.exampleArtist = 'Artist Name',
    this.exampleAlbum = 'Album Name',
    this.examplePlaylist = 'Playlist Name',
    this.mixer = 'Mixer',
    this.output = _output,
    this.songs = _songs,
    this.downloaded = _downloaded,
    this.songSize = _songSize,
    this.askedFirst = _askedFirst,
    this.noExtensions = 'No extensions installed',
    this.yourSongs = 'your songs',
    this.backupRunning = 'Saving a backup now',
    this.backupNone = 'No backup yet',
    this.version = _version,
    this.genre = 'Genre',
    this.label = 'Label',
    this.composer = 'Composer',
    this.copyright = 'Copyright',
    this.comment = 'Comment',
    this.isrc = 'ISRC',
    this.upc = 'UPC',
  });

  /// The words in the app's language.
  factory PictureWords.here() => PictureWords(
    locale: dateLanguage,
    greeting: tr('Good evening'),
    library: tr('Library'),
    home: tr('Home'),
    extensions: tr('Repo'),
    search: tr('Search'),
    exampleTitle: tr('Track'),
    exampleArtist: tr('Artist Name'),
    exampleAlbum: tr('Album Name'),
    examplePlaylist: tr('Playlist Name'),
    mixer: tr('Mixer'),
    output: _trOutput,
    songs: _trSongs,
    downloaded: _trDownloaded,
    songSize: _trSongSize,
    askedFirst: _trAskedFirst,
    noExtensions: tr('No extensions installed'),
    yourSongs: tr('your songs'),
    backupRunning: tr('Saving a backup now'),
    backupNone: tr('No backup yet'),
    version: _trVersion,
    genre: tr('Genre'),
    label: tr('Label'),
    composer: tr('Composer'),
    copyright: tr('Copyright'),
    comment: tr('Comment'),
  );

  static String _trOutput(String input, String output) => tr(
    '{input} kHz in, {output} kHz out',
    {'input': input, 'output': output},
  );
  static String _trSongs(int count) =>
      count == 1 ? tr('1 song') : tr('{count} songs', {'count': count});
  static String _trDownloaded(int count) => count == 1
      ? tr('1 song downloaded')
      : tr('{count} songs downloaded', {'count': count});
  static String _trSongSize(String format, int megabytes) => tr(
    '{format}, {megabytes} MB a song',
    {'format': format, 'megabytes': megabytes},
  );
  static String _trAskedFirst(String name) =>
      tr('{name} is asked first', {'name': name});
  static String _trVersion(String version) =>
      tr('Version {version}', {'version': version});

  /// The locale dates are written in.
  final String locale;

  final String greeting;
  final String library;

  /// The tabs of the bar.
  final String home;
  final String extensions;
  final String search;

  /// What a file is named after without a song of one's own.
  final String exampleTitle;
  final String exampleArtist;
  final String exampleAlbum;
  final String examplePlaylist;

  /// The system's mixer, between the app and the output.
  final String mixer;

  /// The sample rate a song has and the one it comes out with, in kHz.
  final String Function(String input, String output) output;

  final String Function(int count) songs;

  /// What the notice of a finished run says.
  final String Function(int count) downloaded;

  /// A download's format and about how many megabytes a song takes.
  final String Function(String format, int megabytes) songSize;

  final String Function(String name) askedFirst;
  final String noExtensions;
  final String yourSongs;
  final String backupRunning;
  final String backupNone;
  final String Function(String version) version;

  /// The names of the tags a download writes.
  final String genre;
  final String label;
  final String composer;
  final String copyright;
  final String comment;
  final String isrc;
  final String upc;

  static String _songs(int count) => count == 1 ? '1 song' : '$count songs';
  static String _downloaded(int count) => '${_songs(count)} downloaded';
  static String _songSize(String format, int megabytes) =>
      '$format, $megabytes MB a song';
  static String _askedFirst(String name) => '$name is asked first';
  static String _version(String version) => 'Version $version';
  static String _output(String input, String output) =>
      '$input kHz in, $output kHz out';

  /// The song the lyrics pictures sing. It is made up, so it stays as it is.
  static const lyrics = [
    'Paper boats on the evening tide',
    'Carry my name to the other side',
    'Leave a light where the river ends',
    'I will be home when the summer bends',
  ];

  /// A line in another script, how it sounds and what it means, by language.
  static const foreignLyrics = [
    (
      line: '夕凪に 紙の舟',
      sound: 'yūnagi ni kami no fune',
      meaning: {
        'en': 'A paper boat on the calm evening',
        'es': 'Un barco de papel en la tarde',
        'de': 'Ein Papierboot im stillen Abend',
        'fr': 'Un bateau de papier dans le soir',
      },
    ),
    (
      line: '名前だけ 乗せていく',
      sound: 'namae dake nosete iku',
      meaning: {
        'en': 'It carries only my name',
        'es': 'Solo lleva mi nombre',
        'de': 'Es trägt nur meinen Namen',
        'fr': 'Il ne porte que mon nom',
      },
    ),
    (
      line: '川の果てに 灯りを',
      sound: 'kawa no hate ni akari o',
      meaning: {
        'en': 'A light where the river ends',
        'es': 'Una luz donde acaba el río',
        'de': 'Ein Licht, wo der Fluss endet',
        'fr': 'Une lumière au bout du fleuve',
      },
    ),
  ];

  List<Object> get _values => [
    locale,
    greeting,
    library,
    home,
    extensions,
    search,
    exampleTitle,
    exampleArtist,
    exampleAlbum,
    examplePlaylist,
    mixer,
    output,
    songs,
    songSize,
    askedFirst,
    noExtensions,
    yourSongs,
    backupRunning,
    backupNone,
    version,
    genre,
    label,
    composer,
    copyright,
    comment,
    isrc,
    upc,
  ];

  @override
  bool operator ==(Object other) =>
      other is PictureWords && listEquals(_values, other._values);

  @override
  int get hashCode => Object.hashAll(_values);
}
