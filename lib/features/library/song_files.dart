import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../app/providers.dart';
import '../../core/tags/tag_editor.dart';
import '../../core/tr.dart';
import '../../data/models/track.dart';
import '../playback/analysis/audio_analysis.dart';
import '../playback/noc_audio_handler.dart';
import 'cover_file.dart';
import 'scan/library_scanner.dart';
import 'scan/scan_controller.dart';

const _channel = MethodChannel('noctune/edit_audio');

bool get _android => defaultTargetPlatform == TargetPlatform.android;

/// Why a song's file could not be changed or made, in words for the user.
class SongFileException implements Exception {
  const SongFileException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// What a song can be converted to.
enum SongFormat {
  flac('FLAC', 'flac', 'audio/flac'),
  aac('AAC', 'm4a', 'audio/mp4');

  const SongFormat(this.label, this.extension, this.mime);
  final String label, extension, mime;
}

final songFilesProvider = Provider<SongFiles>(
  (ref) => SongFiles(
    paths: ref.watch(appPathsProvider),
    scanner: ref.watch(libraryScannerProvider),
    handler: ref.watch(audioHandlerProvider),
    analysis: ref.watch(audioAnalysisServiceProvider),
  ),
);

/// Changes the user's music files, only ever when they ask for it.
///
/// A changed song is first written whole beside the original and read back.
/// Only then does it take the original's place, and until it has, the whole
/// copy is kept, so that no song is lost half way.
class SongFiles {
  SongFiles({
    required this.paths,
    required this.scanner,
    required this.handler,
    required this.analysis,
  });

  final AppPaths paths;
  final LibraryScanner scanner;
  final NocAudioHandler handler;
  final AudioAnalysisService analysis;

  /// Where copies are made ready.
  late final _desk = _deskOf(paths);

  static Directory _deskOf(AppPaths paths) =>
      Directory(p.join(p.dirname(paths.coverDir), 'edits'));

  static const _changeable = {'.flac', '.mp3', '.m4a', '.m4b', '.mp4'};

  /// Whether the tags of [track]'s kind of file can be changed.
  static bool canChange(Track track) =>
      track.id != 0 &&
      _changeable.contains(p.extension(track.uri).toLowerCase());

  bool _isOwn(String path) => p.isWithin(paths.musicDir, path);

  /// Has the phone ask whether NocTune may change [tracks], once for all of
  /// them, where it has to. False when the user says no.
  Future<bool> mayChange(List<Track> tracks) async {
    final shared = [
      for (final track in tracks)
        if (!_isOwn(track.uri)) track.uri,
    ];
    if (shared.isEmpty) return true;
    if (!_android) {
      throw SongFileException(
        tr('On this device NocTune can only change files it imported.'),
      );
    }
    try {
      return await _channel.invokeMethod<bool>('ask', {'paths': shared}) ??
          false;
    } on PlatformException catch (error) {
      throw SongFileException(error.message ?? tr('The phone refused.'));
    }
  }

  /// Makes [edit] to [track]'s file, after [mayChange], and returns the song
  /// as the library then has it.
  Future<Track> change(Track track, TagEdit edit) async {
    final path = track.uri;
    final staged = await _place(p.extension(path));
    try {
      await _write(path, staged, edit);
      await handler.whileLettingGo(
        '${track.playbackUri}',
        () => _put(staged, path),
      );
    } on TagException catch (error) {
      throw SongFileException(error.message);
    } on FileSystemException catch (error) {
      throw SongFileException(error.osError?.message ?? error.message);
    } finally {
      final left = File(staged);
      if (left.existsSync()) left.deleteSync();
    }
    if (edit.fields.keys.any(_gains.contains)) {
      await handler.leveller?.lookAgain('${track.playbackUri}');
    }
    final fresh = await scanner.readAgain(path, shared: !_isOwn(path));
    if (fresh == null) return track;
    handler.describeAgain(fresh);
    return fresh;
  }

  static const _gains = {
    TagField.trackGain,
    TagField.trackPeak,
    TagField.albumGain,
    TagField.albumPeak,
  };

  Future<String> _place(String extension) async {
    await _desk.create(recursive: true);
    final name =
        '${DateTime.now().microsecondsSinceEpoch}'
        '${Random().nextInt(1 << 20)}';
    return p.join(_desk.path, '$name$extension');
  }

  // On its own, so that nothing but the arguments goes to the isolate.
  static Future<void> _write(String source, String target, TagEdit edit) =>
      Isolate.run(() {
        writeTagsTo(source, target, edit);
        _check(target, edit);
      });

  /// Reads the copy back before it replaces anything.
  static void _check(String path, TagEdit edit) {
    final now = readTagFields(path);
    edit.fields.forEach((field, wanted) {
      final found = now[field] ?? '';
      final number =
          field == TagField.trackNumber || field == TagField.discNumber;
      if ((number ? found.split('/').first : found) != wanted) {
        throw TagException(tr("The new song info can't be saved as it is."));
      }
    });
  }

  Future<void> _put(String staged, String path) async {
    if (_isOwn(path)) {
      await File(staged).rename(path);
      return;
    }
    // Names the song that is being written, for [recover].
    final mark = File('$staged.path');
    await mark.writeAsString(path, flush: true);
    final before = await File(path).stat();
    try {
      await _channel.invokeMethod<void>('replace', {
        'path': path,
        'from': staged,
      });
    } on PlatformException catch (error) {
      final after = await File(path).stat();
      final untouched =
          after.size == before.size && after.modified == before.modified;
      if (!untouched) {
        await _keep(paths, staged, p.basename(path));
        throw SongFileException(
          tr(
            "The song couldn't be written whole. A complete copy is kept: scan "
            'your music to see it.',
          ),
        );
      }
      throw SongFileException(error.message ?? tr('The phone refused.'));
    } finally {
      await mark.delete();
    }
  }

  /// Moves [staged] among the songs NocTune keeps itself.
  static Future<String> _keep(
    AppPaths paths,
    String staged,
    String name,
  ) async {
    await Directory(paths.musicDir).create(recursive: true);
    final stem = p.basenameWithoutExtension(name);
    final extension = p.extension(name);
    var target = p.join(paths.musicDir, name);
    for (var i = 1; File(target).existsSync(); i++) {
      target = p.join(paths.musicDir, '$stem ($i)$extension');
    }
    try {
      await File(staged).rename(target);
    } on FileSystemException {
      // Another storage volume.
      await File(staged).copy(target);
    }
    return target;
  }

  /// Clears up after the app was ended while it changed a song: when that
  /// song may be half written, its complete copy is kept. Only for the start
  /// of the app, before anything is changed.
  static Future<void> recover(AppPaths paths) async {
    final desk = _deskOf(paths);
    if (!await desk.exists()) return;
    try {
      await _recover(paths, desk);
    } on FileSystemException {
      // Tried again at the next start.
    }
  }

  static Future<void> _recover(AppPaths paths, Directory desk) async {
    final files = await desk.list().toList();
    for (final mark in files.whereType<File>()) {
      if (!mark.path.endsWith('.path')) continue;
      final staged = p.withoutExtension(mark.path);
      if (File(staged).existsSync()) {
        await _keep(paths, staged, p.basename(await mark.readAsString()));
      }
    }
    await desk.delete(recursive: true);
  }

  // ---- Converting ----

  /// Makes a copy of [track] in another format, with its tags and cover, and
  /// returns it as the library has it. The song itself is only read.
  AnalysisRequest<Track> convert(
    Track track, {
    required SongFormat format,
    required int bitrate,
  }) {
    var given = false;
    void Function()? stop;
    Future<Track> run() async {
      final bare = await _place('.${format.extension}');
      final tagged = await _place('.${format.extension}');
      try {
        final request = analysis.convert(
          track,
          to: bare,
          format: format.name,
          bitrate: bitrate,
        );
        stop = request.cancel;
        if (given) request.cancel();
        await request.result;
        final cover = await loadFullCover(
          songFile: track.uri,
          cover: track.artPath,
        );
        await _describe(track, bare, tagged, cover);
        final path = await _add(tagged, track, format);
        final made = await scanner.readAgain(path, shared: !_isOwn(path));
        if (made == null) {
          throw SongFileException(tr("The new song can't be read."));
        }
        return made;
      } on UnsupportedAudioException {
        throw SongFileException(tr("NocTune can't decode this song."));
      } on AudioAnalysisException catch (error) {
        throw SongFileException(error.message);
      } on TagException catch (error) {
        throw SongFileException(error.message);
      } on FileSystemException catch (error) {
        throw SongFileException(error.osError?.message ?? error.message);
      } finally {
        for (final path in [bare, tagged]) {
          final left = File(path);
          if (left.existsSync()) left.deleteSync();
        }
      }
    }

    return AnalysisRequest(run(), () {
      given = true;
      stop?.call();
    });
  }

  static Future<void> _describe(
    Track track,
    String bare,
    String tagged,
    Uint8List? cover,
  ) => Isolate.run(() {
    Map<TagField, String> written;
    try {
      written = readTagFields(track.uri);
    } on Exception {
      written = const {};
    }
    writeTagsTo(
      bare,
      tagged,
      TagEdit(fields: {..._known(track), ...written}, cover: cover),
    );
  });

  static Map<TagField, String> _known(Track track) => {
    TagField.title: track.title,
    TagField.artist: ?track.artist,
    TagField.album: ?track.album,
    TagField.albumArtist: ?track.albumArtist,
    TagField.genre: ?track.genre,
    if (track.year case final year?) TagField.year: '$year',
    if (track.trackNumber case final number?) TagField.trackNumber: '$number',
    if (track.discNumber case final number?) TagField.discNumber: '$number',
  };

  /// Saves a new song in the phone's Music folder, or with NocTune's own
  /// where the phone won't have it.
  Future<String> _add(String made, Track track, SongFormat format) async {
    final name =
        '${p.basenameWithoutExtension(track.fileName)}.${format.extension}';
    if (_android) {
      try {
        final path = await _channel.invokeMethod<String>('add', {
          'from': made,
          'name': name,
          'mime': format.mime,
        });
        if (path != null) return path;
      } on PlatformException {
        // Kept by NocTune instead.
      }
    }
    return _keep(paths, made, name);
  }
}
