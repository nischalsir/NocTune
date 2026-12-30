// From Mornye (lib/widgets/player_lyrics.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder's parent. Changed for NocTune:
// only the room above.

import 'package:flutter/widgets.dart';

/// Where lines leaving at the top are gone, and where they are whole.
typedef LyricsTopFade = ({double clear, double whole});

/// Tells the lyrics that the page's own bar covers their top [height]: they
/// pass under it, and rest below it.
class LyricsRoomAbove extends InheritedWidget {
  const LyricsRoomAbove({
    super.key,
    required this.height,
    required this.fade,
    required super.child,
  });

  final double height;

  /// How the lines leave under the bar, or [noFade] where it blurs them.
  final LyricsTopFade fade;

  static const LyricsTopFade noFade = (clear: 0, whole: 0);

  static double heightOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<LyricsRoomAbove>()?.height ??
      0;

  static LyricsTopFade? fadeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<LyricsRoomAbove>()?.fade;

  @override
  bool updateShouldNotify(LyricsRoomAbove oldWidget) =>
      height != oldWidget.height || fade != oldWidget.fade;
}
