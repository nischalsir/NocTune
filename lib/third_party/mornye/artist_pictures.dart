// From Mornye (lib/services/artist_picture_finder.dart and
// artist_picture_store.dart), https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder. Changed for NocTune:
// a chosen picture is kept as it is; the search itself is done elsewhere.

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import '../../core/app_log.dart';

/// What an artist's name is compared by.
String artistKey(String? value) =>
    (value ?? '').replaceAll(RegExp(r'[\s\u0085]+'), ' ').trim().toLowerCase();

/// The hash of no data. An address that carries it names no picture of the
/// artist, only what a service draws for someone without one.
const _hashOfNothing = 'd41d8cd98f00b204e9800998ecf8427e';

/// Whether [url] leads to such a stand-in, often only behind a redirect;
/// null when its server did not say.
Future<bool?> isStandInPicture(String url) async {
  if (url.contains(_hashOfNothing)) return true;
  const patience = Duration(seconds: 10);
  final client = HttpClient()..connectionTimeout = patience;
  try {
    final request = await client.headUrl(Uri.parse(url)).timeout(patience);
    final response = await request.close().timeout(patience);
    await response.drain<void>().timeout(patience);
    if (response.redirects.any(
      (hop) => hop.location.toString().contains(_hashOfNothing),
    )) {
      return true;
    }
    return response.statusCode == HttpStatus.ok ? false : null;
  } on Object {
    return null;
  } finally {
    client.close(force: true);
  }
}

/// A name without a picture is looked up again after this long.
const artistPictureLookupInterval = Duration(days: 30);

class ArtistPictureRecord {
  const ArtistPictureRecord({
    this.custom,
    this.found,
    this.lookedUp,
    this.checked,
    this.standIns = const [],
  });

  factory ArtistPictureRecord.fromJson(Map<String, dynamic> json) {
    final lookedUp = json['lookedUp'];
    return ArtistPictureRecord(
      custom: json['custom'] as String?,
      found: json['found'] as String?,
      lookedUp: lookedUp is int
          ? DateTime.fromMillisecondsSinceEpoch(lookedUp)
          : null,
      checked: json['checked'] as String?,
      standIns: [...?(json['standIns'] as List?)?.whereType<String>()],
    );
  }

  /// The picture the person chose: a file name in the store's folder.
  final String? custom;

  /// A picture found by the artist's name: a link.
  final String? found;

  /// When the name was last looked up, with or without a result.
  final DateTime? lookedUp;

  /// The link last seen to show the artist rather than a stand-in.
  final String? checked;

  /// Links that show only what a service draws for an artist without a
  /// picture.
  final List<String> standIns;

  bool get isEmpty =>
      custom == null &&
      found == null &&
      lookedUp == null &&
      checked == null &&
      standIns.isEmpty;

  /// Whether the name should be looked up at [now]: never asked, or asked
  /// without a result [artistPictureLookupInterval] ago.
  bool lookupDue(DateTime now) {
    if (found != null) return false;
    final asked = lookedUp;
    return asked == null ||
        now.difference(asked) >= artistPictureLookupInterval;
  }

  Map<String, dynamic> toJson() => {
    'custom': ?custom,
    'found': ?found,
    'lookedUp': ?lookedUp?.millisecondsSinceEpoch,
    'checked': ?checked,
    if (standIns.isNotEmpty) 'standIns': standIns,
  };
}

/// Portraits of Library artists, keyed by the name the Artists page groups
/// by: the picture the person chose (a file here) and the one found by name
/// (a link). One index file; a chosen picture is never dropped on its own.
class ArtistPictureStore {
  ArtistPictureStore(String directory) : _root = Directory(directory);

  final Directory _root;
  late final Future<Map<String, ArtistPictureRecord>> _records = _readIndex();
  Future<void> _writing = Future.value();

  Future<Map<String, ArtistPictureRecord>> _readIndex() async {
    final records = <String, ArtistPictureRecord>{};
    try {
      final index = File(p.join(_root.path, 'index.json'));
      final json =
          jsonDecode(await index.readAsString()) as Map<String, dynamic>;
      for (final MapEntry(:key, :value) in json.entries) {
        if (value is Map<String, dynamic>) {
          records[key] = ArtistPictureRecord.fromJson(value);
        }
      }
    } on PathNotFoundException {
      // The first update creates the index.
    } catch (error) {
      AppLog.instance.warning(
        'Artist pictures',
        'Ignoring the index: ${error.runtimeType}',
      );
    }
    return records;
  }

  /// Changes [artist]'s record and saves the index; one change at a time.
  Future<void> _update(
    String artist,
    ArtistPictureRecord Function(ArtistPictureRecord) change,
  ) {
    final key = artistKey(artist);
    if (key.isEmpty) return Future.value();
    return _writing = _writing.then((_) async {
      final records = await _records;
      final next = change(records[key] ?? const ArtistPictureRecord());
      if (next.isEmpty) {
        records.remove(key);
      } else {
        records[key] = next;
      }
      await _root.create(recursive: true);
      final draft = File(p.join(_root.path, 'index.json.tmp'));
      await draft.writeAsString(
        jsonEncode({
          for (final entry in records.entries) entry.key: entry.value.toJson(),
        }),
      );
      await draft.rename(p.join(_root.path, 'index.json'));
    });
  }

  Future<ArtistPictureRecord?> read(String artist) async =>
      (await _records)[artistKey(artist)];

  /// The file of the picture chosen for [artist]; null without one or when
  /// the file is gone.
  Future<String?> customPath(String artist) async {
    final name = (await read(artist))?.custom;
    if (name == null) return null;
    final file = File(p.join(_root.path, name));
    return await file.exists() ? file.path : null;
  }

  /// Keeps a copy of the image at [sourcePath] as [artist]'s picture and
  /// returns its path.
  Future<String> setCustom(String artist, String sourcePath) async {
    final key = artistKey(artist);
    if (key.isEmpty) throw ArgumentError.value(artist, 'artist');
    await _root.create(recursive: true);
    // A new name each time: a replaced picture never shows from a cache.
    final digest = sha1.convert(utf8.encode(key)).toString().substring(0, 16);
    final name =
        '$digest-${DateTime.now().microsecondsSinceEpoch}'
        '${p.extension(sourcePath)}';
    final path = p.join(_root.path, name);
    await File(sourcePath).copy(path);
    String? previous;
    await _update(artist, (record) {
      previous = record.custom;
      return ArtistPictureRecord(
        custom: name,
        found: record.found,
        lookedUp: record.lookedUp,
        checked: record.checked,
        standIns: record.standIns,
      );
    });
    if (previous != null && previous != name) {
      await _delete(previous!);
    }
    return path;
  }

  Future<void> _delete(String name) async {
    final file = File(p.join(_root.path, name));
    if (await file.exists()) await file.delete();
  }

  /// Forgets the picture chosen for [artist] and deletes its file.
  Future<void> removeCustom(String artist) async {
    String? previous;
    await _update(artist, (record) {
      previous = record.custom;
      return ArtistPictureRecord(
        found: record.found,
        lookedUp: record.lookedUp,
        checked: record.checked,
        standIns: record.standIns,
      );
    });
    if (previous != null) {
      await _delete(previous!);
    }
  }

  /// Records a lookup of [artist] by name at [now]: the picture's link, or
  /// null when none was found.
  Future<void> saveLookup(String artist, String? url, {DateTime? now}) =>
      _update(
        artist,
        (record) => ArtistPictureRecord(
          custom: record.custom,
          found: url ?? record.found,
          lookedUp: now ?? DateTime.now(),
          checked: record.checked,
          standIns: record.standIns,
        ),
      );

  /// Records whether [url] is only a [standIn] for [artist]. One found by
  /// name is dropped then, and the name may be looked up again.
  Future<void> saveCheck(String artist, String url, {required bool standIn}) =>
      _update(artist, (record) {
        final dropped = standIn && record.found == url;
        return ArtistPictureRecord(
          custom: record.custom,
          found: dropped ? null : record.found,
          lookedUp: dropped ? null : record.lookedUp,
          checked: standIn ? record.checked : url,
          standIns: standIn
              ? {...record.standIns, url}.toList()
              : record.standIns,
        );
      });
}
