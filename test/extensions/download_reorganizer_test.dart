import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/data/db/app_database.dart';
import 'package:noctune/data/models/track.dart';
import 'package:noctune/data/repositories/library_repository.dart';
import 'package:noctune/features/extensions/download_reorganizer.dart';
import 'package:noctune/third_party/mornye/download_names.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(sqfliteFfiInit);

  late String root;
  setUp(() {
    final folder = Directory.systemTemp.createTempSync('noctune_files');
    addTearDown(() => folder.deleteSync(recursive: true));
    root = p.join(folder.path, 'NocTune');
    Directory(root).createSync();
  });

  /// A song file at [path] under the download folder, as the library has it.
  Track song(
    String path,
    String title, {
    String? artist = 'Mara',
    String album = 'Dawn',
    Map<String, Object?>? facts,
    bool there = true,
  }) {
    final file = File(p.joinAll([root, ...path.split('/')]));
    if (there) {
      file.parent.createSync(recursive: true);
      file.writeAsStringSync('sound of $title');
      if (facts != null) {
        File('${p.withoutExtension(file.path)}.meta.json')
            .writeAsStringSync(jsonEncode(facts));
      }
    }
    return Track(
      uri: file.path,
      fileName: p.basename(file.path),
      folder: file.parent.path,
      title: title,
      artist: artist,
      album: album,
      dateAdded: DateTime(2026),
      dateModified: DateTime(2026),
    );
  }

  String at(String path) => p.joinAll([root, ...path.split('/')]);
  List<String> files() => [
    for (final entity in Directory(root).listSync(recursive: true))
      p.relative(entity.path, from: root).replaceAll(r'\', '/'),
  ]..sort();

  const byAlbum = DownloadNaming(folders: 'artist_album');

  test('songs move with what lies beside them', () async {
    final one = song('Mara - One.flac', 'One', facts: {'isrc': 'X1'});
    File(at('Mara - One.lrc')).writeAsStringSync('[00:01.00]La');
    final plan = await planReorganization(
      root: root,
      naming: byAlbum,
      tracks: [one],
    );
    expect(plan.moves.single.target, at('Mara/Dawn/Mara - One.flac'));
    // Working it out moves nothing.
    expect(File(one.uri).existsSync(), isTrue);

    await moveSong(plan.moves.single, root: root, naming: byAlbum);
    expect(files(), [
      'Mara',
      'Mara/Dawn',
      'Mara/Dawn/Mara - One.flac',
      'Mara/Dawn/Mara - One.lrc',
      'Mara/Dawn/Mara - One.meta.json',
    ]);
    expect(File(plan.moves.single.target).readAsStringSync(), 'sound of One');
  });

  test('two songs of one name never end up in one file', () async {
    final tracks = [
      song('a.flac', 'One'),
      song('b.flac', 'One'),
      song('c.flac', 'One'),
    ];
    // A file the library doesn't know is in the way too.
    File(at('Mara - One (2).flac')).writeAsStringSync('unknown');
    const naming = DownloadNaming();
    final plan = await planReorganization(
      root: root,
      naming: naming,
      tracks: tracks,
    );
    expect(
      [for (final move in plan.moves) p.basename(move.target)],
      ['Mara - One.flac', 'Mara - One (3).flac', 'Mara - One (4).flac'],
    );
    for (final move in plan.moves) {
      await moveSong(move, root: root, naming: naming);
    }
    expect(files(), hasLength(4));
    expect(File(at('Mara - One (2).flac')).readAsStringSync(), 'unknown');

    // Done once, there is nothing left to do.
    final again = await planReorganization(
      root: root,
      naming: naming,
      tracks: [
        for (final move in plan.moves) song(p.basename(move.target), 'One'),
      ],
    );
    expect(again.moves, isEmpty);
    expect(again.already, 3);
  });

  test('a file that turned up in the meantime is not written over', () async {
    final one = song('a.flac', 'One');
    const naming = DownloadNaming();
    final plan = await planReorganization(
      root: root,
      naming: naming,
      tracks: [one],
    );
    File(at('Mara - One.flac')).writeAsStringSync('newer');
    await expectLater(
      moveSong(plan.moves.single, root: root, naming: naming),
      throwsA(isA<FileSystemException>()),
    );
    expect(File(at('Mara - One.flac')).readAsStringSync(), 'newer');
    expect(File(one.uri).readAsStringSync(), 'sound of One');
  });

  test('says which songs are left alone', () async {
    final outside = p.join(p.dirname(root), 'elsewhere.flac');
    final plan = await planReorganization(
      root: root,
      naming: const DownloadNaming(),
      tracks: [
        song('Mara - One.flac', 'One'),
        song('gone.flac', 'Two', there: false),
        song('x.flac', 'Three', artist: null),
      ],
      downloads: [outside, at('Mara - One.flac')],
    );
    expect(plan.moves, isEmpty);
    expect(
      (plan.already, plan.missing, plan.untagged, plan.outside),
      (1, 1, 1, 1),
    );
  });

  test('playlist folders are kept, as nobody knows the playlist', () async {
    final plan = await planReorganization(
      root: root,
      naming: const DownloadNaming(folders: 'playlist'),
      tracks: [song('Road Trip/old name.flac', 'One')],
    );
    expect(plan.moves.single.target, at('Road Trip/Mara - One.flac'));
    expect(plan.keepsPlaylistFolders, isTrue);
  });

  test("the album's cover goes with the last of its songs", () async {
    final tracks = [song('Old/a.flac', 'One'), song('Old/b.flac', 'Two')];
    File(at('Old/folder.jpg')).writeAsStringSync('cover');
    final plan = await planReorganization(
      root: root,
      naming: byAlbum,
      tracks: tracks,
    );
    await moveSong(plan.moves.first, root: root, naming: byAlbum);
    expect(File(at('Old/folder.jpg')).existsSync(), isTrue);
    await moveSong(plan.moves.last, root: root, naming: byAlbum);
    expect(files(), [
      'Mara',
      'Mara/Dawn',
      'Mara/Dawn/Mara - One.flac',
      'Mara/Dawn/Mara - Two.flac',
      'Mara/Dawn/folder.jpg',
    ]);
  });

  test('empty folders go, the download folder and full ones stay', () async {
    Directory(at('a/b/c')).createSync(recursive: true);
    File(at('a/kept.txt')).writeAsStringSync('mine');
    await removeEmptyFolders(at('a/b/c'), root: root);
    expect(files(), ['a', 'a/kept.txt']);
    File(at('a/kept.txt')).deleteSync();
    await removeEmptyFolders(at('a'), root: root);
    expect(Directory(root).existsSync(), isTrue);
    expect(files(), isEmpty);
  });

  test('a moved song keeps its heart, its playlists and its plays', () async {
    final db = await AppDatabase.open(
      path: inMemoryDatabasePath,
      factory: databaseFactoryFfi,
    );
    addTearDown(db.close);
    final library = LibraryRepository(db);
    final one = song('a.flac', 'One');
    // What a scan may have found at the new place already.
    final ghost = song('Mara - One.flac', 'Old', there: false);
    await library.upsertTracks([one, ghost]);
    final before = (await library.trackByUri(one.uri))!;
    await library.setFavorite(before.id, favorite: true);
    await library.recordPlay(before.id);
    final list = await library.createPlaylist('Mine');
    await library.addToPlaylist(list, before.id);

    await library.moveTrack(one.uri, ghost.uri);
    final after = (await library.tracks()).single;
    expect(after.id, before.id);
    expect(after.title, 'One');
    expect(after.uri, ghost.uri);
    expect(after.fileName, 'Mara - One.flac');
    expect(after.isFavorite, isTrue);
    expect(after.playCount, 1);
    expect((await library.playlistTracks(list)).single.id, before.id);
  });
}
