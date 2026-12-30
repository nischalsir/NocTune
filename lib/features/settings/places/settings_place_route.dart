// From Mornye (lib/screens/settings/places/settings_place_route.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in lib/third_party/mornye. Changed for NocTune:
// its own names and imports.

import 'dart:async';

import 'package:flutter/material.dart';

import '../../../third_party/mornye/material/grown_page_route.dart';
import '../../../core/theme/theme_glide.dart';
import '../../../third_party/mornye/material/settings_place.dart';
import '../../../third_party/mornye/material/steady_page_route.dart';
import 'place_parts.dart';
import 'settings_place_page.dart';

/// Where a place opens: over the bar at the bottom.
NavigatorState settingsPlaceNavigator(BuildContext context) =>
    Navigator.of(context, rootNavigator: true);

/// The tiles, which a place grows out of and goes back to.
abstract interface class PlaceTiles {
  /// Where the tile of [place] is in [within], or null while it has no place.
  Rect? rectOf(SettingsPlace place, RenderObject within);

  /// The tile's layout size, unaffected by the press and release transform.
  Size? sizeOf(SettingsPlace place);

  /// Whether the tile of [place] has its picture beside its words.
  bool isBroad(SettingsPlace place);

  /// How much of the tile is visible during the grid's entrance.
  double arrivalOf(SettingsPlace place);

  /// [route] opens, for the tiles to make room as it does.
  void opened(SettingsPlaceRoute route);
}

/// Opens [place] at [part], or at the row a search names by [target]. With
/// [tiles] the page grows out of its tile; [instead] takes the turn of the
/// place that is open.
Future<void> openSettingsPlace(
  BuildContext context,
  SettingsPlace place, {
  SettingsPart? part,
  String? target,
  PlaceTiles? tiles,
  bool instead = false,
}) {
  final route = SettingsPlaceRoute(
    place: place,
    part: part,
    target: target,
    tiles: tiles,
  );
  final navigator = settingsPlaceNavigator(context);
  final closed = instead
      ? navigator.pushReplacement(route)
      : navigator.push(route);
  tiles?.opened(route);
  return closed;
}

/// Leaves [route] once the frame is drawn: the style chosen meanwhile has no
/// places. [part] stays open as a page of that style, or without one the
/// page below shows.
void leaveSettingsPlaces(Route<Object?> route, {SettingsPart? part}) {
  WidgetsBinding.instance.addPostFrameCallback((_) {
    final navigator = route.navigator;
    if (navigator == null || !route.isActive) return;
    if (part == null) {
      navigator.removeRoute(route);
    } else {
      navigator.replace(
        oldRoute: route,
        newRoute: SteadyPageRoute<void>(
          builder: (_) => RestingTheme(child: settingsPartPage(part)),
        ),
      );
    }
  });
}

/// A place of Settings. Its picture grows out of the tile it was opened
/// from, and a finger can put it back.
class SettingsPlaceRoute extends GrownPageRoute {
  SettingsPlaceRoute({
    required SettingsPlace place,
    this.part,
    this.target,
    this.tiles,
  }) : place = ValueNotifier(place);

  /// The open place: beside a rail another one can take its turn.
  final ValueNotifier<SettingsPlace> place;
  final SettingsPart? part;
  final String? target;
  final PlaceTiles? tiles;

  /// Opens the search of the page, while there is one.
  VoidCallback? onSearch;

  /// Opens the search over this place, unless another page covers it.
  bool search() {
    if (!isCurrent || onSearch == null) return false;
    onSearch!();
    return true;
  }

  /// Where the tile of [place] is, in the page's own room.
  Rect? tileRect(SettingsPlace place) {
    final within = navigator?.context.findRenderObject();
    return within == null ? null : tiles?.rectOf(place, within);
  }

  /// At zero the grid still paints the original. A tap during its entrance
  /// hands over the partial fade along with the position and size.
  double tileOpacity(SettingsPlace place) {
    final open = opening.value;
    if (open <= 0) return 0;
    if (open >= 1) return 1;
    final arrived = tiles?.arrivalOf(place) ?? 1;
    return arrived + (1 - arrived) * open;
  }

  @override
  Widget buildContent(BuildContext context) => SettingsPlacePage(route: this);

  @override
  void dispose() {
    place.dispose();
    super.dispose();
  }
}
