// From Mornye (lib/widgets/player_underlay.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder's parent. Changed for NocTune:
// only the receding page, never as a picture, with the sheets' part of it.

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show PipelineOwner, RenderTransform;

import '../../../features/playback/now_playing_route.dart';

/// A page that recedes as the phone player grows over it ([followsPlayer],
/// for the shell) or a sheet opens over the route it is in ([SheetRecede]).
/// [fill] paints what the shrinking page uncovers; without one the page
/// recedes over what is already below it. Only painted: nothing builds again.
class PageRecede extends SingleChildRenderObjectWidget {
  const PageRecede({
    super.key,
    this.fill,
    this.followsPlayer = false,
    required Widget super.child,
  });

  final Color? fill;
  final bool followsPlayer;

  @override
  RenderPageRecede createRenderObject(BuildContext context) {
    final page = RenderPageRecede(fill, followsPlayer: followsPlayer);
    SheetRecede._pages[context as Element] = page;
    return page;
  }

  @override
  void updateRenderObject(BuildContext context, RenderPageRecede renderObject) {
    renderObject
      ..fill = fill
      ..followsPlayer = followsPlayer;
  }
}

/// Which page recedes under a sheet, and how far. A sheet's route picks the
/// page with [find] and moves it with [drive] as it moves.
abstract final class SheetRecede {
  static final _pages = <Element, RenderPageRecede>{};
  static final _drives = <Object, (RenderPageRecede, double)>{};

  /// The outermost receding page drawn by [route], or null.
  static Object? find(ModalRoute<dynamic> route) {
    final root = route.subtreeContext;
    if (root == null) return null;
    RenderPageRecede? found;
    var depth = 0;
    for (final MapEntry(key: element, value: page) in _pages.entries) {
      if (!element.mounted || (found != null && element.depth >= depth)) {
        continue;
      }
      var inside = false;
      element.visitAncestorElements((ancestor) {
        inside = identical(ancestor, root);
        return !inside;
      });
      if (inside) {
        found = page;
        depth = element.depth;
      }
    }
    return found;
  }

  /// Recedes [page] by [depth] of its size for [sheet]; a page under two
  /// sheets takes the deeper. A depth of 0 lets the sheet go.
  static void drive(Object sheet, Object? page, double depth) {
    final before = _drives[sheet]?.$1;
    if (page is RenderPageRecede && depth > 0) {
      _drives[sheet] = (page, depth);
    } else {
      _drives.remove(sheet);
    }
    if (before != null && !identical(before, page)) _settle(before);
    if (page is RenderPageRecede) _settle(page);
  }

  static void _settle(RenderPageRecede page) {
    if (!_pages.containsValue(page)) return;
    var depth = 0.0;
    for (final (target, value) in _drives.values) {
      if (identical(target, page) && value > depth) depth = value;
    }
    page.sheetDepth = depth;
  }
}

class RenderPageRecede extends RenderTransform {
  RenderPageRecede(this._fill, {required bool followsPlayer})
    : _followsPlayer = followsPlayer,
      super(transform: Matrix4.identity(), alignment: Alignment.center);

  /// How much smaller the page is under a fully open player.
  static const _depth = 0.06;

  bool _followsPlayer;
  set followsPlayer(bool value) {
    if (_followsPlayer == value) return;
    _followsPlayer = value;
    if (!attached) return;
    value
        ? NowPlayingRoute.growth.addListener(_follow)
        : NowPlayingRoute.growth.removeListener(_follow);
    _follow();
  }

  Color? _fill;
  set fill(Color? value) {
    if (_fill == value) return;
    _fill = value;
    if (_scale < 1) markNeedsPaint();
  }

  /// How much smaller a sheet over this page makes it.
  double _sheetDepth = 0;
  set sheetDepth(double value) {
    if (_sheetDepth == value) return;
    _sheetDepth = value;
    if (attached) _follow();
  }

  double _scale = 1;

  void _follow() {
    final player = _followsPlayer ? NowPlayingRoute.growth.value : 0.0;
    final scale = 1 - _depth * player - _sheetDepth;
    if (scale == _scale) return;
    _scale = scale;
    transform = Matrix4.diagonal3Values(scale, scale, 1);
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    if (_followsPlayer) NowPlayingRoute.growth.addListener(_follow);
    _follow();
  }

  @override
  void detach() {
    if (_followsPlayer) NowPlayingRoute.growth.removeListener(_follow);
    super.detach();
  }

  @override
  void dispose() {
    SheetRecede._pages.removeWhere((_, page) => identical(page, this));
    super.dispose();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final fill = _fill;
    if (fill != null && _scale < 1) {
      context.canvas.drawRect(offset & size, Paint()..color = fill);
    }
    super.paint(context, offset);
  }
}
