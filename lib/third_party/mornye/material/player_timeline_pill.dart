// From Mornye (lib/widgets/player_timeline_pill.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder's parent. Changed for NocTune:
// only the Material look's box.

import 'package:flutter/material.dart';

/// The touch target of a pill under the player's timeline, with the pill in
/// its middle.
class PlayerTimelinePillBox extends StatelessWidget {
  const PlayerTimelinePillBox({super.key, required this.child});

  final Widget child;

  /// The height it keeps clear for a finger.
  static double heightOf(BuildContext context) => 48;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
    child: Center(widthFactor: 1, child: child),
  );
}
