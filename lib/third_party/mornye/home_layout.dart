// From Mornye (lib/models/home_layout.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder. Changed for NocTune:
// the parts are those of NocTune's Home, and all of them ship turned on.

import 'package:flutter/foundation.dart';

/// A part of Home the listener can move or hide, in the order Home ships.
/// Settings store the names, so renaming a value drops it from saved layouts.
enum HomePart {
  topPicks,

  /// A row of pills under the first picture, in the Material look only.
  shortcuts,
  recentlyPlayed,
  quickPlay,
  pins,
  recentlyAdded,
  recommended,
}

/// How the listener arranged Home. The default value is Home as it ships.
@immutable
class HomeLayout {
  const HomeLayout({this.order = const [], this.hidden = const {}});

  /// Part names in the listener's order. Parts missing from it keep their
  /// shipped place; see [parts].
  final List<String> order;

  /// Names of the parts turned off.
  final Set<String> hidden;

  bool get isDefault => order.isEmpty && hidden.isEmpty;

  /// Every part in the listener's order. A part the saved order does not
  /// name, such as a new one, goes after the part it follows in the shipped
  /// order.
  List<HomePart> get parts {
    final byName = HomePart.values.asNameMap();
    final ordered = <HomePart>[];
    for (final name in order) {
      final part = byName[name];
      if (part != null && !ordered.contains(part)) ordered.add(part);
    }
    for (final (index, part) in HomePart.values.indexed) {
      if (ordered.contains(part)) continue;
      var at = 0;
      for (var before = index - 1; before >= 0; before--) {
        final found = ordered.indexOf(HomePart.values[before]);
        if (found >= 0) {
          at = found + 1;
          break;
        }
      }
      ordered.insert(at, part);
    }
    return ordered;
  }

  bool shows(HomePart part) => !hidden.contains(part.name);

  HomeLayout withOrder(List<HomePart> parts) =>
      HomeLayout(order: [for (final part in parts) part.name], hidden: hidden);

  HomeLayout withVisible(HomePart part, bool visible) => HomeLayout(
    order: order,
    hidden: visible ? ({...hidden}..remove(part.name)) : {...hidden, part.name},
  );

  /// Reads a saved layout. Anything unreadable is left out, so a damaged one
  /// still gives a usable Home.
  factory HomeLayout.fromJson(Object? json) {
    List<String> names(Object? value) => [
      if (value is List)
        for (final name in value)
          if (name is String) name,
    ];
    if (json is! Map) return const HomeLayout();
    return HomeLayout(
      order: names(json['order']),
      hidden: names(json['hidden']).toSet(),
    );
  }

  Map<String, Object?> toJson() => {
    'order': order,
    'hidden': hidden.toList()..sort(),
  };

  @override
  bool operator ==(Object other) =>
      other is HomeLayout &&
      listEquals(order, other.order) &&
      setEquals(hidden, other.hidden);

  @override
  int get hashCode =>
      Object.hash(Object.hashAll(order), Object.hashAllUnordered(hidden));
}
