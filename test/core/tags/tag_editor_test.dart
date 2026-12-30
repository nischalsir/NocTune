import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/core/loudness_tags.dart';
import 'package:noctune/core/tags/tag_editor.dart';
import 'package:path/path.dart' as p;

import 'tag_fixtures.dart';

/// Whether [audio] is in [file] once, whole.
bool _holds(Uint8List file, Uint8List audio) =>
    latin1.decode(file).split(latin1.decode(audio)).length == 2;

void main() {
  late Directory folder;
  setUp(() => folder = Directory.systemTemp.createTempSync('tags'));
  tearDown(() => folder.deleteSync(recursive: true));

  String save(String name, Uint8List bytes) {
    final path = p.join(folder.path, name);
    File(path).writeAsBytesSync(bytes);
    return path;
  }

  final cover = Uint8List.fromList([0x89, 0x50, 0x4e, 0x47, 9, 8, 7, 6, 5]);
  const edit = {
    TagField.title: 'Tränen 東京',
    TagField.artist: 'New Artist',
    TagField.album: 'Album',
    TagField.albumArtist: 'Everyone',
    TagField.genre: 'Ambient',
    TagField.year: '2021',
    TagField.trackNumber: '7',
    TagField.discNumber: '2',
    TagField.composer: 'Somebody',
    TagField.lyrics: 'One line\nand another',
    TagField.trackGain: '-6.50 dB',
    TagField.trackPeak: '0.988000',
    TagField.mood: 'Dreamy',
    TagField.bpm: '96',
  };

  final files = {
    'flac': ('a.flac', flacFile()),
    'mp3 of version 3': ('b.mp3', mp3File(version: 3)),
    'mp3 of version 4': ('c.mp3', mp3File(version: 4)),
    'mp3 with only the old tag': ('d.mp3', mp3File(version: 0, old: true)),
    'mp3 with nothing': ('e.mp3', mp3File(version: 0)),
    'm4a': ('f.m4a', mp4File(indexFirst: false)),
    'm4a with its index first': ('g.m4a', mp4File(indexFirst: true)),
  };

  for (final MapEntry(key: name, value: (file, bytes)) in files.entries) {
    test('$name: every field is written and the sound stays', () {
      final source = save(file, bytes);
      final target = p.join(folder.path, 'new_$file');
      writeTagsTo(source, target, TagEdit(fields: edit, cover: cover));

      final now = readTagFields(target);
      for (final MapEntry(:key, :value) in edit.entries) {
        expect(now[key]?.split('/').first, value, reason: '$key');
      }
      final written = File(target).readAsBytesSync();
      expect(_holds(written, fixtureAudio), isTrue);
      expect(_holds(written, cover), isTrue);
      expect(File(source).readAsBytesSync(), bytes);
    });

    test('$name: fields and the cover can be taken out again', () {
      final source = save(file, bytes);
      final full = p.join(folder.path, 'full_$file');
      final bare = p.join(folder.path, 'bare_$file');
      writeTagsTo(source, full, TagEdit(fields: edit, cover: cover));
      writeTagsTo(
        full,
        bare,
        TagEdit(
          fields: {for (final field in edit.keys) field: ''},
          cover: Uint8List(0),
        ),
      );
      final left = readTagFields(bare);
      for (final field in edit.keys) {
        expect(left[field] ?? '', '', reason: '$field');
      }
      final written = File(bare).readAsBytesSync();
      expect(_holds(written, fixtureAudio), isTrue);
      expect(_holds(written, cover), isFalse);
    });
  }

  test('an album says how many tracks and discs it has', () {
    for (final (file, bytes) in files.values) {
      final source = save(file, bytes);
      final target = p.join(folder.path, 'new_$file');
      const numbers = {TagField.trackNumber: '7/12', TagField.discNumber: '2/3'};
      writeTagsTo(source, target, const TagEdit(fields: numbers));
      expect(readAlbumTotals(target), (tracks: 12, discs: 3), reason: file);
    }
  });

  for (final name in ['m4a', 'm4a with its index first']) {
    test('$name: the index still points at the sound', () {
      final (file, bytes) = files[name]!;
      final target = p.join(folder.path, 'new_$file');
      writeTagsTo(
        save(file, bytes),
        target,
        TagEdit(fields: edit, cover: cover),
      );
      final written = File(target).readAsBytesSync();
      final at = mp4Offset(written);
      expect(written.sublist(at, at + fixtureAudio.length), fixtureAudio);
    });
  }

  test('the old tag of an MP3 is read, and changed along', () {
    final source = save('old.mp3', mp3File(version: 0, old: true));
    expect(readTagFields(source), {
      TagField.title: 'Old title',
      TagField.artist: 'Old artist',
      TagField.album: 'Old album',
      TagField.year: '1999',
    });
    final target = p.join(folder.path, 'new.mp3');
    writeTagsTo(
      source,
      target,
      const TagEdit(fields: {TagField.title: 'Newer'}),
    );
    final bytes = File(target).readAsBytesSync();
    final tail = latin1.decode(bytes.sublist(bytes.length - 128));
    expect(tail.substring(0, 33), 'TAGNewer'.padRight(33, '\x00'));
    expect(tail.substring(33, 43), 'Old artist');
    expect(readTagFields(target)[TagField.artist], 'Old artist');
  });

  test('tags NocTune knows nothing of stay', () {
    for (final key in ['flac', 'mp3 of version 3', 'mp3 of version 4']) {
      final (file, bytes) = files[key]!;
      final target = p.join(folder.path, 'new_$file');
      writeTagsTo(save(file, bytes), target, const TagEdit(fields: edit));
      expect(
        latin1.decode(File(target).readAsBytesSync()),
        contains('Late at night'),
        reason: key,
      );
    }
  });

  test('lyrics another program kept under their name are replaced', () {
    final source = save('l.mp3', mp3File(version: 4, namedLyrics: 'la la'));
    expect(readTagFields(source)[TagField.lyrics], 'la la');
    final target = p.join(folder.path, 'new.mp3');
    writeTagsTo(
      source,
      target,
      const TagEdit(fields: {TagField.lyrics: 'oh oh'}),
    );
    expect(readTagFields(target)[TagField.lyrics], 'oh oh');
    expect(
      latin1.decode(File(target).readAsBytesSync()),
      isNot(contains('la la')),
    );
  });

  test('the total of a track number stays', () {
    final source = save('t.flac', flacFile());
    final target = p.join(folder.path, 'n.flac');
    expect(readTagFields(source)[TagField.trackNumber], '3/12');
    writeTagsTo(
      source,
      target,
      const TagEdit(fields: {TagField.trackNumber: '4'}),
    );
    expect(readTagFields(target)[TagField.trackNumber], '4/12');
  });

  test('a total that comes with a number is written where there was none', () {
    for (final MapEntry(:key, value: (file, bytes)) in files.entries) {
      String edited(String path, String number) {
        final target = p.join(folder.path, '${number.length}_$file');
        writeTagsTo(
          path,
          target,
          TagEdit(fields: {TagField.trackNumber: number}),
        );
        return target;
      }

      final none = edited(save(file, bytes), '');
      final first = edited(none, '4/9');
      expect(readTagFields(first)[TagField.trackNumber], '4/9', reason: key);
      final second = edited(first, '5/123');
      expect(readTagFields(second)[TagField.trackNumber], '5/9', reason: key);
    }
  });

  test('other files are refused and damaged ones too', () {
    final other = save('x.ogg', Uint8List.fromList(utf8.encode('OggS' * 20)));
    final broken = save('y.flac', flacFile().sublist(0, 60));
    for (final path in [other, broken]) {
      expect(() => readTagFields(path), throwsA(isA<TagException>()));
    }
  });

  test('songs together are as loud as their loud parts', () {
    // A power of 1 is -0.691 LUFS.
    final loud = Float64List.fromList(List.filled(100, 1));
    final quiet = Float64List.fromList(List.filled(100, 0.5));
    final still = Float64List(1000);
    expect(togetherLufs([loud]), closeTo(-0.691, 0.001));
    expect(togetherLufs([loud, quiet, still]), closeTo(-1.940, 0.001));
    expect(togetherLufs([still]), isNull);
    expect(trackGainTags(-9.5, 0.9), {
      TagField.trackGain: '-8.50 dB',
      TagField.trackPeak: '0.900000',
    });
  });
}
