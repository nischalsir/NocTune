// From Mornye (lib/screens/settings/places/place_geometry.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in lib/third_party/mornye. Changed for NocTune:
// its own names and imports.

import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'place_tabs.dart';
import '../../../third_party/mornye/material/settings_place.dart';

/// Where the tiles stand on the first page of Settings, from its top: groups
/// of tiles, each opened by a wide one.
class PlaceGrid {
  const PlaceGrid._(this.tiles, this.width, this.height);

  /// [places] over [width]. A phone has the wide tile over pairs of others; a
  /// page with more room has each group in a row, and shares [height] out.
  factory PlaceGrid(
    List<SettingsPlace> places,
    double width, {
    required double height,
    required bool phone,
    double extra = 0,
  }) {
    final gap = phone ? 8.0 : 12.0;
    final most = math.max(2, ((width + gap) / (_least + gap)).floor());
    final pairs = most < 4;
    final rows = <List<SettingsPlace>>[];
    for (final place in places) {
      final row = rows.lastOrNull;
      if (row == null || place.leads || _shares(row) + 1 > (pairs ? 2 : most)) {
        rows.add([place]);
      } else {
        row.add(place);
      }
    }
    final room = (height - gap * (rows.length - 1)) / math.max(1, rows.length);
    final tiles = <SettingsPlace, Rect>{};
    var top = 0.0;
    for (final row in rows) {
      final shares = _shares(row);
      final one = (width - gap * (shares - 1)) / shares;
      final tall = pairs
          ? (row.first == SettingsPlace.appearance
                    ? 182
                    : row.first.leads
                    ? 126
                    : 166) *
                (phone ? 1.0 : 1.2)
          : room.clamp(180.0, 250.0);
      var left = 0.0;
      for (final place in row) {
        final share = _share(place);
        final wide = one * share + gap * (share - 1);
        tiles[place] = Rect.fromLTWH(left, top, wide, tall + extra);
        left += wide + gap;
      }
      top += tall + extra + gap;
    }
    return PlaceGrid._(tiles, width, math.max(0, top - gap));
  }

  /// The least a tile in a row with others is wide.
  static const double _least = 150;

  static int _share(SettingsPlace place) => place.leads ? 2 : 1;
  static int _shares(List<SettingsPlace> row) =>
      row.fold(0, (sum, place) => sum + _share(place));

  final Map<SettingsPlace, Rect> tiles;
  final double width;
  final double height;

  /// The room of [place], or null while this device has nothing in it.
  Rect? operator [](SettingsPlace place) => tiles[place];

  /// Whether [place]'s tile is long enough for its picture to stand beside
  /// its words: a wide one, or one that has the room of others with it.
  bool isBroad(SettingsPlace place) {
    final tile = tiles[place];
    if (place.leads || tile == null) return place.leads;
    return tile.width > tile.height * 1.9 && tile.width > width * .48;
  }
}

/// The margin of Settings, on its first page and inside a place.
double placeMargin({required bool phone}) => phone ? 16 : 24;

/// The head of an open place above its options: the bar, the picture that
/// gives way as the list goes up, and the parts under it where it has more
/// than one.
class PlaceHead {
  const PlaceHead({required this.top, required this.phone, this.tabs = true});

  /// The status bar over the page.
  final double top;
  final bool phone;
  final bool tabs;

  static const double bar = 64;
  static const double _aboveTabs = 10;
  static const double _underTabs = 12;

  double get _tall => phone ? 226 : 340;
  double get _short => phone ? 128 : 190;

  double get pictureTop => top + bar;
  double get _rest =>
      pictureTop + _aboveTabs + (tabs ? PlaceTabs.height + _underTabs : 0);
  double get max => _rest + _tall;
  double get min => _rest + _short;

  /// How far the list moves before the picture is at its smallest.
  double get travel => _tall - _short;

  Rect picture(double width, double shrunk) {
    final margin = placeMargin(phone: phone);
    final gone = shrunk.clamp(0.0, travel);
    return Rect.fromLTWH(margin, pictureTop, width - margin * 2, _tall - gone);
  }
}
