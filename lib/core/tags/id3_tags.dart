import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'tag_editor.dart';

int _synchsafe(List<int> bytes, int at) =>
    bytes[at] << 21 | bytes[at + 1] << 14 | bytes[at + 2] << 7 | bytes[at + 3];

/// How long the ID3v2 tag at the start of [file] is; 0 without one.
int id3Length(RandomAccessFile file) {
  file.setPositionSync(0);
  final head = file.readSync(10);
  if (head.length < 10 || latin1.decode(head.sublist(0, 3)) != 'ID3') return 0;
  if (head.skip(6).any((byte) => byte > 0x7f)) return 0;
  final footer = head[3] == 4 && head[5] & 0x10 != 0 ? 10 : 0;
  return 10 + _synchsafe(head, 6) + footer;
}

/// The tag in front of an MP3's audio, and the small old one after it.
class Id3Tags {
  Id3Tags._(this._file, this._length, this._version, this._frames, this._old);

  factory Id3Tags.read(RandomAccessFile file) {
    final length = id3Length(file);
    final size = file.lengthSync();
    Uint8List? old;
    if (size >= 128) {
      file.setPositionSync(size - 128);
      final tail = file.readSync(128);
      if (latin1.decode(tail.sublist(0, 3)) == 'TAG') old = tail;
    }
    if (length == 0) return Id3Tags._(file, 0, 4, _fromOld(old), old);
    file.setPositionSync(0);
    final tag = file.readSync(length);
    final version = tag[3];
    if (version != 3 && version != 4) {
      throw const TagException(
        "This song's tags are in an old form NocTune can't change.",
      );
    }
    if (tag.length < length) {
      throw const TagException("This song's tags are damaged.");
    }
    final flags = tag[5];
    final unsynced = flags & 0x80 != 0;
    var body = Uint8List.sublistView(tag, 10, 10 + _synchsafe(tag, 6));
    if (unsynced && version == 3) body = _resync(body);
    var at = 0;
    if (flags & 0x40 != 0 && body.length > 4) {
      at = version == 4
          ? _synchsafe(body, 0)
          : 4 + ByteData.sublistView(body).getUint32(0);
    }
    return Id3Tags._(file, length, version, [
      ..._framesOf(body, at, version, unsynced && version == 4),
    ], old);
  }

  static const _ids = {
    TagField.title: 'TIT2',
    TagField.artist: 'TPE1',
    TagField.album: 'TALB',
    TagField.albumArtist: 'TPE2',
    TagField.genre: 'TCON',
    TagField.trackNumber: 'TRCK',
    TagField.discNumber: 'TPOS',
    TagField.composer: 'TCOM',
    TagField.label: 'TPUB',
    TagField.copyright: 'TCOP',
    TagField.isrc: 'TSRC',
    TagField.mood: 'TMOO',
    TagField.bpm: 'TBPM',
  };
  static const _years = ['TDRC', 'TYER'];

  /// The tags that have no place of their own, by the names they go by.
  static const _gains = {
    TagField.trackGain: 'REPLAYGAIN_TRACK_GAIN',
    TagField.trackPeak: 'REPLAYGAIN_TRACK_PEAK',
    TagField.albumGain: 'REPLAYGAIN_ALBUM_GAIN',
    TagField.albumPeak: 'REPLAYGAIN_ALBUM_PEAK',
    TagField.upc: 'BARCODE',
  };

  final RandomAccessFile _file;
  final int _length, _version;
  final List<_Frame> _frames;
  final Uint8List? _old;

  static final _frameId = RegExp(r'^[A-Z0-9]{4}$');

  static Iterable<_Frame> _framesOf(
    Uint8List body,
    int at,
    int version,
    bool unsynced,
  ) sync* {
    final data = ByteData.sublistView(body);
    bool starts(int at) =>
        at == body.length ||
        (at < body.length && body[at] == 0) ||
        (at + 10 <= body.length &&
            _frameId.hasMatch(latin1.decode(body.sublist(at, at + 4))));
    while (at + 10 <= body.length && body[at] != 0) {
      final id = latin1.decode(body.sublist(at, at + 4));
      var size = data.getUint32(at + 4);
      if (version == 4) {
        // Some programs write the size the way version 3 does.
        final safe = _synchsafe(body, at + 4);
        final plain = body.sublist(at + 4, at + 8).any((byte) => byte > 0x7f);
        if (!plain && (starts(at + 10 + safe) || !starts(at + 10 + size))) {
          size = safe;
        }
      }
      final end = at + 10 + size;
      if (!_frameId.hasMatch(id) || end > body.length) {
        throw const TagException("This song's tags are damaged.");
      }
      final kind = body[at + 8];
      var format = body[at + 9];
      var content = Uint8List.sublistView(body, at + 10, end);
      if (version == 4 && (unsynced || format & 0x02 != 0)) {
        content = _resync(content);
        format &= ~0x02;
      }
      if (version == 4 && format == 0x01 && content.length >= 4) {
        // Led only by how long it is.
        content = Uint8List.sublistView(content, 4);
        format = 0;
      }
      yield _Frame(id, kind, format, content);
      at = end;
    }
  }

  /// Takes out the zeros that kept old players from mistaking the tag for
  /// audio.
  static Uint8List _resync(Uint8List bytes) {
    final out = BytesBuilder();
    for (var i = 0; i < bytes.length; i++) {
      out.addByte(bytes[i]);
      if (bytes[i] == 0xff && i + 1 < bytes.length && bytes[i + 1] == 0) i++;
    }
    return out.takeBytes();
  }

  static String _oldText(Uint8List old, int at, int length) =>
      latin1.decode(old.sublist(at, at + length)).split('\x00').first.trim();

  /// What the small tag at the end says, for a file that has only that one.
  static List<_Frame> _fromOld(Uint8List? old) => [
    if (old != null)
      for (final (id, at, length) in const [
        ('TIT2', 3, 30),
        ('TPE1', 33, 30),
        ('TALB', 63, 30),
        ('TDRC', 93, 4),
      ])
        if (_oldText(old, at, length) case final text when text.isNotEmpty)
          _Frame(id, 0, 0, _text(text, 4)),
  ];

  static Uint8List _text(String text, int version) => version == 4
      ? Uint8List.fromList([3, ...utf8.encode(text)])
      : text.codeUnits.every((unit) => unit < 0x80)
      ? Uint8List.fromList([0, ...text.codeUnits])
      : Uint8List.fromList([1, ..._wide(text)]);

  static List<int> _wide(String text) => [
    0xff,
    0xfe,
    for (final unit in text.codeUnits) ...[unit & 0xff, unit >> 8],
  ];

  static String _decode(int encoding, Uint8List bytes) {
    if (encoding == 0) return latin1.decode(bytes);
    if (encoding == 3) return utf8.decode(bytes, allowMalformed: true);
    var big = encoding == 2;
    var at = 0;
    if (bytes.length >= 2 && bytes[0] + bytes[1] == 0x1fd) {
      big = bytes[0] == 0xfe;
      at = 2;
    }
    return String.fromCharCodes([
      for (; at + 1 < bytes.length; at += 2)
        big ? bytes[at] << 8 | bytes[at + 1] : bytes[at + 1] << 8 | bytes[at],
    ]);
  }

  /// The texts in [bytes], which begin with how they are written.
  static List<String> _texts(Uint8List bytes) => bytes.isEmpty
      ? const []
      : [
          for (final text in _decode(
            bytes[0],
            Uint8List.sublistView(bytes, 1),
          ).split('\x00'))
            text.startsWith('\ufeff') ? text.substring(1) : text,
        ];

  /// Lyrics carry a language before their name and their text.
  static List<String> _lyrics(Uint8List bytes) => bytes.length < 5
      ? const []
      : _texts(Uint8List.fromList([bytes[0], ...bytes.skip(4)]));

  static bool _isNamed(_Frame frame, String name) =>
      frame.id == 'TXXX' &&
      frame.readable &&
      _texts(frame.data).firstOrNull?.toUpperCase() == name;

  /// Some programs keep lyrics under a name of their own.
  static bool _isLyrics(_Frame frame) =>
      frame.id == 'USLT' ||
      _isNamed(frame, 'LYRICS') ||
      _isNamed(frame, 'UNSYNCEDLYRICS');

  Map<TagField, String> fields() {
    String? text(String id) {
      final frame = _frames.where((f) => f.id == id && f.readable).firstOrNull;
      if (frame == null) return null;
      final texts = _texts(frame.data).where((text) => text.isNotEmpty);
      return texts.isEmpty ? null : texts.join(', ');
    }

    return {
      for (final MapEntry(:key, value: id) in _ids.entries) key: ?text(id),
      TagField.year: ?(text('TDRC') ?? text('TYER')),
      for (final MapEntry(:key, value: name) in _gains.entries)
        for (final frame in _frames)
          if (_isNamed(frame, name)) key: _texts(frame.data).skip(1).join(),
      for (final frame in _frames)
        if (frame.id == 'COMM' && frame.readable)
          TagField.comment: _lyrics(frame.data).skip(1).join('\n'),
      for (final frame in _frames)
        if (frame.id != 'USLT' && _isLyrics(frame))
          TagField.lyrics: _texts(frame.data).skip(1).join('\n'),
      for (final frame in _frames)
        if (frame.id == 'USLT' && frame.readable)
          TagField.lyrics: _lyrics(frame.data).skip(1).join('\n'),
    };
  }

  void apply(TagEdit edit) {
    final before = fields();
    void replace(bool Function(_Frame) old, String id, Uint8List? data) {
      final at = _frames.indexWhere(old);
      _frames.removeWhere(old);
      if (data == null) return;
      _frames.insert(at < 0 ? _frames.length : at, _Frame(id, 0, 0, data));
    }

    edit.fields.forEach((field, value) {
      if (_gains[field] case final name?) {
        replace(
          (frame) => _isNamed(frame, name),
          'TXXX',
          value.isEmpty ? null : _text('$name\x00$value', _version),
        );
      } else if (field == TagField.lyrics || field == TagField.comment) {
        final lyrics = field == TagField.lyrics;
        replace(
          lyrics ? _isLyrics : (frame) => frame.id == 'COMM',
          lyrics ? 'USLT' : 'COMM',
          value.isEmpty
              ? null
              : Uint8List.fromList(
                  _version == 4
                      ? [3, ...ascii.encode('und'), 0, ...utf8.encode(value)]
                      : [
                          1,
                          ...ascii.encode('und'),
                          ..._wide(''),
                          0,
                          0,
                          ..._wide(value),
                        ],
                ),
        );
      } else if (field == TagField.year) {
        replace(
          (frame) => _years.contains(frame.id),
          _version == 4 ? 'TDRC' : 'TYER',
          value.isEmpty ? null : _text(value, _version),
        );
      } else {
        final id = _ids[field]!;
        final number =
            field == TagField.trackNumber || field == TagField.discNumber;
        final written = number ? withTotal(value, before[field]) : value;
        replace(
          (frame) => frame.id == id,
          id,
          written.isEmpty ? null : _text(written, _version),
        );
      }
    });

    if (edit.cover case final cover?) {
      // The front cover, or one that doesn't say what it shows.
      bool front(_Frame frame) {
        if (frame.id != 'APIC' || !frame.readable) return false;
        final mimeEnd = frame.data.indexOf(0, 1);
        final kind = mimeEnd < 0 || mimeEnd + 1 >= frame.data.length
            ? 0
            : frame.data[mimeEnd + 1];
        return kind == 3 || kind == 0;
      }

      replace(
        front,
        'APIC',
        cover.isEmpty
            ? null
            : Uint8List.fromList([
                0,
                ...ascii.encode(pictureMime(cover)),
                0,
                3,
                0,
                ...cover,
              ]),
      );
    }

    // The small tag says the same, as far as it can.
    final old = _old;
    if (old == null) return;
    for (final (field, at, length) in const [
      (TagField.title, 3, 30),
      (TagField.artist, 33, 30),
      (TagField.album, 63, 30),
      (TagField.year, 93, 4),
    ]) {
      final value = edit.fields[field];
      if (value == null) continue;
      old.fillRange(at, at + length, 0);
      final units = [
        for (final unit in value.codeUnits) unit < 0x100 ? unit : 0x3f,
      ];
      old.setAll(at, units.take(length));
    }
  }

  List<TagPart> write() {
    final body = BytesBuilder(copy: false);
    for (final frame in _frames) {
      body
        ..add(ascii.encode(frame.id))
        ..add(
          _version == 4
              ? _safe(frame.data.length)
              : bigEndian(frame.data.length),
        )
        ..addByte(frame.kind)
        ..addByte(frame.format)
        ..add(frame.data);
    }
    body.add(Uint8List(1024));
    if (body.length >= 1 << 28) {
      throw const TagException('That picture is too large for this file.');
    }
    final end = _file.lengthSync() - (_old == null ? 0 : 128);
    return [
      TagPart.bytes(
        Uint8List.fromList([
          ...ascii.encode('ID3'),
          _version,
          0,
          0,
          ..._safe(body.length),
        ]),
      ),
      TagPart.bytes(body.takeBytes()),
      TagPart.copy(_length, end),
      if (_old case final old?) TagPart.bytes(old),
    ];
  }

  static List<int> _safe(int value) => [
    value >> 21 & 0x7f,
    value >> 14 & 0x7f,
    value >> 7 & 0x7f,
    value & 0x7f,
  ];
}

class _Frame {
  const _Frame(this.id, this.kind, this.format, this.data);

  final String id;

  /// The frame's two flag bytes.
  final int kind, format;
  final Uint8List data;

  /// Neither packed nor encrypted, nor led by further bytes.
  bool get readable => format == 0;
}
