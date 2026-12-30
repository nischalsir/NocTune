// From Mornye (lib/widgets/playlist_pocket/library_pocket.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder's parent. Changed for NocTune:
// its own names and imports.

import 'package:flutter/material.dart';

import '../../../data/models/track.dart';
import 'cover_restack.dart';
import 'playlist_pocket.dart';
import 'pocket_motion.dart';

/// The room the covers of a closed pocket need over it, as a share of its
/// side.
const double pocketHeadroom = PocketMotion.peek / pocketUnits;

/// A pocket in a grid of the Library, with the room over it.
class PocketCell extends StatelessWidget {
  const PocketCell({
    super.key,
    required this.songs,
    this.over = false,
    this.name,
    this.radius = 0,
    required this.front,
  });

  final List<Track> songs;
  final bool over;

  /// What it stands for in a [CoverRestack], with the corners it has there.
  final String? name;
  final double radius;
  final Widget front;

  @override
  Widget build(BuildContext context) => AspectRatio(
    aspectRatio: 1 / (1 + pocketHeadroom),
    child: Align(
      alignment: Alignment.bottomCenter,
      child: AspectRatio(
        aspectRatio: 1,
        child: LibraryPocket(
          songs: songs,
          over: over,
          name: name,
          radius: radius,
          front: front,
        ),
      ),
    ),
  );
}

/// A pocket that lies on a page of the Library: it keeps up with [songs], and
/// opens for songs held [over] it.
class LibraryPocket extends StatefulWidget {
  const LibraryPocket({
    super.key,
    required this.songs,
    this.over = false,
    this.near = false,
    this.name,
    this.radius = 0,
    required this.front,
  });

  /// The newest ones, the last one added first.
  final List<Track> songs;
  final bool over;

  /// Under a pointer it opens a little.
  final bool near;

  /// What it stands for in a [CoverRestack], with the corners it has there.
  final String? name;
  final double radius;
  final Widget front;

  @override
  State<LibraryPocket> createState() => _LibraryPocketState();
}

class _LibraryPocketState extends State<LibraryPocket> {
  late final _motion = PocketMotion(widget.songs);
  late bool _seen;

  @override
  void initState() {
    super.initState();
    _seen = widget.songs.isNotEmpty;
  }

  @override
  void didUpdateWidget(LibraryPocket oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.songs, widget.songs)) {
      final had = oldWidget.songs.map((song) => song.id).toSet();
      _motion.follow(widget.songs);
      if (!_seen) {
        // The first songs were there all along: they stand up out of the
        // pocket, which does not jump as it does for a new one.
        _motion
          ..settle()
          ..rise();
      } else if (widget.songs.any((song) => !had.contains(song.id))) {
        _motion.jump();
      }
      _seen = true;
    }
    if (oldWidget.over != widget.over || oldWidget.near != widget.near) {
      _motion.open.target = widget.over
          ? 1
          : widget.near
          ? .34
          : 0;
      _motion.wake();
    }
  }

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pocket = PlaylistPocket(motion: _motion, front: widget.front);
    final name = widget.name;
    return name == null
        ? pocket
        : RestackCover(
            names: () => [name],
            radius: widget.radius,
            // It travels as its front alone.
            onArrived: _motion.rise,
            child: pocket,
          );
  }
}
