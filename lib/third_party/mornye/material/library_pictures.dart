// From Mornye (lib/screens/settings/places/pictures/library_pictures.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder's parent. Changed for NocTune:
// its own names and imports.

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../onboarding/onboarding_motion.dart';
import 'picture_canvas.dart';
import 'picture_facts.dart';

/// The covers of the Library.
class LibraryPictures {
  LibraryPictures(this.kit);

  final PictureCanvas kit;

  PictureFacts get _facts => kit.facts;

  // ---- folders

  int? _count;
  double _last = 0;
  double _drift = 0;

  /// The Library's covers in rows that pass each other. A scan runs over them
  /// as a wave, and songs that were added pop up.
  void folders(Rect room, double open) {
    const gap = 8.0;
    final size = clamped(room.height / 2.25, 48, 112);
    final cell = size + gap;
    final columns = (room.width / cell).ceil() + 2;
    // A row runs through the tile's centre. The open picture centres
    // the gap between two rows. Bring more rows in from beyond the edges.
    final origin = room.center.dy - (1 + open * .5) * cell;
    final firstRow = ((room.top - size / 2 - origin) / cell).ceil();
    final lastRow = ((room.bottom + size / 2 - origin) / cell).floor();

    // Keep the distance in cells. A resize mustn't reapply all the
    // seconds of drift so far at a different cover size.
    if (_last != kit.now) {
      _drift =
          (_drift + (kit.now - _last) * 7 / cell) %
          (PictureCanvas.coverCount * 3);
      _last = kit.now;
    }

    final added = kit.spring('songs added', 0, stiffness: 120, damping: .5);
    final count = _facts.songCount;
    if (count != null && _count != null && count > _count!) {
      kit.nudge('songs added', 1);
    }
    _count = count ?? _count;

    final scanning = clamped(kit.flag('scanning', _facts.scanning));
    final sweep = mix(-60, room.width + 60, kit.now % 1.8 / 1.6);
    for (var row = firstRow; row <= lastRow; row++) {
      final y = origin + row * cell;
      final moved = row.isOdd ? _drift : -_drift;
      final first = (-moved).floor();
      for (var i = -1; i < columns; i++) {
        final column = i + first;
        final x = room.left + (column + moved) * cell + size / 2;
        if (x + cell / 2 < room.left || x - cell / 2 > room.right) continue;
        final away = (x - room.left - sweep) / 46;
        final wave = scanning * math.exp(-away * away);
        final pop = (column + row) % 3 == 0 ? added : 0;
        kit.cover(
          (column * 5 + row * 7) % PictureCanvas.coverCount,
          x,
          y,
          size / 2 * (1 + .1 * wave - .6 * pop),
          corner: mix(14, 26, wave),
        );
      }
    }
    if (count != null) {
      kit.caption(room, open, 'songs', _facts.words.songs(count));
    }
  }
}
