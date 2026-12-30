import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/app/providers.dart';
import 'package:noctune/core/tags/tag_editor.dart';
import 'package:noctune/data/db/app_database.dart';
import 'package:noctune/data/models/track.dart';
import 'package:noctune/data/repositories/library_repository.dart';
import 'package:noctune/features/library/scan/library_scanner.dart';
import 'package:noctune/features/library/song_files.dart';
import 'package:noctune/features/playback/analysis/audio_analysis.dart';
import 'package:noctune/features/playback/noc_audio_handler.dart';
import 'package:noctune/features/playback/volume_leveller.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../core/tags/tag_fixtures.dart';

class _Handler extends Fake implements NocAudioHandler {
  final released = <String>[];
  final described = <Track>[];

  @override
  VolumeLeveller? leveller;

  @override
  Future<void> whileLettingGo(String id, Future<void> Function() work) {
    released.add(id);
    return work();
  }

  @override
  void describeAgain(Track track) => described.add(track);
}

class _Analysis extends AudioAnalysisService {
  _Analysis(super.cacheDir);

  @override
  AnalysisRequest<void> convert(
    Track track, {
    required String to,
    required String format,
    required int bitrate,
    int maxBits = 0,
    int maxRate = 0,
    String dither = 'none',
  }) =>
      AnalysisRequest(File(to).writeAsBytes(mp4File(indexFirst: false)), () {});
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('noctune/edit_audio');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  late Directory temp;
  late AppPaths paths;
  late Database db;
  late LibraryRepository repository;
  late LibraryScanner scanner;
  late _Handler handler;
  late SongFiles files;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    temp = Directory.systemTemp.createTempSync('noctune_edit');
    paths = (
      artworkDir: p.join(temp.path, 'artwork'),
      musicDir: p.join(temp.path, 'own'),
      coverDir: p.join(temp.path, 'support', 'covers'),
    );
    Directory(paths.musicDir).createSync();
    Directory(p.join(temp.path, 'shared')).createSync();
    db = await AppDatabase.open(
      path: inMemoryDatabasePath,
      factory: databaseFactoryFfi,
    );
    repository = LibraryRepository(db);
    scanner = LibraryScanner(
      repository: repository,
      sources: const [],
      artworkDir: paths.artworkDir,
    );
    handler = _Handler();
    files = SongFiles(
      paths: paths,
      scanner: scanner,
      handler: handler,
      analysis: _Analysis(temp.path),
    );
  });

  tearDown(() async {
    messenger.setMockMethodCallHandler(channel, null);
    await db.close();
    temp.deleteSync(recursive: true);
  });

  Future<Track> song(String folder) async {
    final path = p.join(temp.path, folder, 'song.flac');
    File(path).writeAsBytesSync(flacFile());
    return (await scanner.readAgain(path, shared: false))!;
  }

  List<FileSystemEntity> left() {
    final desk = Directory(p.join(temp.path, 'support', 'edits'));
    return desk.existsSync() ? desk.listSync() : const [];
  }

  const edit = TagEdit(fields: {TagField.title: 'After'});

  test("one of NocTune's own songs changes without a question", () async {
    final track = await song('own');
    expect(track.title, 'Before');
    expect(await files.mayChange([track]), isTrue);

    final after = await files.change(track, edit);

    expect(after.id, track.id);
    expect(after.title, 'After');
    expect(readTagFields(track.uri)[TagField.title], 'After');
    expect(handler.released, ['${track.playbackUri}']);
    expect(handler.described.single.title, 'After');
    expect(left(), isEmpty);
  });

  test('songs in shared storage are asked for once, together', () async {
    final track = await song('shared');
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (call.method == 'ask') return true;
      final map = call.arguments as Map;
      File(map['from'] as String).copySync(map['path'] as String);
      return null;
    });
    final own = await song('own');
    expect(await files.mayChange([track, own]), isTrue);
    expect(calls.single.arguments, {
      'paths': [track.uri],
    });

    expect((await files.change(track, edit)).title, 'After');
    expect(left(), isEmpty);
  });

  test('a refusal leaves the song and no copy', () async {
    final track = await song('shared');
    messenger.setMockMethodCallHandler(
      channel,
      (_) async => throw PlatformException(code: 'x', message: 'No access'),
    );
    await expectLater(
      files.change(track, edit),
      throwsA(
        isA<SongFileException>().having((e) => e.message, '', 'No access'),
      ),
    );
    expect(File(track.uri).readAsBytesSync(), flacFile());
    expect(left(), isEmpty);
    expect(Directory(paths.musicDir).listSync(), isEmpty);
  });

  test('a song that broke while it was written keeps a whole copy', () async {
    final track = await song('shared');
    messenger.setMockMethodCallHandler(channel, (_) async {
      File(track.uri).writeAsBytesSync([1, 2, 3]);
      throw PlatformException(code: 'x', message: 'Full');
    });
    await expectLater(
      files.change(track, edit),
      throwsA(isA<SongFileException>()),
    );
    final kept = Directory(paths.musicDir).listSync().single;
    expect(p.basename(kept.path), 'song.flac');
    expect(readTagFields(kept.path)[TagField.title], 'After');
    expect(left(), isEmpty);
  });

  test('after a crash the song that was being written is kept whole', () async {
    final desk = Directory(p.join(temp.path, 'support', 'edits'))
      ..createSync(recursive: true);
    File(p.join(desk.path, '1.flac')).writeAsBytesSync(flacFile());
    File(p.join(desk.path, '1.flac.path')).writeAsStringSync('/music/a b.flac');
    // One that had not begun to be written is only a leftover.
    File(p.join(desk.path, '2.flac')).writeAsBytesSync(flacFile());

    await SongFiles.recover(paths);

    expect(
      [
        for (final file in Directory(paths.musicDir).listSync())
          p.basename(file.path),
      ],
      ['a b.flac'],
    );
    expect(desk.existsSync(), isFalse);
  });

  test('a file whose tags cannot be changed stays as it is', () async {
    final track = await song('own');
    File(track.uri).writeAsBytesSync(Uint8List.fromList(List.filled(200, 7)));
    await expectLater(
      files.change(track, edit),
      throwsA(isA<SongFileException>()),
    );
    expect(File(track.uri).readAsBytesSync(), List.filled(200, 7));
    expect(left(), isEmpty);
  });

  test('a converted song is a new one with the same tags', () async {
    final track = await song('own');
    messenger.setMockMethodCallHandler(
      channel,
      (_) async => throw PlatformException(code: 'edit_failed'),
    );
    final made = await files
        .convert(track, format: SongFormat.aac, bitrate: 256000)
        .result;
    expect(made.id, isNot(track.id));
    expect(p.basename(made.uri), 'song.m4a');
    expect(readTagFields(made.uri)[TagField.title], 'Before');
    expect(
      readTagFields(made.uri)[TagField.trackNumber]?.split('/').first,
      '3',
    );
    expect(File(track.uri).readAsBytesSync(), flacFile());
    expect(left(), isEmpty);
  });

  test('loudness is looked at again once its tags have changed', () async {
    final store = File(p.join(temp.path, 'loudness.tsv'))
      ..writeAsStringSync('-10.00\tfile:///a\n-12.00\tfile:///b\n');
    var gain = '-3.00 dB';
    final leveller = VolumeLeveller(
      store: store,
      readTags: (_) async => {'replaygain_track_gain': gain},
      measure: (_) async => null,
    );
    double now(String uri) =>
        leveller.gainFor(uri, byAlbum: false, preampDb: 0, boost: true);
    await leveller.look('file:///a');
    expect(now('file:///a'), -8);
    await leveller.lookAgain('file:///a');
    expect(now('file:///a'), -3);
    expect(now('file:///b'), -6);
    expect(store.readAsStringSync(), '-12.00\tfile:///b\n');
    gain = '';
    await leveller.lookAgain('file:///a');
    expect(now('file:///a'), 0);
  });
}
