// From Mornye (lib/widgets/queue_menu.dart), https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune:
// the Material phone's button alone, on NocTune's menu, without the queue
// played before.

import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/tr.dart';
import '../../third_party/mornye/context_menu.dart';
import '../../third_party/mornye/material/app_icon_button.dart';
import '../../third_party/mornye/material/material_layer.dart';
import '../library/playlist_dialogs.dart';
import 'playback_mapping.dart';
import 'playback_options.dart';
import 'player_host.dart';

/// Saves the queue, in the order it plays, as a new playlist.
Future<void> saveQueueAsPlaylist(BuildContext context, WidgetRef ref) async {
  final repository = ref.read(libraryRepositoryProvider);
  // Only the library's own tracks can be in a playlist.
  final saved = _savable(ref.read(playQueueProvider));
  final name = await askPlaylistName(context);
  if (name == null) return;
  await repository.addTracksToPlaylist(
    await repository.createPlaylist(name),
    saved,
  );
  if (context.mounted) {
    showPlayerMessage(context, tr('Saved to {name}', {'name': name}));
  }
}

List<int> _savable(List<MediaItem> queue) => [
  for (final item in queue)
    if (item.extras?[kTrackIdExtra] case final int id when id != 0) id,
];

/// Plays the whole library in a random order, and says why when it cannot.
Future<void> shuffleLibraryQueue(BuildContext context, WidgetRef ref) async {
  final stats = await ref.read(libraryStatsProvider.future);
  if (stats.trackCount == 0) {
    if (context.mounted) {
      showPlayerMessage(context, tr('Your library is empty'));
    }
    return;
  }
  await ref.read(audioHandlerProvider).shuffleLibrary?.call();
}

/// What the More button offers for the whole queue.
class QueueMenuButton extends ConsumerWidget {
  const QueueMenuButton({
    super.key = const ValueKey('queue-more'),
    required this.color,
  });

  final Color color;

  @override
  Widget build(BuildContext context, WidgetRef ref) => AppIconButton(
    tooltip: MaterialLocalizations.of(context).moreButtonTooltip,
    icon: AppIcon(Icons.more_vert, color: color),
    onPressed: () => unawaited(_show(context, ref)),
  );

  Future<void> _show(BuildContext context, WidgetRef ref) async {
    final queue = ref.read(playQueueProvider);
    final after = queue.length - ref.read(currentQueueIndexProvider) - 1;
    final controller = ref.read(musicPlayerControllerProvider);
    final options = ref.read(playbackOptionsProvider);
    final action = await showMornyeContextMenu<VoidCallback>(
      context: context,
      builder: (menu) {
        MornyeMenuAction action(
          IconData icon,
          String label,
          VoidCallback run, {
          String? subtitle,
          bool destructive = false,
        }) => MornyeMenuAction(
          icon: icon,
          label: label,
          subtitle: subtitle,
          destructive: destructive,
          onPressed: () => Navigator.of(menu).pop(run),
        );
        String state(bool on) => on ? tr('On') : tr('Off');
        return MornyeContextMenu(
          dense: true,
          groups: [
            [
              if (_savable(queue).isNotEmpty)
                action(
                  CupertinoIcons.text_badge_plus,
                  tr('Save as playlist…'),
                  () => unawaited(saveQueueAsPlaylist(context, ref)),
                ),
              if (after > 0 && !options.queueLocked)
                action(
                  CupertinoIcons.text_badge_minus,
                  tr('Clear what comes next'),
                  controller.clearUpNext,
                  destructive: true,
                ),
            ],
            [
              action(
                options.queueLocked
                    ? CupertinoIcons.lock
                    : CupertinoIcons.lock_open,
                tr('Lock queue'),
                () => controller.setQueueLocked(!options.queueLocked),
                subtitle: state(options.queueLocked),
              ),
              action(
                CupertinoIcons.shuffle,
                tr('Shuffle library'),
                () => unawaited(shuffleLibraryQueue(context, ref)),
              ),
            ],
          ],
        );
      },
    );
    if (context.mounted) action?.call();
  }
}
