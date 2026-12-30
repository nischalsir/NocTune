import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'tag_editor.dart';

/// A box of an MP4 file: its kind and what is in it.
class _Box {
  _Box(this.type, this.data);

  final String type;
  Uint8List data;

  Uint8List bytes() => Uint8List.fromList([
    ...bigEndian(data.length + 8),
    ...latin1.encode(type),
    ...data,
  ]);
}

/// The tags in an M4A.
class Mp4Tags {
  Mp4Tags._(this._file, this._start, this._end, this._media, this._moov);

  factory Mp4Tags.read(RandomAccessFile file) {
    final size = file.lengthSync();
    var at = 0;
    (int, int)? moov;
    int? media;
    while (at + 8 <= size) {
      file.setPositionSync(at);
      final head = file.readSync(16);
      final data = ByteData.sublistView(head);
      var length = data.getUint32(0);
      if (length == 1 && head.length == 16) length = data.getUint64(8);
      if (length == 0) length = size - at;
      if (length < 8 || at + length > size) {
        throw const TagException('This M4A is damaged.');
      }
      switch (latin1.decode(head.sublist(4, 8))) {
        case 'moov':
          moov = (at, at + length);
        case 'mdat':
          media ??= at;
        case 'moof':
          throw const TagException(
            "Song info can't be changed in this kind of M4A.",
          );
      }
      at += length;
    }
    if (moov == null || media == null) {
      throw const TagException('This M4A is damaged.');
    }
    file.setPositionSync(moov.$1 + 8);
    final body = file.readSync(moov.$2 - moov.$1 - 8);
    return Mp4Tags._(file, moov.$1, moov.$2, media, _boxes(body));
  }

  static const _names = {
    TagField.title: '\u00a9nam',
    TagField.artist: '\u00a9ART',
    TagField.album: '\u00a9alb',
    TagField.albumArtist: 'aART',
    TagField.genre: '\u00a9gen',
    TagField.year: '\u00a9day',
    TagField.composer: '\u00a9wrt',
    TagField.lyrics: '\u00a9lyr',
    TagField.comment: '\u00a9cmt',
    TagField.copyright: 'cprt',
    TagField.bpm: 'tmpo',
  };
  static const _numbers = {
    TagField.trackNumber: 'trkn',
    TagField.discNumber: 'disk',
  };

  /// The tags Apple has no name for.
  static const _gains = {
    TagField.trackGain: 'replaygain_track_gain',
    TagField.trackPeak: 'replaygain_track_peak',
    TagField.albumGain: 'replaygain_album_gain',
    TagField.albumPeak: 'replaygain_album_peak',
    TagField.label: 'label',
    TagField.isrc: 'isrc',
    TagField.upc: 'barcode',
    TagField.mood: 'mood',
  };

  final RandomAccessFile _file;

  /// Where the description of the file is in it, and where its audio is.
  final int _start, _end, _media;
  final List<_Box> _moov;

  static List<_Box> _boxes(Uint8List bytes) {
    final data = ByteData.sublistView(bytes);
    final boxes = <_Box>[];
    var at = 0;
    while (at + 8 <= bytes.length) {
      var length = data.getUint32(at);
      if (length == 0) {
        // Some files end a list with four zeros, or run to the end.
        if (bytes.skip(at).every((byte) => byte == 0)) break;
        length = bytes.length - at;
      }
      if (length < 8 || at + length > bytes.length) {
        throw const TagException("This song's tags are damaged.");
      }
      boxes.add(
        _Box(
          latin1.decode(bytes.sublist(at + 4, at + 8)),
          Uint8List.sublistView(bytes, at + 8, at + length),
        ),
      );
      at += length;
    }
    return boxes;
  }

  static Uint8List _join(Iterable<_Box> boxes, [List<int> before = const []]) {
    final out = BytesBuilder(copy: false)..add(before);
    for (final box in boxes) {
      out.add(box.bytes());
    }
    return out.takeBytes();
  }

  /// A `meta` box begins with four bytes of its own, but not in every file.
  static int _metaLead(Uint8List data) =>
      data.length >= 8 && latin1.decode(data.sublist(4, 8)) == 'hdlr' ? 0 : 4;

  static _Box? _find(List<_Box> boxes, String type) =>
      boxes.where((box) => box.type == type).firstOrNull;

  List<_Box> _items() {
    final udta = _find(_moov, 'udta');
    final meta = udta == null ? null : _find(_boxes(udta.data), 'meta');
    if (meta == null) return [];
    final list = _find(
      _boxes(Uint8List.sublistView(meta.data, _metaLead(meta.data))),
      'ilst',
    );
    return list == null ? [] : _boxes(list.data);
  }

  /// The value in a tag, after what kind of value it is.
  static Uint8List? _value(_Box item) {
    final data = _find(_boxes(item.data), 'data')?.data;
    return data == null || data.length < 8
        ? null
        : Uint8List.sublistView(data, 8);
  }

  /// The name of a tag that Apple has none of its own for.
  static String? _freeName(_Box item) {
    if (item.type != '----') return null;
    final name = _find(_boxes(item.data), 'name')?.data;
    return name == null || name.length < 4
        ? null
        : utf8.decode(name.sublist(4), allowMalformed: true).toLowerCase();
  }

  static bool _isItem(_Box item, TagField field) =>
      item.type == (_names[field] ?? _numbers[field]) ||
      (_gains[field] != null && _freeName(item) == _gains[field]) ||
      // Genres from Apple's own list are kept as a number.
      (field == TagField.genre && item.type == 'gnre');

  Map<TagField, String> fields() {
    final items = _items();
    String? text(TagField field) {
      final item = items
          .where((item) => item.type != 'gnre' && _isItem(item, field))
          .firstOrNull;
      final value = item == null ? null : _value(item);
      if (value == null) return null;
      if (_numbers.containsKey(field)) {
        if (value.length < 4) return null;
        final data = ByteData.sublistView(value);
        final number = data.getUint16(2);
        final total = value.length < 6 ? 0 : data.getUint16(4);
        return number == 0
            ? null
            : total == 0
            ? '$number'
            : '$number/$total';
      }
      if (field == TagField.bpm) {
        final beats = value.fold(0, (sum, byte) => sum << 8 | byte);
        return beats == 0 ? null : '$beats';
      }
      return utf8.decode(value, allowMalformed: true);
    }

    return {for (final field in TagField.values) field: ?text(field)};
  }

  static _Box _item(String type, int kind, List<int> value) => _Box(
    type,
    _Box(
      'data',
      Uint8List.fromList([...bigEndian(kind), 0, 0, 0, 0, ...value]),
    ).bytes(),
  );

  static _Box _free(String name, String value) => _Box(
    '----',
    _join([
      _Box(
        'mean',
        Uint8List.fromList([0, 0, 0, 0, ...ascii.encode('com.apple.iTunes')]),
      ),
      _Box('name', Uint8List.fromList([0, 0, 0, 0, ...ascii.encode(name)])),
      _Box(
        'data',
        Uint8List.fromList([
          ...bigEndian(1),
          0,
          0,
          0,
          0,
          ...utf8.encode(value),
        ]),
      ),
    ]),
  );

  void apply(TagEdit edit) {
    final items = _items();
    void replace(bool Function(_Box) old, _Box? item) {
      final at = items.indexWhere(old);
      items.removeWhere(old);
      if (item != null) items.insert(at < 0 ? items.length : at, item);
    }

    edit.fields.forEach((field, value) {
      _Box? item;
      if (value.isNotEmpty) {
        if (_numbers[field] case final type?) {
          final before = items
              .where((item) => item.type == type)
              .map(_value)
              .firstOrNull;
          final written = Uint8List(field == TagField.trackNumber ? 8 : 6);
          // Its total stays.
          if (before != null && before.length >= 6) {
            written.setRange(0, 6, before);
          }
          final parts = value.split('/');
          final number = int.tryParse(parts.first.trim());
          if (number == null || number > 0xffff) {
            throw const TagException('Track and disc have to be numbers.');
          }
          final data = written.buffer.asByteData()..setUint16(2, number);
          final total = int.tryParse(parts.last.trim());
          if (parts.length == 2 && total != null && data.getUint16(4) == 0) {
            data.setUint16(4, min(total, 0xffff));
          }
          item = _item(type, 0, written);
        } else if (field == TagField.bpm) {
          final beats = double.tryParse(value)?.round() ?? 0;
          if (beats > 0 && beats <= 0xffff) {
            item = _item('tmpo', 21, [beats >> 8, beats & 0xff]);
          }
        } else if (_gains[field] case final name?) {
          item = _free(name, value);
        } else {
          item = _item(_names[field]!, 1, utf8.encode(value));
        }
      }
      replace((item) => _isItem(item, field), item);
    });
    if (edit.cover case final cover?) {
      replace(
        (item) => item.type == 'covr',
        cover.isEmpty
            ? null
            : _item('covr', pictureMime(cover) == 'image/png' ? 14 : 13, cover),
      );
    }
    _put(items);
  }

  /// Puts [items] where the tags are, or makes the place for them.
  void _put(List<_Box> items) {
    final list = _Box('ilst', _join(items));
    final udta = _find(_moov, 'udta');
    final around = udta == null ? <_Box>[] : _boxes(udta.data);
    final meta = _find(around, 'meta');
    if (meta == null) {
      around.add(
        _Box(
          'meta',
          _join(
            [
              _Box(
                'hdlr',
                Uint8List.fromList([
                  ...Uint8List(8),
                  ...ascii.encode('mdirappl'),
                  ...Uint8List(9),
                ]),
              ),
              list,
            ],
            const [0, 0, 0, 0],
          ),
        ),
      );
    } else {
      final lead = _metaLead(meta.data);
      final inside = _boxes(Uint8List.sublistView(meta.data, lead));
      final at = inside.indexWhere((box) => box.type == 'ilst');
      at < 0 ? inside.add(list) : inside[at] = list;
      meta.data = _join(inside, meta.data.sublist(0, lead));
    }
    final data = _join(around);
    udta == null ? _moov.add(_Box('udta', data)) : udta.data = data;
  }

  /// Moves the places the audio is found at in [box] by [shift], for those
  /// that come after this description.
  void _shift(_Box box, int shift) {
    if (const {'trak', 'mdia', 'minf', 'stbl'}.contains(box.type)) {
      final inside = _boxes(box.data);
      for (final inner in inside) {
        _shift(inner, shift);
      }
      box.data = _join(inside);
    } else if (box.type == 'stco' || box.type == 'co64') {
      final wide = box.type == 'co64';
      final bytes = Uint8List.fromList(box.data);
      final data = ByteData.sublistView(bytes);
      final count = data.getUint32(4);
      for (var i = 0; i < count; i++) {
        final at = 8 + i * (wide ? 8 : 4);
        final place = wide ? data.getUint64(at) : data.getUint32(at);
        if (place < _end) continue;
        if (!wide && place + shift > 0xffffffff) {
          throw const TagException('This M4A is too large to change.');
        }
        wide
            ? data.setUint64(at, place + shift)
            : data.setUint32(at, place + shift);
      }
      box.data = bytes;
    }
  }

  List<TagPart> write() {
    if (_media > _start) {
      final shift = _join(_moov).length + 8 - (_end - _start);
      if (shift != 0) {
        for (final box in _moov) {
          _shift(box, shift);
        }
      }
    }
    return [
      TagPart.copy(0, _start),
      TagPart.bytes(_Box('moov', _join(_moov)).bytes()),
      TagPart.copy(_end, _file.lengthSync()),
    ];
  }
}
