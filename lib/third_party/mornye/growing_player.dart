// From Mornye (lib/routes/now_playing_route.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder. Changed for NocTune:
// only how the growing player is drawn; the route is NocTune's own.

import 'package:flutter/material.dart';

/// The corner of the mini-player, which the player's surface keeps while it
/// grows and rounds off to nothing as it fills the screen.
const kPlayerSurfaceRadius = 32.0;

/// The shadow under the player's square cover, which the cover rising out of
/// the mini-player takes on as it goes.
const kPlayerCoverShadow = BoxShadow(
  color: Color(0x40000000),
  blurRadius: 28,
  offset: Offset(0, 16),
);

/// The player on its way between the mini-player and the whole screen: the
/// page, scaled from its top left inside the surface it shows through, and
/// its cover flying over both.
class GrowingPlayer extends StatelessWidget {
  const GrowingPlayer({
    super.key,
    required this.surface,
    required this.radius,
    required this.opacity,
    required this.child,
    this.cover,
    this.coverBounds,
    this.open = 1,
    this.miniCoverRadius = 6,
    this.fullCoverShown,
  });

  final Rect surface;
  final double radius;
  final double opacity;
  final Widget child;

  /// The flying cover, where it is now; null leaves the page its own.
  final Widget? cover;
  final Rect? coverBounds;

  /// How far the player is open, from 0 to 1, for the cover's corner.
  final double open;

  /// The corner of the mini-player's cover, where the flying one lands.
  final double miniCoverRadius;

  /// Set when the flying cover leaves a full screen one: how much of it shows.
  /// It has no corner or shadow of its own there, and its lower edge fades
  /// into the page until it lands.
  final double? fullCoverShown;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final scale = surface.width / size.width;
    final away = open.clamp(0.0, 1.0);
    final corner = BorderRadius.circular(
      fullCoverShown == null
          ? miniCoverRadius + (12 - miniCoverRadius) * away
          : miniCoverRadius * (1 - away),
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        // Every state builds the same layers, so the page is never moved to
        // a new parent and built again.
        ClipRRect(
          clipper: PlayerSurfaceClipper(
            RRect.fromRectAndRadius(surface, Radius.circular(radius)),
          ),
          clipBehavior: surface == Offset.zero & size
              ? Clip.none
              : Clip.antiAlias,
          child: Opacity(
            opacity: opacity,
            child: Transform(
              transform: Matrix4.translationValues(surface.left, surface.top, 0)
                ..scaleByDouble(scale, scale, 1, 1),
              child: RepaintBoundary(child: child),
            ),
          ),
        ),
        if (coverBounds case final bounds?)
          Positioned.fromRect(
            rect: bounds,
            child: IgnorePointer(
              child: switch (fullCoverShown) {
                null => DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: corner,
                    boxShadow: [
                      BoxShadow.lerp(null, kPlayerCoverShadow, away)!,
                    ],
                  ),
                  child: ClipRRect(borderRadius: corner, child: cover),
                ),
                final shown => ClipRRect(
                  borderRadius: corner,
                  child: Opacity(
                    opacity: shown,
                    child: ShaderMask(
                      blendMode: BlendMode.dstIn,
                      shaderCallback: (bounds) => LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: const [0, 0.58, 1],
                        colors: [
                          Colors.white,
                          Colors.white,
                          Colors.white.withValues(alpha: 1 - away),
                        ],
                      ).createShader(bounds),
                      child: cover,
                    ),
                  ),
                ),
              },
            ),
          ),
      ],
    );
  }
}

class PlayerSurfaceClipper extends CustomClipper<RRect> {
  const PlayerSurfaceClipper(this.surface);

  final RRect surface;

  @override
  RRect getClip(Size size) => surface;

  @override
  bool shouldReclip(PlayerSurfaceClipper old) => old.surface != surface;
}

/// Remembers where a spring is. A player that lands on the mini-player goes
/// a few points past its end, which an animation controller cuts off.
class LandingSimulation extends Simulation {
  LandingSimulation(this._spring);

  final Simulation _spring;
  double position = 0;

  @override
  double x(double time) => position = _spring.x(time);

  @override
  double dx(double time) => _spring.dx(time);

  @override
  bool isDone(double time) => _spring.isDone(time);
}
