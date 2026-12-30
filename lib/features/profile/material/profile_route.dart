// From Mornye (lib/screens/settings/profile/profile_route.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in lib/third_party/mornye. Changed for NocTune:
// its own names and imports.

import 'package:flutter/material.dart';

import '../../../core/theme/theme_glide.dart';
import '../../../third_party/mornye/material/grown_page_route.dart';
import '../../settings/places/settings_place_route.dart';
import '../profile_avatar.dart';
import '../user_profile.dart';
import 'profile_page.dart';

typedef ProfileReturn = ({double opening, double scroll});

/// The profile, whose photo grows out of the small one it was opened from.
class ProfileRoute extends GrownPageRoute {
  ProfileRoute({
    required this.profile,
    this.from,
    this.sourceOpacity,
    this.photoSize = settingsPhotoSize,
    this.resume,
  });

  /// The point where the profile background fully covers Settings.
  static const coveredAt = .42;

  final UserProfile profile;

  /// The small photo on the page below.
  final GlobalKey? from;

  /// A phone's card may still be fading in when it gives up its photo.
  final Animation<double>? sourceOpacity;

  /// The size of that photo, which stands in at once on the way.
  final double photoSize;

  /// A second tap may catch a photo partway back from the top bar.
  final ProfileReturn? resume;
  late double scrollOffset = resume?.scroll ?? 0;

  @override
  AnimationController createAnimationController() {
    final clock = super.createAnimationController();
    if (resume != null && !still) clock.value = resume!.opening;
    return clock;
  }

  /// A popped route cannot be pushed again. Once the card is visible, let
  /// it take back the photo and push a new route at the same position.
  ProfileReturn? takeReturn() {
    final clock = controller;
    if (isActive ||
        clock == null ||
        clock.status != AnimationStatus.reverse ||
        clock.value >= coveredAt) {
      return null;
    }
    final position = (opening: clock.value, scroll: scrollOffset);
    clock.value = 0;
    return position;
  }

  /// Where the small photo is, in the page's own room.
  Rect? get source => placeOf(from?.currentContext?.findRenderObject());

  @override
  Widget buildContent(BuildContext context) => RestingTheme(
    child: ProfilePage(profile: profile, route: this),
  );
}

/// Opens the profile out of [from], where the places of Settings open.
/// Completes once it is gone again.
Future<void> openProfile(
  BuildContext context,
  UserProfile profile, {
  GlobalKey? from,
  Animation<double>? sourceOpacity,
  ProfileReturn? resume,
  ValueChanged<ProfileRoute>? onOpening,
}) {
  final photo = from?.currentContext?.size?.shortestSide;
  final route = ProfileRoute(
    profile: profile,
    from: from,
    sourceOpacity: sourceOpacity,
    photoSize: photo ?? settingsPhotoSize,
    resume: resume,
  );
  settingsPlaceNavigator(context).push(route);
  onOpening?.call(route);
  return route.completed;
}
