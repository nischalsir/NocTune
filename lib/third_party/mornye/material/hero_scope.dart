// From Mornye (lib/widgets/collection_hero/hero_scope.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder's parent. Changed for NocTune:
// a phone's two forms, without the column beside the songs.

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

/// How a Material collection page sets its cover and its songs.
enum CollectionForm {
  /// The cover runs across an upright phone, over the songs.
  over,

  /// The cover and its title stand side by side, over the songs.
  side,

  /// The cover, its title and buttons keep a column of their own, and the
  /// songs scroll in one beside it.
  pane,
}

/// The form of the collection page around [context], from its size.
CollectionForm collectionFormOf(BuildContext context) {
  final size = MediaQuery.sizeOf(context);
  return size.width < size.height ? CollectionForm.over : CollectionForm.side;
}

/// The side margin of a page with its cover beside the title.
double collectionMarginOf(BuildContext context) =>
    MediaQuery.widthOf(context) >= 900 ? 24 : 28;

/// How far the page has scrolled its cover away, for the parts that follow
/// it by paint alone: the header sets it while it lays out.
class HeroScroll extends ChangeNotifier {
  double _along = 0;
  double _ride = 0;
  double _roll = 0;

  /// From the whole cover at 0 to its small shape in the bar at 1.
  double get along => _along;

  /// From 0 to 1 while the button leaves the corner for the bar.
  double get ride => _ride;

  /// How far the button in the corner has rolled, in radians.
  double get roll => _roll;

  void update({
    required double along,
    required double ride,
    required double roll,
  }) {
    if (along == _along && ride == _ride && roll == _roll) return;
    _along = along;
    _ride = ride;
    _roll = roll;
    notifyListeners();
  }
}

/// Where a page's action buttons are being built: its one main action sits in
/// the corner of the cover, the others in a row beside the details.
enum HeroPlace { corner, row, details, bar }

/// Tells a page's own header widgets that they are part of the wide cover.
class HeroScope extends InheritedWidget {
  const HeroScope({
    super.key,
    required this.place,
    required this.scroll,
    this.form = CollectionForm.over,
    required super.child,
  });

  final HeroPlace place;
  final HeroScroll scroll;
  final CollectionForm form;

  static HeroScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<HeroScope>();

  static HeroPlace? placeOf(BuildContext context) => maybeOf(context)?.place;

  /// Fades [child] as the button from the corner takes its place in the bar.
  static Widget givesWay(BuildContext context, Widget child) {
    final scope = maybeOf(context);
    // A wide bar has room for the button before its actions.
    if (scope?.place != HeroPlace.bar || scope!.form != CollectionForm.over) {
      return child;
    }
    return FadeTransition(
      opacity: Animation.fromValueListenable(
        _Ride(scope.scroll),
        // Gone before the button's edge reaches it.
        transformer: (ride) => 1 - ((ride - 0.45) / 0.3).clamp(0.0, 1.0),
      ),
      child: child,
    );
  }

  @override
  bool updateShouldNotify(HeroScope oldWidget) =>
      place != oldWidget.place ||
      scroll != oldWidget.scroll ||
      form != oldWidget.form;
}

class _Ride extends ValueListenable<double> {
  const _Ride(this.scroll);

  final HeroScroll scroll;

  @override
  double get value => scroll.ride;

  @override
  void addListener(VoidCallback listener) => scroll.addListener(listener);

  @override
  void removeListener(VoidCallback listener) => scroll.removeListener(listener);
}
