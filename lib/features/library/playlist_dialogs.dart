import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/tr.dart';
import '../../core/widgets/artwork.dart';
import '../../core/widgets/noc_dialog.dart';
import '../../core/widgets/pill_button.dart';
import '../../data/models/playlist.dart';
import '../../data/models/track.dart';
import '../../third_party/mornye/glass_sheet.dart';
import 'collection_actions.dart';
import 'library_tiles.dart';
import 'library_view.dart';

/// Asks for a playlist name. Returns null if the user cancels or leaves it
/// blank. [initialName] is set when renaming, or, with [creating], to
/// suggest a name for a new one.
Future<String?> askPlaylistName(
  BuildContext context, {
  String? initialName,
  bool creating = false,
}) {
  final renaming = initialName != null && !creating;
  final controller = TextEditingController(text: initialName);
  void submit(BuildContext context) {
    final name = controller.text.trim();
    Navigator.of(context).pop(name.isEmpty ? null : name);
  }

  return showNocDialog<String>(
    context,
    builder: (context) => NocDialogCard(
      title: renaming ? tr('Rename playlist') : tr('New playlist'),
      actions: [
        PillButton(
          label: renaming ? tr('Rename') : tr('Create'),
          filled: true,
          onTap: () => submit(context),
        ),
        PillButton(label: tr('Cancel'), onTap: () => Navigator.of(context).pop()),
      ],
      children: [
        TextField(
          controller: controller,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(labelText: tr('Name')),
          onSubmitted: (_) => submit(context),
        ),
      ],
    ),
  );
}

/// Lets the user add [track] to an existing playlist or a new one.
Future<void> showAddToPlaylist(
  BuildContext context,
  WidgetRef ref,
  Track track,
) => showAddTracksToPlaylist(context, ref, [track]);

/// [showAddToPlaylist] for several tracks at once.
Future<void> showAddTracksToPlaylist(
  BuildContext context,
  WidgetRef ref,
  List<Track> tracks,
) async {
  if (tracks.isEmpty) return;
  final repository = ref.read(libraryRepositoryProvider);
  final messenger = ScaffoldMessenger.of(context);
  final theme = Theme.of(context);
  // A playlist, or a name for a new one.
  final chosen = await showMornyeGlassSheet<Object>(
    context,
    builder: (_) => Theme(data: theme, child: _PlaylistPicker(tracks: tracks)),
  );
  final (int id, String name) = switch (chosen) {
    final Playlist playlist => (playlist.id, playlist.name),
    final String name => (await repository.createPlaylist(name), name),
    _ => (-1, ''),
  };
  if (id < 0) return;
  await repository.addTracksToPlaylist(id, [
    for (final track in tracks) track.id,
  ]);
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(tr('Added to {name}', {'name': name}))));
}

/// The playlists with their covers, under a way to start a new one.
class _PlaylistPicker extends ConsumerWidget {
  const _PlaylistPicker({required this.tracks});

  final List<Track> tracks;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playlists = ref.watch(sortedPlaylistsProvider).value ?? const [];
    final colors = Theme.of(context).colorScheme;
    return MornyeSheetFrame(
      title: tr('Add to playlist'),
      subtitle: tracks.length == 1
          ? tracks.single.title
          : songCount(tracks.length),
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.only(bottom: 16),
        children: [
          CollectionRow(
            cover: CollectionIcon(CupertinoIcons.add, color: colors.primary),
            title: tr('New playlist'),
            chevron: false,
            onTap: () async {
              final name = await askPlaylistName(context);
              if (name != null && context.mounted) {
                Navigator.of(context).pop(name);
              }
            },
          ),
          for (final playlist in playlists)
            CollectionRow(
              cover: playlist.cover == null
                  ? const CollectionIcon(CupertinoIcons.music_note_list)
                  : Artwork(path: playlist.cover, size: 56, radius: 8),
              title: playlist.name,
              subtitle: songCount(playlist.trackCount),
              chevron: false,
              onTap: () => Navigator.of(context).pop(playlist),
            ),
        ],
      ),
    );
  }
}
