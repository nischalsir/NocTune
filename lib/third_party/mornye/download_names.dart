// From Mornye (lib/providers/download_queue_provider_paths.dart,
// lib/services/folder_path_template.dart, lib/utils/metadata_separators.dart
// and rust_backend/crates/core/src/filename/), https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder. Changed for NocTune: the names are
// worked out here in Dart, from one plain description of a song.

import 'dart:convert';

import 'package:flutter/foundation.dart';

/// What a download's file and folders can be named after.
@immutable
class NamedSong {
  const NamedSong({
    required this.title,
    this.artist = '',
    this.album = '',
    this.albumArtist = '',
    this.date = '',
    this.track = 0,
    this.totalTracks = 0,
    this.disc = 0,
    this.playlist = '',
    this.playlistPosition = 0,
    this.isrc = '',
    this.provider = '',
    this.providerId = '',
    this.quality = '',
    this.albumType = '',
  });

  final String title, artist, album, albumArtist, date;
  final int track, totalTracks, disc;
  final String playlist;
  final int playlistPosition;
  final String isrc, provider, providerId, quality, albumType;

  String get year {
    final found = RegExp(r'^\d{4}').stringMatch(date);
    return found ?? '';
  }

  /// Whether it came out by itself rather than on an album.
  bool get isSingle {
    final type = albumType.trim().toLowerCase();
    if (type == 'single' || type == 'ep') return true;
    if (type.isNotEmpty) return false;
    if (totalTracks == 1) return true;
    final name = album.trim().toLowerCase();
    return (name == 'single' || name == 'singles') && totalTracks <= 2;
  }

  NamedSong onAlbum(String album) => NamedSong(
    title: title,
    artist: artist,
    album: album,
    albumArtist: albumArtist,
    date: date,
    track: track,
    totalTracks: totalTracks,
    disc: disc,
    playlist: playlist,
    playlistPosition: playlistPosition,
    isrc: isrc,
    provider: provider,
    providerId: providerId,
    quality: quality,
    albumType: albumType,
  );
}

/// The rules downloads are filed under.
@immutable
class DownloadNaming {
  const DownloadNaming({
    this.fileName = defaultFileName,
    this.singleFileName = defaultFileName,
    this.folders = 'none',
    this.template = defaultTemplate,
    this.separateSingles = false,
    this.albumFolders = 'artist_album',
    this.playlistFolder = false,
    this.albumArtist = true,
    this.primaryArtist = false,
    this.leadAlbumArtist = false,
  });

  static const defaultFileName = '{artist} - {title}';
  static const defaultTemplate = '{artist}/{album}';

  /// How albums' songs and singles are named.
  final String fileName, singleFileName;

  /// `none`, `playlist`, `artist`, `album`, `artist_album` or `custom`.
  final String folders;
  final String template;
  final bool separateSingles;

  /// How albums are kept apart from singles.
  final String albumFolders;
  final bool playlistFolder, albumArtist, primaryArtist, leadAlbumArtist;

  /// The name of [song]'s file, without its ending.
  String nameOf(NamedSong song) => safeName(
    fillNameTemplate(song.isSingle ? singleFileName : fileName, song),
    180,
  );

  /// The folders [song] belongs in, from the outermost; none for the download
  /// folder itself.
  List<String> foldersOf(NamedSong song) {
    final before = playlistFolder && folders != 'playlist'
        ? [if (song.playlist.isNotEmpty) safeName(song.playlist)]
        : const <String>[];
    if (!separateSingles && folders == 'custom') {
      return [
        ...before,
        for (final part in folderTemplateParts(template))
          safeName(fillNameTemplate(part, song)),
      ];
    }
    final artist = safeName(_folderArtist(song));
    final album = safeName(song.album);
    if (separateSingles) {
      if (song.isSingle) {
        return [
          ...before,
          ...switch (albumFolders) {
            'artist_album_singles' => [artist, 'Singles'],
            'artist_album_flat' => [artist],
            _ => const ['Singles'],
          },
        ];
      }
      final dated = song.year.isEmpty ? album : '[${song.year}] $album';
      return [
        ...before,
        ...switch (albumFolders) {
          'artist_album_singles' || 'artist_album_flat' => [artist, album],
          'album_only' => ['Albums', album],
          'artist_year_album' => ['Albums', artist, dated],
          'year_album' => ['Albums', dated],
          _ => ['Albums', artist, album],
        },
      ];
    }
    return switch (folders) {
      'playlist' => [if (song.playlist.isNotEmpty) safeName(song.playlist)],
      'artist' => [...before, artist],
      'album' => [...before, album],
      'artist_album' => [...before, artist, album],
      _ => before,
    };
  }

  /// Whether [song]'s folder holds its album and nothing else, so that what
  /// belongs to the whole album can sit there.
  bool hasAlbumFolder(NamedSong song) {
    if (song.album.trim().isEmpty) return false;
    const marker = 'noctunealbumfolder';
    final marked = song.onAlbum(marker);
    // An album named "Singles" counts as a single.
    if (separateSingles && song.isSingle != marked.isSingle) return false;
    final planned = foldersOf(song);
    final found = foldersOf(marked);
    bool named(String part) => part.toLowerCase().contains(marker);
    if (found.isEmpty || planned.length != found.length) return false;
    return named(found.last);
  }

  /// Whether the folders depend on the playlist a song came from.
  bool get needsPlaylist =>
      !separateSingles &&
      (folders == 'playlist' ||
          (folders == 'custom' &&
              template.contains(RegExp(r'\{(playlist|position)'))));

  String _folderArtist(NamedSong song) {
    final whole = song.albumArtist.trim();
    final byAlbum = albumArtist && whole.isNotEmpty;
    final artist = byAlbum ? whole : song.artist;
    return primaryArtist || (byAlbum && leadAlbumArtist)
        ? firstArtist(artist)
        : artist;
  }
}

final _otherArtists = RegExp(
  r'\s*[,;]\s*|\s+(?:feat\.?|ft\.?|featuring|with|x)\s+',
  caseSensitive: false,
);

/// The first of the artists named in [artist].
String firstArtist(String artist) {
  final match = _otherArtists.firstMatch(artist);
  return match != null && match.start > 0
      ? artist.substring(0, match.start).trim()
      : artist;
}

// ---- Templates ----

const kFileNameTags = [
  '{artist}',
  '{title}',
  '{album}',
  '{track}',
  '{year}',
  '{date}',
  '{disc}',
  '{playlist_position}',
];
const kMoreFileNameTags = [
  '{isrc}',
  '{provider}',
  '{provider_id}',
  '{track_raw}',
  '{track:02}',
  '{track:1}',
  '{playlist_position_raw}',
  '{playlist_position:02}',
  '{date:%Y}',
  '{date:%Y-%m-%d}',
  '{disc_raw}',
  '{disc:02}',
];
const kFolderTags = [
  '{artist}',
  '{album_artist}',
  '{album}',
  '{year}',
  '{date}',
  '{title}',
  '{track}',
  '{disc}',
  '{playlist}',
  '{playlist_position}',
];
const kMoreFolderTags = [
  '{isrc}',
  '{provider}',
  '{provider_id}',
  '{quality}',
  '{track_raw}',
  '{track:02}',
  '{disc:02}',
  '{playlist_position:02}',
  '{date:%Y}',
  '{date:%Y-%m-%d}',
];

const _named =
    r'title|artist|album|track|track_raw|disc|disc_raw|playlist_position|'
    r'playlist_position_raw|position|year|date|quality|isrc|provider|'
    r'platform|provider_id|id|(track|disc|playlist_position|position):[0-9]{1,2}|'
    r'date:[^{}]+';
final _fileToken = RegExp('^($_named)\$');
final _folderToken = RegExp('^($_named|album_artist|playlist)\$');

/// Whether every tag in [format] is one the names are made of.
bool isFileNameTemplate(String format) {
  if (format.trim().isEmpty) return false;
  var start = -1;
  for (var i = 0; i < format.length; i++) {
    if (format[i] == '{') {
      if (start >= 0) return false;
      start = i;
    } else if (format[i] == '}') {
      if (start < 0 || !_fileToken.hasMatch(format.substring(start + 1, i))) {
        return false;
      }
      start = -1;
    }
  }
  return start < 0;
}

/// The folders [template] names, one inside the other. Throws
/// [FormatException] for one that isn't a path of folders.
List<String> folderTemplateParts(String template) {
  final value = template.trim();
  if (value.isEmpty ||
      value.length > 1024 ||
      RegExp(r'^[\\/]|^[a-zA-Z]:|[\x00-\x1f\x7f]').hasMatch(value)) {
    throw const FormatException('Invalid folder template');
  }
  final parts = <String>[];
  var start = 0;
  var token = -1;
  for (var i = 0; i < value.length; i++) {
    final char = value[i];
    if (char == '{') {
      if (token >= 0) throw const FormatException('Nested placeholder');
      token = i;
    } else if (char == '}') {
      if (token < 0 || !_folderToken.hasMatch(value.substring(token + 1, i))) {
        throw const FormatException('Unknown placeholder');
      }
      token = -1;
    } else if ((char == '/' || char == r'\') && token < 0) {
      parts.add(value.substring(start, i).trim());
      start = i + 1;
    }
  }
  if (token >= 0) throw const FormatException('Unclosed placeholder');
  parts.add(value.substring(start).trim());
  if (parts.length > 16 ||
      parts.any((part) => part.isEmpty || part == '.' || part == '..')) {
    throw const FormatException('Invalid folder component');
  }
  return parts;
}

bool isFolderTemplate(String template) {
  try {
    folderTemplateParts(template);
    return true;
  } on FormatException {
    return false;
  }
}

final _tag = RegExp(r'\{([^{}]+)\}');
final _emptyGroup = RegExp(r'\[\s*\]|\(\s*\)');
final _dangling = RegExp(r'\s*[-_|]\s*([\]\)])');
final _repeated = RegExp(r'\s*[-–—_|]\s*(?:[-–—_|]\s*)+');
final _edges = RegExp(r'^[ \-–—_|]+|[ \-–—_|]+$');

/// [template] with what it says about [song] in place of its tags. Not yet
/// safe as the name of a file: see [safeName].
String fillNameTemplate(String template, NamedSong song) {
  var gap = false;
  final filled = template.replaceAllMapped(_tag, (match) {
    final parts = match[1]!.split(':');
    final width = parts.length > 1 ? int.tryParse(parts[1]) : null;
    final value = switch (parts.first) {
      'title' => song.title,
      'artist' => song.artist,
      'album' => song.album,
      'album_artist' =>
        song.albumArtist.isEmpty ? song.artist : song.albumArtist,
      'track' => _number(song.track, width ?? 2),
      'track_raw' => _number(song.track, 1),
      'disc' => _number(song.disc, width ?? 1),
      'disc_raw' => _number(song.disc, 1),
      'playlist' => song.playlist,
      'playlist_position' ||
      'position' => _number(song.playlistPosition, width ?? 2),
      'playlist_position_raw' => _number(song.playlistPosition, 1),
      'year' => song.year,
      'date' when parts.length > 1 => _date(
        song.date,
        match[1]!.substring('date:'.length),
      ),
      'date' => song.date,
      'quality' => song.quality,
      'isrc' => song.isrc,
      'provider' || 'platform' => song.provider,
      'provider_id' || 'id' => song.providerId,
      _ => match[0]!,
    }.trim();
    if (value.isEmpty) gap = true;
    return value;
  });
  if (!gap) return filled;
  // What stood around a tag that had nothing to say goes with it.
  return filled
      .replaceAll(_emptyGroup, '')
      .replaceAllMapped(_dangling, (match) => match[1]!)
      .replaceAll(_repeated, ' - ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAll(_edges, '');
}

String _number(int number, int width) =>
    number <= 0 || width <= 0 ? '' : '$number'.padLeft(width, '0');

String _date(String date, String format) {
  final parts = RegExp(r'^(\d{4})(?:-(\d{2}))?(?:-(\d{2}))?').firstMatch(date);
  if (parts == null) return '';
  return format
      .replaceAll('%Y', parts[1]!)
      .replaceAll('%y', parts[1]!.substring(2))
      .replaceAll('%m', parts[2] ?? '01')
      .replaceAll('%d', parts[3] ?? '01');
}

/// [name] as every storage takes it, in at most [limit] bytes.
String safeName(String name, [int limit = 120]) {
  final clean = name
      .replaceAll(RegExp(r'[\x00-\x1f\x7f]'), '')
      .replaceAll(RegExp(r'[<>:"/\\|?*]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAll(RegExp(r'^[. ]+|[. ]+$'), '');
  final kept = StringBuffer();
  var bytes = 0;
  for (final rune in clean.runes) {
    final char = String.fromCharCode(rune);
    bytes += utf8.encode(char).length;
    if (bytes > limit) break;
    kept.write(char);
  }
  final result = kept.toString().replaceAll(RegExp(r'[. ]+$'), '');
  if (RegExp(
    r'^(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(?:\.|$)',
    caseSensitive: false,
  ).hasMatch(result)) {
    return '_$result';
  }
  return result.isEmpty ? 'Unknown' : result;
}

// ---- Several names in one tag ----

/// Commas and semicolons part the names in a list. Words, ampersands and
/// slashes never do (AC/DC, Florence and the Machine).
final _listSeparator = RegExp(r'\s*[,;]\s*');

/// [value] if it can stand between names, else nothing.
String validSeparator(String value) =>
    value.length > 16 || value.contains(RegExp(r'[\x00-\x1f\x7f]'))
    ? ''
    : value;

/// The names in [value] with [separator] between them; as they are without
/// one.
String joinNames(String value, String separator) =>
    validSeparator(separator).isEmpty
    ? value
    : splitNames(value).join(separator);

List<String> splitNames(String value) => [
  for (final part in value.split(_listSeparator))
    if (part.trim().isNotEmpty) part.trim(),
];
