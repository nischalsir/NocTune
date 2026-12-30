import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../app/providers.dart';
import '../../core/app_log.dart';
import '../../core/audio_format.dart';
import '../../core/kept_options.dart';
import '../../core/loudness_tags.dart';
import '../../core/tags/tag_editor.dart';
import '../../data/models/track.dart';
import '../../third_party/mornye/download_names.dart';
import '../library/scan/discovered_file.dart';
import '../library/scan/library_sources.dart';
import '../library/scan/track_reader.dart';
import '../playback/analysis/audio_analysis.dart';
import 'download_options.dart';
import 'extension_channel.dart';
import 'extension_controller.dart';
import 'extension_models.dart';

/// The playlist a song is downloaded from, and its place there from 1 on.
typedef FromPlaylist = ({String name, int position});

/// What lies beside a song and goes where it goes.
const kSongSidecars = ['.lrc', '.cover.jpg', '.meta.json'];

/// The folder downloads go to: the chosen one, or the one NocTune keeps in
/// its own storage.
String downloadFolder(KeptOptions options, String musicDir) {
  final chosen = options.of(DownloadOptions.folder);
  return chosen.isEmpty ? p.join(musicDir, 'Extensions') : chosen;
}

/// Whether any kind of file can be put in [folder], which Android only allows
/// in some of the shared folders.
Future<bool> canSaveIn(String folder) async {
  final probe = File(
    p.join(folder, '.noctune-${DateTime.now().microsecondsSinceEpoch}.json'),
  );
  try {
    await probe.parent.create(recursive: true);
    await probe.writeAsString('{}', flush: true);
    return true;
  } on FileSystemException {
    return false;
  } finally {
    try {
      await probe.delete();
    } on FileSystemException {
      // It was never made.
    }
  }
}

final downloadFinisherProvider = Provider<DownloadFinisher>((ref) {
  final paths = ref.watch(appPathsProvider);
  return DownloadFinisher(
    options: () => ref.read(keptOptionsProvider),
    musicDir: paths.musicDir,
    stagingDir: p.join(p.dirname(paths.coverDir), 'downloading'),
    analysis: ref.watch(audioAnalysisServiceProvider),
    channel: ref.watch(extensionChannelProvider),
  );
});

/// Makes a song that was just downloaded what the settings ask for: converts
/// it, writes its tags, and files it under its name.
///
/// Songs are downloaded into a folder of their own first, so that the library
/// never sees half of one. Should a step fail, the song goes on without it.
class DownloadFinisher {
  DownloadFinisher({
    required this.options,
    required this.musicDir,
    required this.stagingDir,
    required this.analysis,
    required this.channel,
    this.shrink = shrinkArtworkOnPlatform,
  });

  final KeptOptions Function() options;
  final String musicDir, stagingDir;
  final AudioAnalysisService analysis;
  final ExtensionChannel channel;
  final Future<bool> Function(String source, String target, {int maxSize})
  shrink;

  static var _count = 0;

  /// An empty folder for one download.
  Future<Directory> stage() async {
    final name = '${DateTime.now().microsecondsSinceEpoch}-${_count++}';
    return Directory(p.join(stagingDir, name)).create(recursive: true);
  }

  /// Takes away what downloads left that never came to an end. Only for the
  /// start of the app.
  Future<void> clearStage() async {
    try {
      await Directory(stagingDir).delete(recursive: true);
    } on FileSystemException {
      // There was nothing.
    }
  }

  /// Returns where the song at [path] ends up. [replaces] is the file of an
  /// earlier download of it.
  Future<String> finish(
    String path, {
    required ExtensionTrackResult track,
    String provider = '',
    String quality = '',
    FromPlaylist? playlist,
    String? replaces,
  }) async {
    final options = this.options();
    final facts = await readSongFacts(path);
    var song = path;
    if (options.of(DownloadOptions.convert)) {
      try {
        song = await _convert(path, options);
      } on Object catch (error) {
        _warn('convert', path, error);
      }
    }
    var tagged = false;
    if (options.of(DownloadOptions.embed)) {
      try {
        tagged = await _tag(
          song,
          options,
          facts,
          track,
          original: song == path ? null : path,
        );
      } on Object catch (error) {
        _warn('tag', song, error);
      }
    }
    if (song != path) await _delete(path);

    final named = NamedSong(
      title: _text(facts['title']) ?? track.title,
      artist: _text(facts['artist']) ?? track.artist,
      album: _text(facts['album']) ?? track.album,
      albumArtist: _text(facts['album_artist']) ?? '',
      date: _text(facts['release_date']) ?? track.releaseDate,
      track: _number(facts['track_number']),
      totalTracks: _number(facts['total_tracks']),
      disc: _number(facts['disc_number']),
      albumType: _text(facts['album_type']) ?? '',
      isrc: _text(facts['isrc']) ?? track.isrc,
      provider: provider,
      providerId: track.id,
      quality: quality,
      playlist: playlist?.name ?? '',
      playlistPosition: playlist?.position ?? 0,
    );
    final chosen = downloadFolder(options, musicDir);
    try {
      return await _file(song, chosen, named, options, tagged, replaces);
    } on FileSystemException catch (error) {
      final own = p.join(musicDir, 'Extensions');
      if (chosen == own) rethrow;
      AppLog.instance.error(
        'Download',
        "${named.title} can't be saved in $chosen, so NocTune keeps it: "
            '${error.message}',
      );
      return _file(song, own, named, options, tagged, replaces);
    }
  }

  static void _warn(String what, String song, Object error) => AppLog.instance
      .warning('Download', 'Could not $what ${p.basename(song)}: $error');

  // ---- Converting ----

  Future<Track> _read(String path) async {
    final stat = await File(path).stat();
    return _readTrack(
      DiscoveredFile(
        path: path,
        sizeBytes: stat.size,
        modifiedMs: stat.modified.millisecondsSinceEpoch,
      ),
      p.join(stagingDir, 'covers'),
    );
  }

  Future<String> _convert(String path, KeptOptions options) async {
    final song = await _read(path);
    final lossless = isLossless(song.codec);
    final toFlac = options.of(DownloadOptions.convertTo) == 'flac';
    final bits = options.of(DownloadOptions.maxBits);
    final rate = options.of(DownloadOptions.maxRate);
    if (toFlac) {
      // A lossy song only gets larger, and one within the limits is done.
      final within =
          (bits == 0 || (song.bitDepth ?? 0) <= bits) &&
          (rate == 0 || (song.sampleRate ?? 0) <= rate);
      if (!lossless || (song.codec == 'flac' && within)) return path;
    } else if (song.codec == 'aac') {
      return path;
    }
    final target =
        '${p.withoutExtension(path)}$_converted${toFlac ? '.flac' : '.m4a'}';
    await analysis
        .convert(
          song,
          to: target,
          format: toFlac ? 'flac' : 'aac',
          bitrate: options.of(DownloadOptions.convertBitrate) * 1000,
          maxBits: toFlac ? bits : 0,
          maxRate: toFlac ? rate : 0,
          dither: !options.of(DownloadOptions.dither)
              ? 'none'
              : options.of(DownloadOptions.ditherHigh)
              ? 'high'
              : 'plain',
        )
        .result;
    final made = await _read(target);
    final off = (made.duration - song.duration).abs();
    if (made.duration == Duration.zero || off > const Duration(seconds: 2)) {
      await _delete(target);
      throw const FormatException('the new file is not whole');
    }
    return target;
  }

  // ---- Tags ----

  /// False for a kind of file NocTune writes no tags into.
  Future<bool> _tag(
    String path,
    KeptOptions options,
    Map<String, Object?> facts,
    ExtensionTrackResult track, {
    String? original,
  }) async {
    final extension = p.extension(path).toLowerCase();
    if (!const {'.flac', '.mp3', '.m4a', '.mp4'}.contains(extension)) {
      return false;
    }
    String names(String? value, KeptOption<String> separator) =>
        joinNames(value ?? '', options.of(separator));
    String artists(String? value, KeptOption<String> separator) =>
        switch (options.of(DownloadOptions.artistTags)) {
          'primary' => firstArtist(value ?? ''),
          'split' when extension == '.flac' => splitNames(
            value ?? '',
          ).join(kTagValueSeparator),
          _ => names(value, separator),
        };

    final number = _number(facts['track_number']);
    final disc = _number(facts['disc_number']);
    String of(int number, String total) => number <= 0
        ? ''
        : _number(facts[total]) < number
        ? '$number'
        : '$number/${_number(facts[total])}';
    final known = {
      TagField.title: _text(facts['title']) ?? track.title,
      TagField.artist: artists(
        _text(facts['artist']) ?? track.artist,
        DownloadOptions.artistSeparator,
      ),
      TagField.album: _text(facts['album']) ?? track.album,
      TagField.albumArtist: artists(
        _text(facts['album_artist']),
        DownloadOptions.albumArtistSeparator,
      ),
      TagField.year: _text(facts['release_date']) ?? track.releaseDate,
      TagField.trackNumber: of(number, 'total_tracks'),
      TagField.discNumber: of(disc, 'total_discs'),
      TagField.genre: names(
        _text(facts['genre']),
        DownloadOptions.genreSeparator,
      ),
      TagField.composer: names(
        _text(facts['composer']),
        DownloadOptions.composerSeparator,
      ),
      TagField.label: _text(facts['label']) ?? '',
      TagField.copyright: _text(facts['copyright']) ?? '',
      TagField.isrc: _text(facts['isrc']) ?? track.isrc,
      TagField.upc: _text(facts['upc']) ?? '',
      TagField.comment: _text(facts['comment']) ?? '',
    };
    final leftOut = namesIn(options.of(DownloadOptions.leftOutTags));
    final fields = {
      // A converted song starts without the tags of the one it was made from.
      if (original != null) ...await _writtenIn(original),
      for (final MapEntry(:key, :value) in known.entries)
        // What the song says itself stays where nothing better is known.
        if (value.isNotEmpty) key: value,
      for (final field in TagField.values)
        if (leftOut.contains(field.name)) field: '',
      if (options.of(DownloadOptions.replayGain)) ...await _gain(path),
    };
    final picture = File(_beside(path, '.cover.jpg'));
    final cover = await picture.exists()
        ? await _within(picture, options.of(DownloadOptions.coverSize))
        : null;
    final staged = '$path.tagged';
    try {
      await _writeTags(path, staged, TagEdit(fields: fields, cover: cover));
      await File(staged).rename(path);
    } on Object {
      await _delete(staged);
      rethrow;
    }
    return true;
  }

  Future<Map<TagField, String>> _gain(String path) async {
    try {
      final loudness = await analysis.measureLoudness(await _read(path));
      return loudness == null
          ? const {}
          : trackGainTags(loudness.lufs, loudness.peak);
    } on Exception catch (error) {
      _warn('measure', path, error);
      return const {};
    }
  }

  /// [picture], no larger than [limit] on either side; 0 for any size.
  Future<Uint8List> _within(File picture, int limit) async {
    final bytes = await picture.readAsBytes();
    if (limit <= 0) return bytes;
    final small = '${picture.path}.small';
    try {
      final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      final about = await ui.ImageDescriptor.encoded(buffer);
      final fits = about.width <= limit && about.height <= limit;
      about.dispose();
      buffer.dispose();
      if (!fits && await shrink(picture.path, small, maxSize: limit)) {
        return await File(small).readAsBytes();
      }
    } on Exception catch (error) {
      _warn('shrink', picture.path, error);
    } finally {
      await _delete(small);
    }
    return bytes;
  }

  // ---- Filing ----

  Future<String> _file(
    String song,
    String root,
    NamedSong named,
    KeptOptions options,
    bool tagged,
    String? replaces,
  ) async {
    final naming = options.naming;
    var folders = const <String>[];
    try {
      folders = naming.foldersOf(named);
    } on FormatException {
      // A template from a backup that says nothing: no folders.
    }
    final folder = p.joinAll([root, ...folders]);
    await Directory(folder).create(recursive: true);
    final extension = p.extension(song);
    final name = naming.nameOf(named);
    var stem = p.join(folder, name);
    bool there() => File('$stem$extension').existsSync();
    if (options.of(DownloadOptions.keepQualities) && there()) {
      stem = '$stem [${safeName(_quality(await _read(song)))}]';
    } else {
      // Never over another song that happens to have the same name.
      for (
        var i = 2;
        there() &&
            '$stem$extension' != replaces &&
            !await _isSame('$stem$extension', named);
        i++
      ) {
        stem = p.join(folder, '$name ($i)');
      }
    }
    final target = '$stem$extension';
    await moveSongFile(song, target);

    if (options.of(DownloadOptions.folderCover) &&
        naming.hasAlbumFolder(named)) {
      await _coverFolder(song, folder, options);
    }
    // A song in a folder other apps see carries it all inside. Only the names
    // of several artists are read from beside it.
    final own = p.isWithin(musicDir, root);
    final whole =
        tagged && !own && options.of(DownloadOptions.artistTags) != 'split';
    for (final ending in kSongSidecars) {
      if (whole && ending != '.lrc') continue;
      final beside = _beside(song, ending);
      if (!await File(beside).exists()) continue;
      try {
        await moveSongFile(beside, '$stem$ending');
      } on FileSystemException catch (error) {
        // The song itself is there.
        _warn('keep', beside, error);
      }
    }
    if (!own) await channel.index([target]);
    return target;
  }

  /// Whether the file at [path] is the song that is [named].
  Future<bool> _isSame(String path, NamedSong named) async {
    try {
      final there = await _read(path);
      bool same(String? a, String b) =>
          (a ?? '').trim().toLowerCase() == b.trim().toLowerCase();
      return same(there.title, named.title) && same(there.album, named.album);
    } on Object {
      return false;
    }
  }

  static String _quality(Track song) => isLossless(song.codec)
      ? [
          if (song.bitDepth case final bits?) '$bits-bit',
          if (song.sampleRate case final rate?) sampleRateLabel(rate),
        ].join(' ')
      : song.bitrate == null
      ? codecLabel(song.codec)
      : bitrateLabel(song.bitrate!);

  Future<void> _coverFolder(
    String song,
    String folder,
    KeptOptions options,
  ) async {
    final picture = File(_beside(song, '.cover.jpg'));
    final target = File(p.join(folder, 'folder.jpg'));
    if (await target.exists() || !await picture.exists()) return;
    try {
      await target.writeAsBytes(
        await _within(picture, options.of(DownloadOptions.folderCoverSize)),
      );
    } on FileSystemException catch (error) {
      _warn('save', target.path, error);
    }
  }

  static const _converted = '.converted';

  /// What belongs to [song] and ends in [ending], also after a conversion.
  static String _beside(String song, String ending) {
    final stem = p.withoutExtension(song);
    return stem.endsWith(_converted)
        ? '${stem.substring(0, stem.length - _converted.length)}$ending'
        : '$stem$ending';
  }

  static String? _text(Object? value) {
    final text = value?.toString().trim() ?? '';
    return text.isEmpty ? null : text;
  }

  static int _number(Object? value) =>
      value is num ? value.toInt() : int.tryParse('${value ?? ''}') ?? 0;

  static Future<void> _delete(String path) async {
    try {
      await File(path).delete();
    } on FileSystemException {
      // Not there.
    }
  }
}

/// What was noted about the song at [path] when it was downloaded.
Future<Map<String, Object?>> readSongFacts(String path) async {
  try {
    final file = File(DownloadFinisher._beside(path, '.meta.json'));
    return (jsonDecode(await file.readAsString()) as Map).cast();
  } on Object {
    return const {};
  }
}

// On their own, so that nothing but the arguments goes to the isolate.
Future<Track> _readTrack(DiscoveredFile file, String artworkDir) =>
    Isolate.run(() {
      Directory(artworkDir).createSync(recursive: true);
      return readTrack(file, artworkDir);
    });

Future<void> _writeTags(String source, String target, TagEdit edit) =>
    Isolate.run(() => writeTagsTo(source, target, edit));

Future<Map<TagField, String>> _writtenIn(String path) => Isolate.run(() {
  try {
    return readTagFields(path);
  } on Exception {
    return const {};
  }
});

/// Moves the file at [from] to [to], over whatever is there, from one storage
/// to another too. Until the whole of it is there, [from] stays.
Future<void> moveSongFile(String from, String to) async {
  try {
    await File(from).rename(to);
    return;
  } on FileSystemException {
    // The same file under other capitals: copied, it would be written over
    // itself and then deleted.
    if (from.toLowerCase() == to.toLowerCase()) rethrow;
    // Another storage.
  }
  try {
    final copy = await File(from).copy(to);
    if (await copy.length() != await File(from).length()) {
      throw FileSystemException("The file wasn't written whole", to);
    }
  } on FileSystemException {
    try {
      await File(to).delete();
    } on FileSystemException {
      // Nothing was written.
    }
    rethrow;
  }
  try {
    await File(from).delete();
  } on FileSystemException {
    // Not NocTune's to move: better one of it than two.
    await File(to).delete();
    rethrow;
  }
}
