import 'package:flutter/cupertino.dart'
    show CupertinoActivityIndicator, CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/tr.dart';
import '../../core/widgets/artwork.dart';
import '../../core/widgets/empty_state.dart';
import '../../data/models/track.dart';
import '../../third_party/mornye/material/look_icon.dart';
import '../../third_party/mornye/settings_rows.dart';
import '../home/home_shelves.dart';
import '../settings/settings_page_frame.dart';
import 'extension_controller.dart';
import 'extension_models.dart';

/// Displays active, failed, and completed extension downloads in a single
/// Mornye-style queue & history page.
class ExtensionDownloadsScreen extends ConsumerWidget {
  const ExtensionDownloadsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final queue = ref.watch(
      extensionControllerProvider.select((state) => state.downloadQueue),
    );
    final library = ref.watch(allTracksProvider).value ?? const <Track>[];
    final sections = [
      (tr('In progress'), queue.where((item) => item.isActive)),
      (
        tr('Failed'),
        queue.where((item) => item.status == ExtensionDownloadStatus.failed),
      ),
      (
        tr('Completed'),
        queue.where((item) => item.status == ExtensionDownloadStatus.completed),
      ),
    ];

    return SettingsPageFrame(
      title: tr('Download queue'),
      actions: [
        if (queue.any((item) => !item.isActive))
          HomeRoundButton(
            CupertinoIcons.trash,
            label: tr('Clear finished'),
            onTap: ref
                .read(extensionControllerProvider.notifier)
                .clearFinishedDownloads,
            blurBackdrop: true,
          ),
      ],
      slivers: [
        if (queue.isEmpty)
          SliverFillRemaining(
            hasScrollBody: false,
            child: EmptyState(
              icon: CupertinoIcons.arrow_down_circle,
              title: tr('No downloads in queue'),
              message: tr(
                'Songs and albums you download from extensions appear here.',
              ),
            ),
          ),
      ],
      children: [
        for (final (title, items) in sections)
          if (items.isNotEmpty) ...[
            SettingsSectionHeader('$title (${items.length})'),
            SettingsGroup(
              dividerIndent: 16 + 46 + 12,
              children: [
                for (final item in items)
                  _QueueRow(
                    key: ValueKey(item.uniqueKey),
                    item: item,
                    library: library,
                  ),
              ],
            ),
          ],
      ],
    );
  }
}

class _QueueRow extends ConsumerWidget {
  const _QueueRow({super.key, required this.item, required this.library});

  final ExtensionDownloadItem item;
  final List<Track> library;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final track = item.track;
    final controller = ref.read(extensionControllerProvider.notifier);
    final failed = item.status == ExtensionDownloadStatus.failed;
    final local = library
        .where(
          (t) =>
              t.uri == item.filePath ||
              (t.title.toLowerCase() == track.title.toLowerCase() &&
                  (t.artist ?? '').toLowerCase() == track.artist.toLowerCase()),
        )
        .firstOrNull;
    final play =
        item.status == ExtensionDownloadStatus.completed && local != null
        ? () => ref.read(audioHandlerProvider).playTracks([local])
        : null;

    return InkWell(
      onTap: play,
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 10, 6, 10),
        child: Row(
          children: [
            Artwork(
              path:
                  local?.artPath ??
                  (track.coverUrl.isNotEmpty ? track.coverUrl : null),
              size: 46,
              radius: 10,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    track.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    [
                      if (track.artist.isNotEmpty) track.artist,
                      if (track.providerName.isNotEmpty) track.providerName,
                      switch (item.status) {
                        ExtensionDownloadStatus.queued => tr('Queued'),
                        ExtensionDownloadStatus.downloading => tr(
                          'Downloading…',
                        ),
                        ExtensionDownloadStatus.completed => tr(
                          'Saved to library',
                        ),
                        ExtensionDownloadStatus.failed =>
                          item.errorMessage ?? tr('Failed'),
                      },
                    ].join(' · '),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: failed ? colors.error : colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            if (item.isActive)
              const Padding(
                padding: EdgeInsets.all(14),
                child: CupertinoActivityIndicator(),
              )
            else if (failed) ...[
              IconButton(
                tooltip: tr('Retry {track}', {'track': track.title}),
                onPressed: () async {
                  try {
                    await controller.downloadTrack(track);
                  } on Object {
                    // Error state is recorded in downloadQueue.
                  }
                },
                icon: const LookIcon(CupertinoIcons.refresh, size: 22),
              ),
              IconButton(
                tooltip: tr('Remove from queue'),
                onPressed: () => controller.removeDownloadItem(item.uniqueKey),
                icon: const LookIcon(CupertinoIcons.xmark, size: 20),
              ),
            ] else
              IconButton(
                tooltip: play == null
                    ? tr('Downloaded')
                    : tr('Play {track}', {'track': track.title}),
                onPressed: play,
                icon: LookIcon(
                  play == null
                      ? CupertinoIcons.check_mark
                      : CupertinoIcons.play_circle_fill,
                  color: play == null ? null : colors.primary,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
