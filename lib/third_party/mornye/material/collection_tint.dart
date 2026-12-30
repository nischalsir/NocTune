// From Mornye (lib/widgets/collection_scaffold.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder's parent. Changed for NocTune:
// its own names and imports.

import 'package:flutter/material.dart';

import 'page_ground.dart';
import 'player_artwork_theme.dart';

/// Gives a whole page the colours of the cover it opens with. The page's
/// background moves to them; the controls take them in one step.
class CollectionTint extends StatelessWidget {
  const CollectionTint({
    super.key,
    required this.source,
    this.previewSource,
    this.color,
    required this.child,
  });

  /// The cover, as a link or a file; the app's own colours without one.
  final String? source;

  /// The small copy of the cover the page was opened from.
  final String? previewSource;

  /// The page's colour without a cover, as a mood has.
  final Color? color;
  final Widget child;

  @override
  Widget build(BuildContext context) => PlayerArtworkTheme(
    artUri: source,
    previewUri: previewSource,
    color: color,
    fadesSurfaceOnly: true,
    deferLocalPalette: true,
    child: Builder(
      builder: (context) {
        final scheme = Theme.of(context).colorScheme;
        final surface = scheme.surface;
        return PageGround(
          color: surface,
          container: scheme.surfaceContainer,
          child: PlayerArtworkSurface(surface: surface, child: child),
        );
      },
    ),
  );
}
