// From Mornye (lib/routes/now_playing_route.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder's parent. Changed for NocTune:
// only how a phone player that grows part by part is drawn.

import 'package:flutter/material.dart';

import '../../../features/playback/now_playing_route.dart';
import '../growing_player.dart' show PlayerSurfaceClipper;
import 'player_morph.dart';

/// How much of the mini player's fill a surface [open] this far still wears
/// over the page: none by the time its cover and title are the page's own.
double partsCopyOpacity(double open) =>
    ((playerMorphHandOver - open) / 0.14).clamp(0.0, 1.0);

/// A phone's player on its way: a window onto the whole page, which stays
/// where it is, over the app dimmed around it. The page's parts move on
/// their own ([PlayerMorphPart]), and a copy of the mini player rides the
/// window's top edge until they take over from it.
class GrowingParts extends StatelessWidget {
  const GrowingParts({
    super.key,
    required this.route,
    required this.open,
    required this.window,
    required this.radius,
    required this.card,
    required this.held,
    required this.copy,
    required this.child,
  });

  final NowPlayingRoute route;
  final double open;
  final Rect window;
  final double radius;

  /// The mini player's size.
  final Size card;

  /// Whether the copy still shows the cover and the title.
  final bool held;
  final Widget copy;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final fading = partsCopyOpacity(open);
    final whole =
        open >= 1 && window == Offset.zero & MediaQuery.sizeOf(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        IgnorePointer(
          child: CustomPaint(
            painter: _PlayerScrim(
              route,
              whole ? 0 : 0.32 * open,
              window,
              radius,
            ),
          ),
        ),
        ClipRRect(
          clipper: PlayerSurfaceClipper(
            RRect.fromRectAndRadius(window, Radius.circular(radius)),
          ),
          clipBehavior: whole ? Clip.none : Clip.antiAlias,
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerHigh
                  .withValues(alpha: fading),
            ),
            child: child,
          ),
        ),
        if (held || fading > 0)
          Positioned.fromRect(
            rect: window.topLeft & card,
            child: IgnorePointer(
              child: ExcludeSemantics(
                child: PlayerMorphCopy(held: held, fading: fading, child: copy),
              ),
            ),
          ),
      ],
    );
  }
}

class _PlayerScrim extends CustomPainter {
  const _PlayerScrim(this.route, this.opacity, this.surface, this.radius);

  final NowPlayingRoute route;
  final double opacity;
  final Rect surface;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    if (opacity <= 0) return;
    final screen = Offset.zero & size;
    final inside = surface.deflate(radius + 1).intersect(screen);
    final tint = Paint()
      ..color = Colors.black.withValues(alpha: opacity)
      ..isAntiAlias = false;
    if (inside.isEmpty || playerMorphParts(route).isEmpty) {
      canvas.drawRect(screen, tint);
      return;
    }
    // Adjacent strips meet without blending a shared edge twice.
    canvas
      ..drawRect(Rect.fromLTRB(0, 0, size.width, inside.top), tint)
      ..drawRect(Rect.fromLTRB(0, inside.bottom, size.width, size.height), tint)
      ..drawRect(Rect.fromLTRB(0, inside.top, inside.left, inside.bottom), tint)
      ..drawRect(
        Rect.fromLTRB(inside.right, inside.top, size.width, inside.bottom),
        tint,
      );
  }

  @override
  bool shouldRepaint(_PlayerScrim oldDelegate) =>
      route != oldDelegate.route ||
      opacity != oldDelegate.opacity ||
      surface != oldDelegate.surface ||
      radius != oldDelegate.radius;
}
