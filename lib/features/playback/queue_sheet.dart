// From Mornye (lib/widgets/player_queue_sheet.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune:
// the phone's sheet alone, on NocTune's queue.

import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/tr.dart';
import '../../core/widgets/artwork.dart';
import '../../third_party/mornye/material/connected_rows.dart';
import '../../third_party/mornye/material/expressive_button.dart';
import '../../third_party/mornye/material/look_icon.dart';
import '../../third_party/mornye/material/material_popups.dart';
import '../../third_party/mornye/material/page_state.dart';
import '../../third_party/mornye/now_playing_indicator.dart';
import 'playback_mapping.dart';
import 'playback_options.dart';
import 'player_host.dart';
import 'queue_menu.dart';

/// The queue as a sheet, where the player has no room to fold into it: a
/// phone on its side or a very short window.
Future<void> showPlayerQueueSheet(BuildContext context) {
  final theme = Theme.of(context);
  return showMaterialSheet<void>(
    context,
    backgroundColor: theme.colorScheme.surfaceContainerHigh,
    builder: (context) => Theme(
      data: theme,
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.6,
        maxChildSize: 0.9,
        // The sheet's own messenger, so a confirmation shows over the sheet
        // instead of behind it.
        builder: (context, scroll) => ScaffoldMessenger(
          child: Scaffold(
            backgroundColor: Colors.transparent,
            body: _QueueSheet(scroll),
          ),
        ),
      ),
    ),
  );
}

class _QueueSheet extends ConsumerWidget {
  const _QueueSheet(this.scroll);

  final ScrollController scroll;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final queue = ref.watch(playQueueProvider);
    final current = ref.watch(currentQueueIndexProvider);
    final locked = ref.watch(
      playbackOptionsProvider.select((options) => options.queueLocked),
    );
    final controller = ref.read(musicPlayerControllerProvider);
    return Column(
      children: [
        const MaterialSheetHandle(),
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(24, 4, 12, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  tr('Queue'),
                  style: theme.textTheme.titleLarge?.copyWith(
                    color: colors.onSurface,
                  ),
                ),
              ),
              QueueMenuButton(color: colors.onSurface),
            ],
          ),
        ),
        Expanded(
          child: queue.isEmpty
              ? PageState(
                  icon: Icons.queue_music,
                  title: tr('The queue is empty.'),
                  action: ExpressiveButton(
                    tonal: true,
                    onPressed: () => shuffleLibraryQueue(context, ref),
                    icon: const LookIcon(Icons.shuffle, size: 18),
                    child: Text(tr('Shuffle library')),
                  ),
                )
              : ReorderableListView.builder(
                  scrollController: scroll,
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                  itemCount: queue.length,
                  buildDefaultDragHandles: !locked,
                  onReorderItem: controller.moveQueueItem,
                  itemBuilder: (context, at) => Padding(
                    // By identity: a song queued twice has two rows.
                    key: ObjectKey(queue[at]),
                    padding: const EdgeInsets.only(bottom: 2),
                    child: _row(
                      context,
                      queue[at],
                      playing: at == current,
                      locked: locked,
                      radius: connectedRowRadius(
                        context,
                        first: at == 0,
                        last: at == queue.length - 1,
                      ),
                      onTap: () => controller.skipToQueueItem(at),
                      onRemoved: () {
                        final putBack = controller.takeQueuedItem(queue[at]);
                        if (putBack == null) return;
                        ScaffoldMessenger.of(context)
                          ..hideCurrentSnackBar()
                          ..showSnackBar(
                            SnackBar(
                              content: Text(tr('Removed from the queue')),
                              action: SnackBarAction(
                                label: tr('Undo'),
                                onPressed: putBack,
                              ),
                            ),
                          );
                      },
                    ),
                  ),
                ),
        ),
      ],
    );
  }

  Widget _row(
    BuildContext context,
    MediaItem item, {
    required bool playing,
    required bool locked,
    required BorderRadius radius,
    required VoidCallback onTap,
    required VoidCallback onRemoved,
  }) {
    final colors = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final ink = playing ? colors.onPrimaryContainer : null;
    final row = Material(
      color: playing ? colors.primaryContainer : colors.surfaceContainerLow,
      borderRadius: radius,
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        selected: playing,
        contentPadding: const EdgeInsetsDirectional.only(start: 16, end: 12),
        leading: ClipRRect(
          borderRadius: BorderRadius.circular(playing ? 22 : 8),
          child: SizedBox.square(
            dimension: 44,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Artwork(
                  path: artUriToPathOrUrl(item.artUri),
                  size: 44,
                  radius: 0,
                ),
                if (playing)
                  ColoredBox(
                    color: Colors.black.withValues(alpha: 0.45),
                    child: Center(
                      child: Consumer(
                        builder: (context, ref, _) => NowPlayingIndicator(
                          color: Colors.white,
                          playing: ref.watch(playbackPlayingProvider),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        title: Text(
          item.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: text.bodyLarge?.copyWith(
            fontWeight: playing ? FontWeight.w700 : FontWeight.w500,
            color: ink ?? colors.onSurface,
          ),
        ),
        subtitle: Text(
          item.artist ?? tr('Unknown artist'),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: text.bodySmall?.copyWith(
            color: ink ?? colors.onSurfaceVariant,
          ),
        ),
        trailing: locked
            ? null
            : LookIcon(
                Icons.drag_handle,
                size: 20,
                color: ink ?? colors.onSurfaceVariant,
              ),
        onTap: onTap,
      ),
    );
    return locked || playing
        ? row
        : Dismissible(
            key: ObjectKey(item),
            onDismissed: (_) => onRemoved(),
            background: DecoratedBox(
              decoration: BoxDecoration(
                color: colors.errorContainer,
                borderRadius: radius,
              ),
              child: Center(
                child: LookIcon(
                  Icons.delete_outline,
                  color: colors.onErrorContainer,
                ),
              ),
            ),
            child: row,
          );
  }
}
