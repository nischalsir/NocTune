// From Mornye (lib/services/m3u_playlist_service.dart,
// lib/services/csv_import_service.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder. Changed for NocTune:
// only the reading of the two kinds of file. Links to online services in
// them are passed over, and nothing is looked up online.

import 'package:path/path.dart' as p;

/// A song as a playlist file names it.
typedef ListedSong = ({
  String title,
  String artist,
  String album,

  /// The file it stands for, as the playlist writes it.
  String? path,
});

final _lines = RegExp(r'\r\n|\r|\n');

/// The songs of an M3U playlist. The text before a song is split on the
/// first " - " into artist and title; a line without one falls back to the
/// name of its file.
List<ListedSong> parseM3u(String content) {
  final songs = <ListedSong>[];
  String? pending;
  for (final raw in content.split(_lines)) {
    final line = raw.trim();
    if (line.isEmpty) continue;
    if (line.startsWith('#EXTINF:')) {
      final comma = line.indexOf(',');
      if (comma >= 0) pending = line.substring(comma + 1).trim();
      continue;
    }
    if (line.startsWith('#')) continue;

    var display = pending ?? '';
    pending = null;
    // A playlist may come from a computer with the other kind of slash.
    final path = line.replaceAll(r'\', '/');
    if (display.isEmpty) display = p.posix.basenameWithoutExtension(path);
    final split = display.indexOf(' - ');
    final title = split > 0 ? display.substring(split + 3).trim() : display;
    if (title.isEmpty) continue;
    songs.add((
      title: title,
      artist: split > 0 ? display.substring(0, split).trim() : '',
      album: '',
      path: path,
    ));
  }
  return songs;
}

/// The songs of a table whose first line names its columns.
List<ListedSong> parseCsv(String content) {
  final lines = content.split(_lines).where((line) => line.trim().isNotEmpty);
  if (lines.isEmpty) return const [];
  final columns = {
    for (final (index, name) in _parseLine(lines.first).indexed)
      name.trim().toLowerCase(): index,
  };
  final songs = <ListedSong>[];
  for (final line in lines.skip(1)) {
    final values = _parseLine(line);
    String value(List<String> names) {
      for (final name in names) {
        final index = columns[name];
        if (index != null && index < values.length) return values[index].trim();
      }
      return '';
    }

    final title = value(const ['track name', 'track', 'name', 'title']);
    if (title.isEmpty) continue;
    songs.add((
      title: title,
      artist: value(const [
        'artist name(s)',
        'artist name',
        'artist',
        'artists',
      ]),
      album: value(const ['album name', 'album']),
      path: null,
    ));
  }
  return songs;
}

List<String> _parseLine(String line) {
  final result = <String>[];
  var inQuote = false;
  var buffer = StringBuffer();
  for (var i = 0; i < line.length; i++) {
    final char = line[i];
    if (char == '"') {
      if (inQuote && i + 1 < line.length && line[i + 1] == '"') {
        buffer.write('"');
        i++;
      } else {
        inQuote = !inQuote;
      }
      continue;
    }
    if (char == ',' && !inQuote) {
      result.add(buffer.toString());
      buffer = StringBuffer();
      continue;
    }
    buffer.write(char);
  }
  result.add(buffer.toString());
  return result;
}

final _featuring = RegExp(
  r'[(\[]\s*(?:feat|ft|featuring)\b[^)\]]*[)\]]|\s(?:feat|ft|featuring)\b.*$',
  caseSensitive: false,
);
final _nonWord = RegExp(r'[^\p{L}\p{N}]+', unicode: true);
const _accented = 'àáâãäåçèéêëìíîïñòóôõöøùúûüýÿ';
const _unaccented = 'aaaaaaceeeeiiiinoooooouuuuyy';

/// Lowercase words without a featured-artist part, accents or punctuation.
String normalizeMatchText(String value) {
  final lower = value.replaceAll(_featuring, ' ').toLowerCase();
  final folded = String.fromCharCodes(
    lower.codeUnits.map((unit) {
      final index = _accented.indexOf(String.fromCharCode(unit));
      return index < 0 ? unit : _unaccented.codeUnitAt(index);
    }),
  );
  return folded.replaceAll(_nonWord, ' ').trim();
}
