import 'dart:convert';
import 'dart:typed_data';

/// What stands for the sound in the small files made here.
final fixtureAudio = Uint8List.fromList([
  0xff,
  0xfb,
  for (var i = 0; i < 3000; i++) (i * 7 + i ~/ 256) % 251,
]);

List<int> _big(int value) => [
  value >> 24 & 0xff,
  value >> 16 & 0xff,
  value >> 8 & 0xff,
  value & 0xff,
];

Uint8List flacFile() {
  List<int> little(int value) => _big(value).reversed.toList();
  List<int> block(int type, List<int> data, {bool last = false}) => [
    type | (last ? 0x80 : 0),
    ..._big(data.length).skip(1),
    ...data,
  ];
  final comments = [
    'TITLE=Before',
    'tracknumber=3/12',
    'MOOD=Late at night',
  ].map(utf8.encode);
  return Uint8List.fromList([
    ...ascii.encode('fLaC'),
    ...block(0, [
      16,
      0,
      16,
      0,
      ...List.filled(6, 0),
      0x0a,
      0xc4,
      0x42,
      0xf0,
      ...List.filled(20, 0),
    ]),
    ...block(4, [
      ...little(4),
      ...ascii.encode('Test'),
      ...little(comments.length),
      for (final comment in comments) ...[
        ...little(comment.length),
        ...comment,
      ],
    ]),
    ...block(1, List.filled(16, 0), last: true),
    ...fixtureAudio,
  ]);
}

Uint8List mp3File({
  required int version,
  bool old = false,
  String? namedLyrics,
}) {
  List<int> size(int value) => [
    value >> 21 & 0x7f,
    value >> 14 & 0x7f,
    value >> 7 & 0x7f,
    value & 0x7f,
  ];
  List<int> frame(String id, String text) => [
    ...ascii.encode(id),
    ...(version == 4 ? size : _big)(text.length + 1),
    0,
    0,
    0,
    ...latin1.encode(text),
  ];
  final body = [
    ...frame('TIT2', 'Before'),
    ...frame('TXXX', 'MOOD\x00Late at night'),
    if (namedLyrics != null) ...frame('TXXX', 'lyrics\x00$namedLyrics'),
    ...List.filled(20, 0),
  ];
  return Uint8List.fromList([
    if (version > 0) ...[
      ...ascii.encode('ID3'),
      version,
      0,
      0,
      ...size(body.length),
      ...body,
    ],
    ...fixtureAudio,
    if (old) ...[
      ...ascii.encode('TAG'),
      for (final (text, length) in const [
        ('Old title', 30),
        ('Old artist', 30),
        ('Old album', 30),
        ('1999', 4),
        ('', 30),
      ])
        ...latin1.encode(text.padRight(length, '\x00')),
      12,
    ],
  ]);
}

List<int> _box(String name, List<int> data) => [
  ..._big(8 + data.length),
  ...latin1.encode(name),
  ...data,
];

Uint8List mp4File({required bool indexFirst}) {
  final type = _box('ftyp', [...ascii.encode('M4A '), 0, 0, 0, 0]);
  final sound = _box('mdat', fixtureAudio);
  List<int> index(int offset) => _box(
    'moov',
    _box(
      'trak',
      _box(
        'mdia',
        _box(
          'minf',
          _box('stbl', _box('stco', [0, 0, 0, 0, ..._big(1), ..._big(offset)])),
        ),
      ),
    ),
  );
  final length = index(0).length;
  return Uint8List.fromList([
    ...type,
    if (indexFirst) ...index(type.length + length + 8),
    ...sound,
    if (!indexFirst) ...index(type.length + 8),
  ]);
}

/// Where the index of the MP4 in [bytes] says its sound begins.
int mp4Offset(Uint8List bytes) {
  final at = latin1.decode(bytes).indexOf('stco');
  return ByteData.sublistView(bytes).getUint32(at + 12);
}
