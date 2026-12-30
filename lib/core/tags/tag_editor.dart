import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'id3_tags.dart';
import 'mp4_tags.dart';

/// What NocTune can change in a song's tags.
enum TagField {
  title,
  artist,
  album,
  albumArtist,
  genre,
  year,
  trackNumber,
  discNumber,
  composer,
  lyrics,
  trackGain,
  trackPeak,
  albumGain,
  albumPeak,
  comment,
  label,
  copyright,
  isrc,
  upc,
  mood,
  bpm,
}

/// Between several values for one tag. FLAC keeps each by itself.
const kTagValueSeparator = '\x00';

/// New values for some of a song's tags. The empty text removes one, and so
/// does an empty [cover]. Whatever is not named stays as it is.
class TagEdit {
  const TagEdit({this.fields = const {}, this.cover});

  final Map<TagField, String> fields;
  final Uint8List? cover;

  bool get isEmpty => fields.isEmpty && cover == null;
}

/// Why a file's tags can't be changed, in words for the user.
class TagException implements Exception {
  const TagException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// New bytes, or a stretch of the old file from [start] to [end].
class TagPart {
  const TagPart.bytes(Uint8List this.bytes) : start = 0, end = 0;
  const TagPart.copy(this.start, this.end) : bytes = null;

  final Uint8List? bytes;
  final int start, end;
}

enum _Kind { flac, mp3, mp4 }

_Kind _kindOf(RandomAccessFile file, String path) {
  file.setPositionSync(0);
  final head = file.readSync(12);
  String text(int start, int end) =>
      head.length < end ? '' : latin1.decode(head.sublist(start, end));
  if (text(0, 4) == 'fLaC') return _Kind.flac;
  if (text(4, 8) == 'ftyp') return _Kind.mp4;
  final after = id3Length(file);
  if (after > 0) {
    file.setPositionSync(after);
    final next = file.readSync(4);
    if (next.length == 4 && latin1.decode(next) == 'fLaC') return _Kind.flac;
  }
  if (path.toLowerCase().endsWith('.mp3')) return _Kind.mp3;
  throw const TagException(
    'Song info can only be changed in FLAC, MP3 and M4A files.',
  );
}

/// The tags of the file at [path] as they are written there. Does blocking
/// file work.
Map<TagField, String> readTagFields(String path) {
  final file = File(path).openSync();
  try {
    return switch (_kindOf(file, path)) {
      _Kind.flac => _FlacTags.read(file).fields(),
      _Kind.mp3 => Id3Tags.read(file).fields(),
      _Kind.mp4 => Mp4Tags.read(file).fields(),
    };
  } finally {
    file.closeSync();
  }
}

/// How many tracks and discs the song at [path] says its album has, which
/// not every file does. Does blocking file work.
({int? tracks, int? discs}) readAlbumTotals(String path) {
  final file = File(path).openSync();
  try {
    final kind = _kindOf(file, path);
    if (kind == _Kind.flac) {
      final (tracks, discs) = _FlacTags.read(file).totals();
      if (tracks != null || discs != null) {
        return (tracks: tracks, discs: discs);
      }
    }
    final fields = switch (kind) {
      _Kind.flac => _FlacTags.read(file).fields(),
      _Kind.mp3 => Id3Tags.read(file).fields(),
      _Kind.mp4 => Mp4Tags.read(file).fields(),
    };
    int? total(TagField field) =>
        switch ((fields[field] ?? '').split('/')) {
          [_, final total] => int.tryParse(total.trim()),
          _ => null,
        };
    return (
      tracks: total(TagField.trackNumber),
      discs: total(TagField.discNumber),
    );
  } finally {
    file.closeSync();
  }
}

/// Writes a copy of the song at [source] to [target], with [edit] made to
/// its tags. The audio and every other tag are the same in both. Does
/// blocking file work. Throws [TagException] where that is not possible.
void writeTagsTo(String source, String target, TagEdit edit) {
  final file = File(source).openSync();
  final out = File(target).openSync(mode: FileMode.write);
  try {
    final parts = switch (_kindOf(file, source)) {
      _Kind.flac => (_FlacTags.read(file)..apply(edit)).write(),
      _Kind.mp3 => (Id3Tags.read(file)..apply(edit)).write(),
      _Kind.mp4 => (Mp4Tags.read(file)..apply(edit)).write(),
    };
    for (final part in parts) {
      if (part.bytes case final bytes?) {
        out.writeFromSync(bytes);
        continue;
      }
      file.setPositionSync(part.start);
      var left = part.end - part.start;
      while (left > 0) {
        final chunk = file.readSync(min(left, 1 << 20));
        if (chunk.isEmpty) throw const TagException('The file ends too early.');
        out.writeFromSync(chunk);
        left -= chunk.length;
      }
    }
    out.flushSync();
  } finally {
    file.closeSync();
    out.closeSync();
  }
}

/// The kind of picture [bytes] are, as tags name it.
String pictureMime(Uint8List bytes) =>
    bytes.length > 3 && bytes[0] == 0x89 && bytes[1] == 0x50
    ? 'image/png'
    : 'image/jpeg';

/// [number] with the total [old] had after its slash, if any. That total goes
/// before one that comes with [number].
String withTotal(String number, String? old) {
  final slash = old?.indexOf('/') ?? -1;
  if (slash >= 0) number = number.split('/').first;
  return number.isEmpty || slash < 0
      ? number
      : '$number${old!.substring(slash)}';
}

class _FlacTags {
  _FlacTags(this._file, this._start, this._blocks, this._audio);

  factory _FlacTags.read(RandomAccessFile file) {
    // Some files carry another player's tag in front, which stays.
    final start = id3Length(file);
    file.setPositionSync(start + 4);
    final blocks = <({int type, Uint8List data})>[];
    var last = false;
    while (!last) {
      final header = file.readSync(4);
      if (header.length < 4) throw const TagException('This FLAC is damaged.');
      last = header[0] & 0x80 != 0;
      final length = header[1] << 16 | header[2] << 8 | header[3];
      final data = file.readSync(length);
      if (data.length < length) {
        throw const TagException('This FLAC is damaged.');
      }
      blocks.add((type: header[0] & 0x7f, data: data));
    }
    return _FlacTags(file, start, blocks, file.positionSync());
  }

  static const _padding = 1, _comments = 4, _picture = 6;

  /// The names each field goes by, the one that is written first.
  static const _names = {
    TagField.title: ['TITLE'],
    TagField.artist: ['ARTIST'],
    TagField.album: ['ALBUM'],
    TagField.albumArtist: ['ALBUMARTIST', 'ALBUM ARTIST', 'ALBUM_ARTIST'],
    TagField.genre: ['GENRE'],
    TagField.year: ['DATE', 'YEAR'],
    TagField.trackNumber: ['TRACKNUMBER', 'TRACK'],
    TagField.discNumber: ['DISCNUMBER', 'DISC'],
    TagField.composer: ['COMPOSER'],
    TagField.lyrics: ['LYRICS', 'UNSYNCEDLYRICS', 'UNSYNCED LYRICS'],
    TagField.trackGain: ['REPLAYGAIN_TRACK_GAIN'],
    TagField.trackPeak: ['REPLAYGAIN_TRACK_PEAK'],
    TagField.albumGain: ['REPLAYGAIN_ALBUM_GAIN'],
    TagField.albumPeak: ['REPLAYGAIN_ALBUM_PEAK'],
    TagField.comment: ['COMMENT', 'DESCRIPTION'],
    TagField.label: ['LABEL', 'ORGANIZATION', 'PUBLISHER'],
    TagField.copyright: ['COPYRIGHT'],
    TagField.isrc: ['ISRC'],
    TagField.upc: ['UPC', 'BARCODE'],
    TagField.mood: ['MOOD'],
    TagField.bpm: ['BPM', 'TEMPO'],
  };

  final RandomAccessFile _file;
  final int _start, _audio;
  final List<({int type, Uint8List data})> _blocks;

  (Uint8List vendor, List<Uint8List> comments) _parse() {
    final block = _blocks.where((block) => block.type == _comments).firstOrNull;
    if (block == null) return (utf8.encode('NocTune'), []);
    final data = ByteData.sublistView(block.data);
    var at = 0;
    Uint8List next() {
      final length = data.getUint32(at, Endian.little);
      at += 4 + length;
      return Uint8List.sublistView(block.data, at - length, at);
    }

    try {
      final vendor = next();
      final count = data.getUint32(at, Endian.little);
      at += 4;
      return (vendor, [for (var i = 0; i < count; i++) next()]);
    } on RangeError {
      throw const TagException("This song's tags are damaged.");
    }
  }

  static String _nameOf(Uint8List comment) {
    final equals = comment.indexOf(0x3d);
    return equals < 0
        ? ''
        : latin1.decode(comment.sublist(0, equals)).toUpperCase();
  }

  Map<TagField, String> fields() {
    final (_, comments) = _parse();
    return {
      for (final MapEntry(:key, value: names) in _names.entries)
        for (final name in names)
          if ([
                for (final comment in comments)
                  if (_nameOf(comment) == name)
                    utf8.decode(
                      comment.sublist(name.length + 1),
                      allowMalformed: true,
                    ),
              ]
              case final values when values.isNotEmpty)
            key: values.join(', '),
    };
  }

  /// The totals that stand in comments of their own.
  (int?, int?) totals() {
    final (_, comments) = _parse();
    int? read(List<String> names) {
      for (final comment in comments) {
        final name = _nameOf(comment);
        if (!names.contains(name)) continue;
        final value = utf8.decode(
          comment.sublist(name.length + 1),
          allowMalformed: true,
        );
        if (int.tryParse(value.trim()) case final total?) return total;
      }
      return null;
    }

    return (
      read(const ['TRACKTOTAL', 'TOTALTRACKS']),
      read(const ['DISCTOTAL', 'TOTALDISCS']),
    );
  }

  void apply(TagEdit edit) {
    final (vendor, comments) = _parse();
    final before = fields();
    edit.fields.forEach((field, value) {
      final names = _names[field]!;
      final at = comments.indexWhere((c) => names.contains(_nameOf(c)));
      comments.removeWhere((comment) => names.contains(_nameOf(comment)));
      final number =
          field == TagField.trackNumber || field == TagField.discNumber;
      final written = number ? withTotal(value, before[field]) : value;
      if (written.isEmpty) return;
      comments.insertAll(at < 0 ? comments.length : at, [
        for (final one in written.split(kTagValueSeparator))
          utf8.encode('${names.first}=$one'),
      ]);
    });
    final data = BytesBuilder(copy: false);
    void add(Uint8List bytes) => data
      ..add(_little(bytes.length))
      ..add(bytes);
    add(vendor);
    data.add(_little(comments.length));
    comments.forEach(add);
    final block = (type: _comments, data: data.takeBytes());
    final at = _blocks.indexWhere((block) => block.type == _comments);
    at < 0 ? _blocks.insert(1, block) : _blocks[at] = block;

    if (edit.cover case final cover?) {
      // The front cover, or one that doesn't say what it shows.
      _blocks.removeWhere(
        (block) =>
            block.type == _picture &&
            block.data.length > 3 &&
            (block.data[3] == 3 || block.data[3] == 0),
      );
      if (cover.isNotEmpty) {
        final mime = ascii.encode(pictureMime(cover));
        final picture = BytesBuilder(copy: false)
          ..add(bigEndian(3))
          ..add(bigEndian(mime.length))
          ..add(mime)
          // No description, size or colours: they are read from the picture.
          ..add(Uint8List(20))
          ..add(bigEndian(cover.length))
          ..add(cover);
        _blocks.insert(2, (type: _picture, data: picture.takeBytes()));
      }
    }
    // Kept as one, for the next change.
    _blocks
      ..removeWhere((block) => block.type == _padding)
      ..add((type: _padding, data: Uint8List(4096)));
  }

  List<TagPart> write() {
    final head = BytesBuilder(copy: false)..add(ascii.encode('fLaC'));
    for (final (index, block) in _blocks.indexed) {
      final length = block.data.length;
      if (length > 0xffffff) {
        throw const TagException('That picture is too large for this file.');
      }
      head
        ..add([
          block.type | (index == _blocks.length - 1 ? 0x80 : 0),
          length >> 16,
          length >> 8 & 0xff,
          length & 0xff,
        ])
        ..add(block.data);
    }
    return [
      if (_start > 0) TagPart.copy(0, _start),
      TagPart.bytes(head.takeBytes()),
      TagPart.copy(_audio, _file.lengthSync()),
    ];
  }
}

Uint8List _little(int value) =>
    Uint8List(4)..buffer.asByteData().setUint32(0, value, Endian.little);

Uint8List bigEndian(int value) =>
    Uint8List(4)..buffer.asByteData().setUint32(0, value);
