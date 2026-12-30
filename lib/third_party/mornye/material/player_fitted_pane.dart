// From Mornye (lib/widgets/player_fitted_pane.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder's parent. Changed for NocTune:
// its own names and imports.

import 'package:flutter/widgets.dart';

/// A landscape pane's controls in a short window, as a phone on its side:
/// scaled down to the pane instead of scrolled, so no control is cut off.
class PlayerFittedPane extends StatelessWidget {
  const PlayerFittedPane({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, pane) => Center(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: SizedBox(
          width: pane.maxWidth,
          child: Column(mainAxisSize: MainAxisSize.min, children: children),
        ),
      ),
    ),
  );
}
