// From Mornye (lib/services/track_artwork_folder.dart), https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder. Changed for NocTune: NocTune's own channel
// to the folder, and no iOS bookmarks.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/app_log.dart';

typedef TrackArtwork = ({String poster, String? animation});
typedef ArtworkDirectory = ({String path, String name});
typedef _Entry = ({String location, String extension});

/// Device-local display artwork. Only names are indexed. A visible song
/// prepares its first frame once, outside the audio file and Library database.
class TrackArtworkFolder extends ChangeNotifier {
  TrackArtworkFolder({Future<Directory> Function()? cacheDirectory})
    : _cacheDirectory = cacheDirectory ?? getTemporaryDirectory;

  static final instance = TrackArtworkFolder();
  static const _preference = 'track_artwork_directory_v1';
  static const _formats = ['webp', 'gif', 'png', 'jpg', 'jpeg'];
  static const _maxFileSize = 64 << 20;
  static const _channel = MethodChannel('noctune/artwork_folder');
  static void _warn(String message) =>
      AppLog.instance.warning('TrackArtwork', message);

  /// Has the listener choose a folder. Null if they backed out.
  static Future<ArtworkDirectory?> pick() async {
    final picked = await _channel.invokeMapMethod<String, String>('pick');
    return picked == null
        ? null
        : (path: picked['folder']!, name: picked['name']!);
  }

  final Future<Directory> Function() _cacheDirectory;
  Directory? _cache;
  ArtworkDirectory? _folder;
  ArtworkDirectory? get folder => _folder;
  bool get enabled => _folder != null;
  Map<String, _Entry> _index = {};
  final _pending = <_Entry, Future<TrackArtwork?>>{};
  final _ready = <_Entry, TrackArtwork>{};
  final _documentNames = <String, String>{};
  final _documentReads = <String, Future<String?>>{};
  final _documentArt =
      <(String, String, String, String), Future<TrackArtwork?>>{};
  int _revision = 0;
  Future<void>? _loading;
  Future<void> _decoding = Future.value();
  StreamSubscription<FileSystemEvent>? _watch;
  Timer? _debounce;

  Future<void> initialize() => _loading ??= _restore();

  Future<void> _restore() async {
    final revision = _revision;
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getStringList(_preference);
      if (revision != _revision || saved == null || saved.length != 2) return;
      _folder = (path: saved[0], name: saved[1]);
      await refresh();
    } catch (error) {
      _warn('Could not restore the artwork folder: $error');
    }
  }

  Future<void> select(ArtworkDirectory? value) async {
    await initialize();
    final prefs = await SharedPreferences.getInstance();
    if (value == null) {
      await prefs.remove(_preference);
    } else {
      await prefs.setStringList(_preference, [value.path, value.name]);
    }
    _folder = value;
    _index = {};
    _ready.clear();
    _pending.clear();
    notifyListeners();
    await refresh();
  }

  /// Reads the folder again. [quietly], nothing is asked for anew when the
  /// same pictures are in it.
  Future<void> refresh({bool quietly = false}) async {
    final revision = ++_revision;
    final folder = _folder;
    _debounce?.cancel();
    await _watch?.cancel();
    if (revision != _revision) return;
    _watch = null;
    if (folder == null) return;
    final found = <String, _Entry>{};
    try {
      final root = folder.path;
      final saf = root.startsWith('content://');
      if (!saf && FileSystemEntity.isWatchSupported) {
        _watch = Directory(root).watch(recursive: true).listen((_) {
          _debounce?.cancel();
          _debounce = Timer(const Duration(milliseconds: 400), refresh);
        }, onError: (Object _) {});
      }
      Future<void> list(String location, List<String> parents) async {
        if (revision != _revision) return;
        Future<void> add(String name, String path, bool directory) async {
          if (name.startsWith('.') || revision != _revision) return;
          if (directory) {
            if (parents.length < 2) await list(path, [...parents, name]);
            return;
          }
          if (parents.length == 1) return;
          final ext = p.extension(name).toLowerCase();
          if (ext.isEmpty || !_formats.contains(ext.substring(1))) return;
          final key = [
            ...parents,
            p.basenameWithoutExtension(name),
          ].map(_fold).join('/');
          final entry = (
            location: saf ? path : p.relative(path, from: root),
            extension: ext.substring(1),
          );
          final old = found[key];
          if (old == null ||
              _formats.indexOf(entry.extension) <
                  _formats.indexOf(old.extension) ||
              (old.extension == entry.extension &&
                  entry.location.compareTo(old.location) < 0)) {
            found[key] = entry;
          }
        }

        if (saf) {
          final children = await _channel
              .invokeListMethod<Map<Object?, Object?>>('list', {
                'uri': location,
              });
          for (final child in children ?? const []) {
            await add(
              child['name']! as String,
              child['uri']! as String,
              child['folder']! as bool,
            );
          }
        } else {
          await for (final child in Directory(
            location,
          ).list(followLinks: false)) {
            if (child is File || child is Directory) {
              await add(p.basename(child.path), child.path, child is Directory);
            }
          }
        }
      }

      await list(root, []);
    } catch (error) {
      _warn('Could not read the artwork folder: $error');
    }
    if (revision != _revision) return;
    if (quietly &&
        mapEquals(found, _index) &&
        _pending.length == _ready.length) {
      return;
    }
    _index = found;
    _pending.clear();
    _ready.clear();
    _documentNames.clear();
    _documentReads.clear();
    _documentArt.clear();
    notifyListeners();
  }

  static String _fold(String s) => s.trim().toLowerCase();

  static String _fileName(String source) {
    var path = source;
    final uri = Uri.tryParse(source);
    if (uri != null &&
        const {
          'content',
          'file',
          'network',
          'http',
          'https',
        }.contains(uri.scheme)) {
      try {
        path = uri.pathSegments.lastOrNull ?? '';
      } on FormatException {
        path = '';
      }
    }
    final name = path.split(RegExp(r'[/\\]')).last;
    return source.startsWith('content://') ? name.split(':').last : name;
  }

  _Entry? _match(String source, String title, String artist, String album) {
    if (_index.isEmpty) return null;
    final name = _documentNames[source] ?? _fileName(source);
    final names = {
      if (p.extension(name).isNotEmpty) _fold(p.basenameWithoutExtension(name)),
      _fold(title),
    }..remove('');
    for (final prefix in ['${_fold(artist)}/${_fold(album)}/', '']) {
      for (final stem in names) {
        final match = _index['$prefix$stem'];
        if (match != null) return match;
      }
    }
    return null;
  }

  TrackArtwork? ready(
    String source,
    String title,
    String artist,
    String album,
  ) => _ready[_match(source, title, artist, album)];

  Future<TrackArtwork?>? resolve(
    String source,
    String title,
    String artist,
    String album,
  ) {
    if (_index.isEmpty) return null;
    if (source.startsWith('content://') &&
        p.extension(_fileName(source)).isEmpty) {
      final revision = _revision;
      return _documentArt.putIfAbsent((source, title, artist, album), () async {
        final name = await _documentReads.putIfAbsent(source, () async {
          try {
            return (await _stat(source))['name'] as String?;
          } catch (_) {
            return null;
          }
        });
        if (revision != _revision) return null;
        if (name != null) _documentNames[source] = name;
        return _resolveEntry(_match(source, title, artist, album));
      });
    }
    return _resolveEntry(_match(source, title, artist, album));
  }

  Future<TrackArtwork?>? _resolveEntry(_Entry? entry) {
    final folder = _folder;
    if (entry == null || folder == null) return null;
    final revision = _revision;
    return _pending.putIfAbsent(entry, () {
      // Scrolling a grid can request many originals in one frame. Decode one
      // at a time, and drop work queued for a folder that was disconnected.
      final pending = _decoding.then<TrackArtwork?>((_) async {
        if (revision != _revision) return null;
        try {
          final artwork = await _prepare(folder.path, entry);
          if (revision != _revision || artwork == null) return null;
          _ready[entry] = artwork;
          return artwork;
        } catch (error) {
          _warn('Could not open track artwork: $error');
          return null;
        }
      });
      _decoding = pending.then<void>((_) {});
      return pending;
    });
  }

  Future<TrackArtwork?> _prepare(String root, _Entry entry) async {
    final saf = root.startsWith('content://');
    final path = saf ? entry.location : p.join(root, entry.location);
    final int size, modified;
    if (saf) {
      final stat = await _stat(path);
      size = (stat['size'] as num?)?.toInt() ?? -1;
      modified = (stat['modified'] as num?)?.toInt() ?? 0;
    } else {
      final stat = await File(path).stat();
      size = stat.size;
      modified = stat.modified.microsecondsSinceEpoch;
    }
    if (size == 0 || size > _maxFileSize) return null;
    final cache = _cache ??= await _openCache();
    File? temporary;
    try {
      Future<File> input() async {
        if (!saf) return File(path);
        if (temporary != null) return temporary!;
        final copied = await _channel.invokeMethod<String>('copy', {
          'uri': path,
        });
        if (copied == null) {
          throw const FileSystemException('Artwork unavailable');
        }
        final file = temporary = File(copied);
        final actualSize = await file.length();
        if (actualSize == 0 || actualSize > _maxFileSize) {
          throw const FileSystemException('Unsupported artwork size');
        }
        return file;
      }

      final stamp = modified > 0
          ? '$modified'
          : (await sha256.bind((await input()).openRead()).first).toString();
      final key = sha256.convert(utf8.encode('$path|$size|$stamp')).toString();
      final poster = File(p.join(cache.path, '$key.png'));
      final animation = File(
        p.join(cache.path, '$key.motion.${entry.extension}'),
      );
      final motionPoster = File(p.join(cache.path, '$key.motion.png'));
      if (await motionPoster.exists() && await animation.exists()) {
        return (poster: motionPoster.path, animation: animation.path);
      }
      if (await poster.exists()) return (poster: poster.path, animation: null);
      final bytes = await (await input()).readAsBytes();
      final codec = await ui.instantiateImageCodecWithSize(
        await ui.ImmutableBuffer.fromUint8List(bytes),
        getTargetSize: (width, height) {
          final scale = math.min(1.0, 1024 / math.max(width, height));
          return ui.TargetImageSize(
            width: math.max(1, (width * scale).round()),
            height: math.max(1, (height * scale).round()),
          );
        },
      );
      try {
        final frame = await codec.getNextFrame();
        try {
          final data = await frame.image.toByteData(
            format: ui.ImageByteFormat.png,
          );
          if (data == null) return null;
          final moving =
              codec.frameCount > 1 &&
              const {'gif', 'webp'}.contains(entry.extension);
          if (moving) await _publish(animation, bytes);
          final still = moving ? motionPoster : poster;
          await _publish(
            still,
            data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
          );
          return (
            poster: still.path,
            animation: moving ? animation.path : null,
          );
        } finally {
          frame.image.dispose();
        }
      } finally {
        codec.dispose();
      }
    } finally {
      if (temporary case final file?) await file.delete();
    }
  }

  static Future<Map<String, Object?>> _stat(String uri) async =>
      (await _channel.invokeMapMethod<String, Object?>('stat', {'uri': uri}))!;

  Future<Directory> _openCache() async {
    final cache = Directory(
      p.join((await _cacheDirectory()).path, 'track_artwork'),
    );
    await cache.create(recursive: true);
    try {
      await Isolate.run(() => _trim(cache.path, 150 << 20, 120 << 20));
    } catch (error) {
      _warn('Could not trim cached artwork: $error');
    }
    return cache;
  }

  /// Deletes the oldest pictures of [path] once they take more than [most].
  static Future<void> _trim(String path, int most, int target) async {
    final files = [
      await for (final entry in Directory(path).list())
        if (entry is File) (entry, await entry.stat()),
    ]..sort((a, b) => a.$2.modified.compareTo(b.$2.modified));
    var total = files.fold(0, (sum, file) => sum + file.$2.size);
    if (total <= most) return;
    for (final (file, stat) in files) {
      if (total <= target) break;
      await file.delete();
      total -= stat.size;
    }
  }

  static Future<void> _publish(File file, Uint8List bytes) async {
    final staging = await Directory(file.parent.path).createTemp('write-');
    try {
      final output = File(p.join(staging.path, 'image'));
      await output.writeAsBytes(bytes, flush: true);
      if (!await file.exists()) await output.rename(file.path);
    } finally {
      await staging.delete(recursive: true);
    }
  }

  @override
  void dispose() {
    _revision++;
    _debounce?.cancel();
    unawaited(_watch?.cancel());
    super.dispose();
  }
}
