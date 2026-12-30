// From Mornye (lib/widgets/player_lyrics.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder. Changed for NocTune:
// the fade of one row, and the part under the controls, each on its own.

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// Fades a lyric row out at the top and bottom of the list it is in.
///
/// Only the rows touching an edge are masked. A mask over the whole list
/// would composite all the lyrics on every frame of a word's sweep. Rows out
/// of sight are not drawn at all.
class LyricEdgeFade extends SingleChildRenderObjectWidget {
  LyricEdgeFade({
    super.key,
    this.padding = EdgeInsets.zero,
    this.top,
    required Widget child,
  }) : super(child: RepaintBoundary(child: child));

  /// The row's own room above and below its text.
  final EdgeInsets padding;

  /// Where a line leaving at the top is gone and where it is whole, below a
  /// bar that covers the top of the list; both 0 for no fade there.
  final ({double clear, double whole})? top;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderLyricEdgeFade(padding, top);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderLyricEdgeFade)
        ..padding = padding
        ..fadeTop = top;
}

/// Where a line leaving at the top is gone, and where it is whole.
const _clear = 6.0;
const _whole = 20.0;

class _RenderLyricEdgeFade extends RenderProxyBox {
  _RenderLyricEdgeFade(this._padding, this._top);

  ({double clear, double whole})? _top;
  set fadeTop(({double clear, double whole})? value) {
    if (value == _top) return;
    _top = value;
    markNeedsPaint();
  }

  double get _goneAt => _top?.clear ?? _clear;
  double get _wholeAt => _top?.whole ?? _whole;

  EdgeInsets _padding;
  set padding(EdgeInsets value) {
    if (value == _padding) return;
    _padding = value;
    markNeedsPaint();
  }

  @override
  bool get alwaysNeedsCompositing => child != null;

  @override
  ShaderMaskLayer? get layer => super.layer as ShaderMaskLayer?;

  @override
  void paint(PaintingContext context, Offset offset) {
    final viewport = RenderAbstractViewport.of(this).paintBounds;
    final edge = (viewport.height * 0.2).clamp(0.0, 28.0);
    // A little extra room for a word's lift and a line's blur.
    final start = offset.dy + _padding.top - 4;
    final end = offset.dy + size.height - _padding.bottom + 4;
    if (size.isEmpty || end <= _goneAt || start >= viewport.height - edge / 3) {
      layer = null;
      return;
    }
    final top = start < _wholeAt;
    final bottom = end > viewport.height - edge;
    if ((!top && !bottom) || edge == 0) {
      layer = null;
      super.paint(context, offset);
      return;
    }

    final band = Rect.fromLTRB(
      0,
      top ? -1 : viewport.height - edge,
      viewport.width,
      bottom ? viewport.height + 1 : _wholeAt,
    );
    final fraction = edge / viewport.height;
    const none = Color(0x00FFFFFF);
    const ink = Colors.white;
    final mask = layer ?? ShaderMaskLayer();
    if (mask.maskRect != band) {
      mask
        ..maskRect = band
        ..blendMode = BlendMode.dstIn
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [if (top) none, ink, ink, none],
          stops: [
            if (top) _goneAt / viewport.height,
            top ? (_wholeAt / viewport.height).clamp(0, 1 - fraction) : 0,
            1 - fraction,
            1 - fraction / 3,
          ],
        ).createShader(viewport.shift(-band.topLeft));
    }
    layer = mask;
    context.pushLayer(mask, super.paint, offset);
  }
}

/// The lyrics run on behind the player's controls, over the lowest [covered]
/// pixels. That part is only seen as far as [shown], from 0 to 1, as the
/// controls fade away.
class LyricsCover extends InheritedWidget {
  LyricsCover({
    super.key,
    required this.covered,
    required double shown,
    required Widget child,
  }) : super(child: _CoverMask(covered, shown, child));

  final double covered;

  /// How much of the lyrics' foot may be behind the controls.
  static double heightOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<LyricsCover>()?.covered ?? 0;

  @override
  bool updateShouldNotify(LyricsCover oldWidget) =>
      oldWidget.covered != covered;
}

class _CoverMask extends SingleChildRenderObjectWidget {
  const _CoverMask(this.covered, this.shown, Widget child)
    : super(child: child);

  final double covered;
  final double shown;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderCoverMask(covered, shown);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderCoverMask).update(covered, shown);
}

class _RenderCoverMask extends RenderProxyBox {
  _RenderCoverMask(this._covered, this._shown);

  double _covered;
  double _shown;

  void update(double covered, double shown) {
    if (covered == _covered && shown == _shown) return;
    _covered = covered;
    _shown = shown;
    markNeedsPaint();
  }

  @override
  bool get alwaysNeedsCompositing => child != null;

  @override
  ShaderMaskLayer? get layer => super.layer as ShaderMaskLayer?;

  @override
  void paint(PaintingContext context, Offset offset) {
    // With the controls away nothing is masked, so the lyrics are drawn
    // straight to the screen.
    if (_shown >= 1 || _covered <= 0 || size.isEmpty) {
      layer = null;
      super.paint(context, offset);
      return;
    }
    const fade = 28.0;
    final band = Rect.fromLTRB(
      0,
      size.height - _covered - fade,
      size.width,
      size.height + 1,
    );
    final hidden = Colors.white.withValues(alpha: _shown.clamp(0.0, 1.0));
    final mask = (layer ?? ShaderMaskLayer())
      ..maskRect = band.shift(offset)
      ..blendMode = BlendMode.dstIn
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Colors.white, hidden, hidden],
        stops: [0, fade / band.height, 1],
      ).createShader(Offset.zero & band.size);
    layer = mask;
    context.pushLayer(mask, super.paint, offset);
  }
}
