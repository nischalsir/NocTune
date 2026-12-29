import 'package:flutter/cupertino.dart'
    show CupertinoActivityIndicator, CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/audio_format.dart';
import '../../core/widgets/empty_state.dart';
import '../../core/widgets/pill_button.dart';
import '../../data/models/track.dart';
import '../../third_party/mornye/settings_rows.dart';
import '../settings/settings_page_frame.dart';
import 'delete_track.dart';

/// Lists tracks that appear to be stored more than once, each copy with a
/// button to delete it from the device.
class DuplicatesScreen extends ConsumerWidget {
  const DuplicatesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final found = ref.watch(duplicatesProvider);
    return SettingsPageFrame(
      title: 'Duplicates',
      slivers: [
        if (found.value case final sets?)
          SliverList.builder(
            itemCount: sets.length,
            itemBuilder: (context, index) => _Copies(sets[index]),
          ),
      ],
      children: found.when(
        loading: () => const [
          Padding(
            padding: EdgeInsets.symmetric(vertical: 96),
            child: Center(child: CupertinoActivityIndicator()),
          ),
        ],
        error: (error, _) => [
          EmptyState(
            icon: Icons.error_outline_rounded,
            title: "Couldn't check for duplicates",
            message: '$error',
            action: PillButton(
              label: 'Try again',
              onTap: () => ref.invalidate(duplicatesProvider),
            ),
          ),
        ],
        data: (sets) => sets.isEmpty
            ? const [
                EmptyState(
                  icon: Icons.done_all_rounded,
                  title: 'No duplicates found',
                  message: 'No two tracks share a title, artist and length.',
                ),
              ]
            : const [
                SettingsInfoCard(
                  message:
                      'These tracks share a title, artist and length. Delete '
                      "the copies you don't want; NocTune asks before it "
                      'removes a file.',
                ),
              ],
      ),
    );
  }
}

/// One song and the files it is stored in.
class _Copies extends ConsumerWidget {
  const _Copies(this.copies);

  final List<Track> copies;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SettingsSectionHeader(
        '${copies.first.title} · ${copies.first.displayArtist}',
      ),
      SettingsGroup(
        children: [
          for (final track in copies)
            SettingsItem(
              title: qualityLabel(track),
              subtitle: track.uri,
              trailing: IconButton(
                tooltip: 'Delete this copy',
                icon: Icon(
                  CupertinoIcons.trash,
                  size: 20,
                  color: Theme.of(context).colorScheme.error,
                ),
                onPressed: () => deleteTrack(context, ref, track),
              ),
            ),
        ],
      ),
    ],
  );
}
