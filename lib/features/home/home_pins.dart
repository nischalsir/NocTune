// From Mornye (lib/models/home_pin.dart, lib/providers/home_pins_provider.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune: its own albums,
// artists, genres, folders and playlists.

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../app/providers.dart';
import '../../data/repositories/library_repository.dart';

/// What a pin opens. Saved pins hold the name, so renaming one drops it.
enum HomePinKind { album, artist, genre, folder, playlist, smart, favourites }

/// An album, artist, genre, folder or playlist kept on Home.
@immutable
class HomePin {
  const HomePin({
    required this.kind,
    required this.id,
    required this.title,
    this.artPath,
  });

  factory HomePin.group(
    TrackGroup group,
    String name, {
    required String title,
    String? artPath,
  }) => HomePin(
    kind: switch (group) {
      TrackGroup.album => HomePinKind.album,
      TrackGroup.artist => HomePinKind.artist,
      TrackGroup.genre => HomePinKind.genre,
      TrackGroup.folder => HomePinKind.folder,
    },
    id: name,
    title: title,
    artPath: artPath,
  );

  const HomePin.playlist(int id, String name)
    : this(kind: HomePinKind.playlist, id: '$id', title: name);

  const HomePin.smart(String id, String name)
    : this(kind: HomePinKind.smart, id: id, title: name);

  static const favourites = HomePin(
    kind: HomePinKind.favourites,
    id: 'favourites',
    title: 'Favourites',
  );

  final HomePinKind kind;

  /// The name of an album, artist or genre, the path of a folder, or the id
  /// of a playlist.
  final String id;

  /// The name and cover it had when it was pinned.
  final String title;
  final String? artPath;

  /// The kind of group it is, if it is one.
  TrackGroup? get group => switch (kind) {
    HomePinKind.album => TrackGroup.album,
    HomePinKind.artist => TrackGroup.artist,
    HomePinKind.genre => TrackGroup.genre,
    HomePinKind.folder => TrackGroup.folder,
    _ => null,
  };

  Map<String, Object?> toJson() => {
    'kind': kind.name,
    'id': id,
    'title': title,
    'artPath': ?artPath,
  };

  /// Null for saved data this version can't open.
  static HomePin? fromJson(Object? json) => switch (json) {
    {
      'kind': final String kind,
      'id': final String id,
      'title': final String title,
    }
        when HomePinKind.values.asNameMap().containsKey(kind) =>
      HomePin(
        kind: HomePinKind.values.byName(kind),
        id: id,
        title: title,
        artPath: switch (json['artPath']) {
          final String path => path,
          _ => null,
        },
      ),
    _ => null,
  };

  /// Two pins that open the same thing are one pin.
  @override
  bool operator ==(Object other) =>
      other is HomePin && other.kind == kind && other.id == id;

  @override
  int get hashCode => Object.hash(kind, id);
}

/// What the listener pinned to Home, in Home's order.
class HomePins extends Notifier<List<HomePin>> {
  static const _key = 'home_pins';

  /// How many pins Home holds.
  static const limit = 12;

  SharedPreferences get _prefs => ref.read(sharedPreferencesProvider);

  @override
  List<HomePin> build() {
    final saved = _prefs.getString(_key);
    return saved == null ? const [] : decode(jsonDecode(saved));
  }

  static List<HomePin> decode(Object? json) => [
    if (json is List)
      ...{for (final pin in json) ?HomePin.fromJson(pin)}.take(limit),
  ];

  /// Pins [pin] after the others. False when Home already holds [limit].
  bool add(HomePin pin) {
    if (state.contains(pin)) return true;
    if (state.length >= limit) return false;
    replace([...state, pin]);
    return true;
  }

  void remove(HomePin pin) => replace([
    for (final other in state)
      if (other != pin) other,
  ]);

  void moveToFront(HomePin pin) => replace([
    pin,
    for (final other in state)
      if (other != pin) other,
  ]);

  void replace(List<HomePin> pins) {
    state = pins;
    _prefs.setString(_key, jsonEncode(pins));
  }
}

final homePinsProvider = NotifierProvider<HomePins, List<HomePin>>(
  HomePins.new,
);
