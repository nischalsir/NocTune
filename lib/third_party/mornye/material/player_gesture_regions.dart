// From Mornye (lib/widgets/player_gesture_regions.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder's parent. Changed for NocTune:
// its own names and imports.

import 'package:flutter/widgets.dart';

import '../../../features/playback/now_playing_route.dart';
import '../drag_region.dart';
import '../track_swipe.dart';
import 'up_next_stage.dart';

/// The footer opens the queue upwards and dismisses the route downwards.
/// Where the player folds into its queue, it does so under the finger.
class PlayerQueueSwipeRegion extends StatefulWidget {
  const PlayerQueueSwipeRegion({
    super.key,
    required this.onOpenQueue,
    required this.child,
  });

  final VoidCallback onOpenQueue;
  final Widget child;

  @override
  State<PlayerQueueSwipeRegion> createState() => _PlayerQueueSwipeRegionState();
}

class _PlayerQueueSwipeRegionState extends State<PlayerQueueSwipeRegion> {
  bool _forwarding = false;
  bool _pulling = false;
  double _total = 0;

  @override
  Widget build(BuildContext context) {
    final route = NowPlayingRoute.routeOf(context);
    final playerRoute = route is NowPlayingRoute ? route : null;
    final stage = UpNextScope.maybeOf(context);
    return PlayerDragRegion(
      axis: Axis.vertical,
      group: playerRoute?.verticalDrags,
      behavior: HitTestBehavior.translucent,
      onStart: (_) {
        _total = 0;
        _forwarding = false;
        _pulling = false;
      },
      onUpdate: (details) {
        if (_forwarding) {
          playerRoute?.updateDrag(details);
          return;
        }
        _total += details.primaryDelta ?? 0;
        // The recognizer has already applied the device's drag threshold.
        if (stage != null && (_pulling || _total < 0)) {
          _pulling = true;
          stage.pull(details.primaryDelta ?? 0);
        } else if (_total > 0 && playerRoute != null) {
          _forwarding = true;
          playerRoute
            ..startDrag()
            ..updateDrag(details);
        }
      },
      onEnd: (details) {
        if (_forwarding) {
          playerRoute?.endDrag(details);
        } else if (_pulling) {
          stage?.release(details.primaryVelocity ?? 0);
        } else if ((details.primaryVelocity ?? 0) < -300 || _total < -40) {
          widget.onOpenQueue();
        }
      },
      onCancel: () {
        if (_forwarding) playerRoute?.cancelDrag();
        if (_pulling && stage != null && stage.pulling) stage.close();
      },
      child: widget.child,
    );
  }
}

/// Artwork forwards vertical drags inside scroll views to the player route.
/// Upwards they fold the player into its queue, where it does that.
class PlayerArtworkDragRegion extends StatelessWidget {
  const PlayerArtworkDragRegion({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final route = NowPlayingRoute.routeOf(context);
    if (route is! NowPlayingRoute) return PlayerTrackSwipeRegion(child: child);
    if (UpNextScope.maybeOf(context) != null) {
      // The footer's own region goes both ways.
      return PlayerTrackSwipeRegion(
        child: PlayerQueueSwipeRegion(onOpenQueue: () {}, child: child),
      );
    }
    return PlayerTrackSwipeRegion(
      child: PlayerDragRegion(
        axis: Axis.vertical,
        group: route.verticalDrags,
        onStart: (_) => route.startDrag(),
        onUpdate: (details) => route.updateDrag(details),
        onEnd: (details) => route.endDrag(details),
        onCancel: route.cancelDrag,
        child: child,
      ),
    );
  }
}
