// From Mornye (lib/widgets/mornye_player_queue.dart,
// lib/widgets/player_queue_dismissible.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder. Changed for NocTune:
// the queue is passed in, a change shows before the player reports it, and
// the desktop panel is left out.

import 'package:audio_service/audio_service.dart';
import 'package:flutter/cupertino.dart' show CupertinoColors, CupertinoIcons;
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';

import 'context_menu.dart';
import 'motion.dart';
import 'squircle_border.dart';
import 'track_swipe.dart';

/// A track still to come, and its place in the whole queue.
typedef UpcomingTrack = ({int index, MediaItem item});

/// The player's queue page: shuffle and repeat, then the tracks to come. A
/// tap jumps to one, a swipe towards its start removes it and the handle
/// moves it.
class MornyePlayerQueue extends StatefulWidget {
  const MornyePlayerQueue({
    super.key,
    required this.tracks,
    required this.empty,
    required this.shuffling,
    required this.repeat,
    required this.autoplay,
    required this.autoMix,
    required this.cover,
    required this.actions,
    required this.onShuffle,
    required this.onRepeat,
    required this.onAutoplay,
    required this.onAutoMix,
    required this.onSelected,
    required this.onRemoved,
    required this.onMoved,
  });

  final List<UpcomingTrack> tracks;

  /// Said in place of the list when nothing is to come.
  final String empty;
  final bool shuffling;
  final AudioServiceRepeatMode repeat;

  /// Whether songs from the library follow the last one chosen.
  final bool autoplay;

  /// Whether songs are blended into each other.
  final bool autoMix;
  final Widget Function(MediaItem item, double size) cover;

  /// What the menu beside the title offers.
  final List<(IconData, String, VoidCallback)> actions;
  final VoidCallback onShuffle;
  final VoidCallback onRepeat;
  final VoidCallback onAutoplay;

  /// Null where songs can't be blended.
  final VoidCallback? onAutoMix;

  /// These take places in the whole queue.
  final ValueChanged<int> onSelected;

  /// Null while the queue is locked.
  final ValueChanged<int>? onRemoved;

  /// Null while the order isn't the listener's to change.
  final void Function(int from, int to)? onMoved;

  @override
  State<MornyePlayerQueue> createState() => _MornyePlayerQueueState();
}

class _MornyePlayerQueueState extends State<MornyePlayerQueue> {
  /// The list as the listener has just left it, until the player's own
  /// catches up; a row would otherwise jump back and then over again.
  List<UpcomingTrack>? _pending;

  List<UpcomingTrack> get _tracks => _pending ?? widget.tracks;

  @override
  void didUpdateWidget(MornyePlayerQueue oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!listEquals(oldWidget.tracks, widget.tracks)) _pending = null;
  }

  void _move(int from, int to) {
    final first = _tracks.first.index;
    final items = [for (final track in _tracks) track.item];
    items.insert(to, items.removeAt(from));
    setState(
      () => _pending = [
        for (final (i, item) in items.indexed) (index: first + i, item: item),
      ],
    );
    widget.onMoved!(first + from, first + to);
  }

  void _remove(UpcomingTrack gone) {
    setState(
      () => _pending = [
        for (final track in _tracks)
          if (track.index != gone.index)
            (
              index: track.index > gone.index ? track.index - 1 : track.index,
              item: track.item,
            ),
      ],
    );
    widget.onRemoved!(gone.index);
  }

  Future<void> _showActions(BuildContext button) async {
    final action = await showMornyeContextMenu<VoidCallback>(
      context: button,
      builder: (menu) => MornyeContextMenu(
        dense: true,
        groups: [
          [
            for (final (icon, label, run) in widget.actions)
              MornyeMenuAction(
                icon: icon,
                label: label,
                onPressed: () => Navigator.of(menu).pop(run),
              ),
          ],
        ],
      ),
    );
    if (mounted) action?.call();
  }

  @override
  Widget build(BuildContext context) {
    final type = Theme.of(context).textTheme;
    final tracks = _tracks;
    // The same track can be queued twice: each entry is known by the track
    // and how many times it has come up before it, which stays the same as
    // other entries move or go.
    final seen = <String, int>{};
    final keys = [
      for (final track in tracks)
        '${track.item.id}#'
            '${seen.update(track.item.id, (n) => n + 1, ifAbsent: () => 0)}',
    ];

    return CustomScrollView(
      key: const PageStorageKey('player-queue'),
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 28),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    _ModeButton(
                      icon: CupertinoIcons.shuffle,
                      label: widget.shuffling ? 'Shuffle on' : 'Shuffle off',
                      selected: widget.shuffling,
                      onPressed: widget.onShuffle,
                    ),
                    const SizedBox(width: 12),
                    _ModeButton(
                      icon: widget.repeat == AudioServiceRepeatMode.one
                          ? CupertinoIcons.repeat_1
                          : CupertinoIcons.repeat,
                      label: switch (widget.repeat) {
                        AudioServiceRepeatMode.one => 'Repeat one',
                        AudioServiceRepeatMode.none => 'Repeat off',
                        _ => 'Repeat all',
                      },
                      selected: widget.repeat != AudioServiceRepeatMode.none,
                      onPressed: widget.onRepeat,
                    ),
                    const SizedBox(width: 12),
                    _ModeButton(
                      icon: CupertinoIcons.infinite,
                      label: widget.autoplay ? 'Autoplay on' : 'Autoplay off',
                      selected: widget.autoplay,
                      onPressed: widget.onAutoplay,
                    ),
                    if (widget.onAutoMix case final onAutoMix?) ...[
                      const SizedBox(width: 12),
                      _ModeButton(
                        icon: CupertinoIcons.arrow_merge,
                        label: widget.autoMix ? 'AutoMix on' : 'AutoMix off',
                        selected: widget.autoMix,
                        onPressed: onAutoMix,
                      ),
                    ],
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Continue playing',
                                style: type.titleLarge?.copyWith(
                                  color: Colors.white,
                                ),
                              ),
                              // A queue that repeats never comes to them.
                              if (widget.autoplay &&
                                  widget.repeat == AudioServiceRepeatMode.none)
                                Text(
                                  'Autoplay from your library',
                                  style: type.bodySmall?.copyWith(
                                    color: Colors.white.withValues(alpha: 0.7),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        if (widget.actions.isNotEmpty)
                          MornyeMenuReturn(
                            child: Builder(
                              builder: (button) => IconButton(
                                tooltip: 'Queue options',
                                color: Colors.white,
                                icon: const Icon(
                                  CupertinoIcons.ellipsis,
                                  size: 20,
                                ),
                                onPressed: () => _showActions(button),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (tracks.isEmpty)
          SliverPadding(
            padding: const EdgeInsets.all(28),
            sliver: SliverToBoxAdapter(
              child: Text(
                widget.empty,
                style: type.bodyMedium?.copyWith(
                  color: Colors.white.withValues(alpha: 0.7),
                ),
              ),
            ),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
            sliver: SliverReorderableList(
              itemCount: tracks.length,
              onReorderItem: _move,
              // The row being dragged lifts off the list.
              proxyDecorator: (child, _, animation) => AnimatedBuilder(
                animation: animation,
                builder: (context, child) => Transform.scale(
                  scale: 1 + 0.03 * Curves.easeOut.transform(animation.value),
                  child: child,
                ),
                child: Material(
                  color: Theme.of(context).colorScheme.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(12),
                  child: child,
                ),
              ),
              itemBuilder: (context, row) => widget.onRemoved == null
                  ? KeyedSubtree(
                      key: ValueKey(keys[row]),
                      child: _row(type, row, tracks[row]),
                    )
                  : _SwipeToRemove(
                      key: ValueKey(keys[row]),
                      onRemove: () => _remove(tracks[row]),
                      child: _row(type, row, tracks[row]),
                    ),
            ),
          ),
      ],
    );
  }

  Widget _row(TextTheme type, int row, UpcomingTrack track) => Material(
    type: MaterialType.transparency,
    child: ListTile(
      contentPadding: const EdgeInsetsDirectional.only(start: 12),
      minTileHeight: 55,
      minVerticalPadding: 6,
      leading: ClipPath(
        clipper: const ShapeBorderClipper(shape: MornyeSquircleBorder(6)),
        child: widget.cover(track.item, 40),
      ),
      title: Text(
        track.item.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: type.bodyLarge?.copyWith(color: Colors.white),
      ),
      subtitle: Text(
        track.item.artist ?? '',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: type.bodySmall?.copyWith(
          color: Colors.white.withValues(alpha: 0.7),
        ),
      ),
      trailing: widget.onMoved == null
          ? null
          : ReorderableDragStartListener(
              index: row,
              child: Semantics(
                label: 'Reorder ${track.item.title}',
                child: ColoredBox(
                  color: Colors.transparent,
                  child: SizedBox.square(
                    dimension: 44,
                    child: Icon(
                      CupertinoIcons.line_horizontal_3,
                      color: Colors.white.withValues(alpha: 0.38),
                    ),
                  ),
                ),
              ),
            ),
      onTap: () => widget.onSelected(track.index),
    ),
  );
}

class _ModeButton extends StatelessWidget {
  const _ModeButton({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Expanded(
    child: Semantics(
      selected: selected,
      child: Tooltip(
        message: label,
        child: FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: Colors.white.withValues(
              alpha: selected ? 0.3 : 0.12,
            ),
            foregroundColor: Colors.white,
            minimumSize: const Size(0, 44),
            padding: const EdgeInsets.symmetric(horizontal: 8),
            shape: const StadiumBorder(),
          ),
          onPressed: onPressed,
          child: Icon(icon, size: 24),
        ),
      ),
    ),
  );
}

/// A row that closes its gap before it leaves, so the ones below follow
/// instead of jumping. The queue loses the track, never the phone.
class _SwipeToRemove extends StatefulWidget {
  const _SwipeToRemove({
    super.key,
    required this.onRemove,
    required this.child,
  });

  final VoidCallback onRemove;
  final Widget child;

  @override
  State<_SwipeToRemove> createState() => _SwipeToRemoveState();
}

class _SwipeToRemoveState extends State<_SwipeToRemove>
    with SingleTickerProviderStateMixin {
  final _haptic = SwipeCommitHaptic();
  late final _collapse = AnimationController(
    vsync: this,
    duration: MornyeMotion.fast.duration,
  );

  @override
  void dispose() {
    _collapse.dispose();
    super.dispose();
  }

  // Always answers no: the row goes when the list is built without it.
  Future<bool> _remove() async {
    if (!MediaQuery.disableAnimationsOf(context)) {
      try {
        await _collapse.forward().orCancel;
      } on TickerCanceled {
        return false;
      }
    }
    if (mounted) widget.onRemove();
    return false;
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _collapse,
    builder: (context, child) => ClipRect(
      clipBehavior: _collapse.isDismissed ? Clip.none : Clip.hardEdge,
      child: Align(
        heightFactor: (1 - MornyeMotion.fast.curve.transform(_collapse.value))
            .clamp(0.0, 1.0),
        widthFactor: 1,
        child: child,
      ),
    ),
    child: Dismissible(
      key: const ValueKey('remove'),
      direction: DismissDirection.endToStart,
      dismissThresholds: const {DismissDirection.endToStart: 0.5},
      onUpdate: (details) => _haptic.update(details.reached),
      confirmDismiss: (_) => _remove(),
      background: Container(
        alignment: AlignmentDirectional.centerEnd,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        decoration: BoxDecoration(
          color: CupertinoColors.systemRed.darkColor,
          borderRadius: BorderRadius.circular(12),
        ),
        child: const Icon(CupertinoIcons.delete, color: Colors.white),
      ),
      child: widget.child,
    ),
  );
}
