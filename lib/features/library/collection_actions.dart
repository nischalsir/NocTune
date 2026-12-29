import 'dart:math' as math;

import 'package:audio_service/audio_service.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/widgets/artwork.dart';
import '../../core/widgets/noc_dialog.dart';
import '../../core/widgets/pill_button.dart';
import '../../data/models/playlist.dart';
import '../../data/models/track.dart';
import '../../data/repositories/library_repository.dart';
import '../../third_party/mornye/context_menu.dart';
import '../../third_party/mornye/home_layout.dart';
import '../../third_party/mornye/smart_playlist.dart';
import '../home/home_pins.dart';
import '../playback/playback_mapping.dart';
import '../settings/settings_controller.dart';
import 'covers.dart';
import 'playlist_dialogs.dart';
import 'share.dart';
import 'smart_playlist_editor.dart';
import 'smart_playlists.dart';
import 'track_picker.dart';

void _say(BuildContext context, String message) => ScaffoldMessenger.of(context)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(message)));

/// `1 song`, `12 songs`.
String songCount(int count) => '$count ${count == 1 ? 'song' : 'songs'}';

/// Plays [tracks] from the first of them, or shuffled from any of them.
Future<void> playCollection(
  WidgetRef ref,
  List<Track> tracks, {
  bool shuffled = false,
}) async {
  if (tracks.isEmpty) return;
  final handler = ref.read(audioHandlerProvider);
  await handler.playTracks(
    tracks,
    initialIndex: shuffled ? math.Random().nextInt(tracks.length) : 0,
  );
  await handler.setShuffleMode(
    shuffled ? AudioServiceShuffleMode.all : AudioServiceShuffleMode.none,
  );
}

Future<void> playCollectionNext(
  BuildContext context,
  WidgetRef ref,
  List<Track> tracks,
) async {
  if (tracks.isEmpty) return;
  _say(context, 'Playing next: ${songCount(tracks.length)}');
  await ref.read(audioHandlerProvider).playAllNext(tracks);
}

Future<void> queueCollection(
  BuildContext context,
  WidgetRef ref,
  List<Track> tracks,
) async {
  if (tracks.isEmpty) return;
  final handler = ref.read(audioHandlerProvider);
  _say(context, 'Added to queue: ${songCount(tracks.length)}');
  for (final track in tracks) {
    await handler.addQueueItem(mediaItemFromTrack(track));
  }
}

/// One row of a library menu.
typedef LibraryAction = ({
  IconData icon,
  String label,
  String? detail,
  bool destructive,
  VoidCallback run,
});

LibraryAction libraryAction(
  IconData icon,
  String label,
  VoidCallback run, {
  String? detail,
  bool destructive = false,
}) => (
  icon: icon,
  label: label,
  detail: detail,
  destructive: destructive,
  run: run,
);

/// What a held row or cover lifts into while its menu is open.
typedef MenuCard = ({
  String? artPath,
  String title,
  String? subtitle,
  String? caption,
});

/// Opens a glass menu of [groups] from [context]: out of the button it
/// belongs to, or under a lifted [card] for something held.
Future<void> showLibraryMenu(
  BuildContext context, {
  MenuCard? card,
  required List<List<LibraryAction>> groups,
}) async {
  final run = await showMornyeContextMenu<VoidCallback>(
    context: context,
    preview: card == null
        ? null
        : MornyeMenuPreview(
            cover: Artwork(
              path: card.artPath,
              size: MornyeMenuPreview.coverSize,
              radius: 0,
            ),
            title: card.title,
            subtitle: card.subtitle,
            caption: card.caption,
          ),
    builder: (menu) => MornyeContextMenu(
      dense: true,
      groups: [
        for (final group in groups)
          if (group.isNotEmpty)
            [
              for (final action in group)
                MornyeMenuAction(
                  icon: action.icon,
                  label: action.label,
                  subtitle: action.detail,
                  destructive: action.destructive,
                  onPressed: () => Navigator.of(menu).pop(action.run),
                ),
            ],
      ],
    ),
  );
  if (context.mounted) run?.call();
}

/// Pins [pin] to Home, or takes it off once it is there.
LibraryAction homePinAction(BuildContext context, WidgetRef ref, HomePin pin) {
  final pins = ref.read(homePinsProvider.notifier);
  if (ref.read(homePinsProvider).contains(pin)) {
    return libraryAction(
      CupertinoIcons.pin_slash,
      'Unpin from Home',
      () => pins.remove(pin),
    );
  }
  return libraryAction(CupertinoIcons.pin, 'Pin to Home', () {
    if (!pins.add(pin)) {
      _say(
        context,
        'Home holds up to ${HomePins.limit} pins. Unpin one first.',
      );
    } else if (!ref.read(settingsProvider).homeLayout.shows(HomePart.pins)) {
      _say(context, 'Pinned, but the Pinned section is turned off on Home.');
    } else {
      _say(context, 'Pinned to Home: ${pin.title}');
    }
  });
}

/// What can be done with a whole collection from where it is listed.
/// [tracks] reads its songs.
List<List<LibraryAction>> collectionActions(
  BuildContext context,
  WidgetRef ref, {
  required Future<List<Track>> Function() tracks,
}) {
  LibraryAction reading(
    IconData icon,
    String label,
    void Function(List<Track> tracks) run,
  ) => libraryAction(icon, label, () async {
    final read = await tracks();
    if (context.mounted) run(read);
  });
  return [
    [
      reading(
        CupertinoIcons.play_fill,
        'Play',
        (tracks) => playCollection(ref, tracks),
      ),
      reading(
        CupertinoIcons.shuffle,
        'Shuffle',
        (tracks) => playCollection(ref, tracks, shuffled: true),
      ),
    ],
    [
      reading(
        CupertinoIcons.text_insert,
        'Play next',
        (tracks) => playCollectionNext(context, ref, tracks),
      ),
      reading(
        CupertinoIcons.text_append,
        'Add to queue',
        (tracks) => queueCollection(context, ref, tracks),
      ),
      reading(
        CupertinoIcons.text_badge_plus,
        'Add to playlist…',
        (tracks) => showAddTracksToPlaylist(context, ref, tracks),
      ),
    ],
  ];
}

/// The menu of an album, artist, genre or folder held in a list.
Future<void> showGroupMenu(
  BuildContext context,
  WidgetRef ref, {
  required TrackGroup group,
  required TrackGroupSummary summary,
  required String title,
  required VoidCallback onOpen,
}) => showLibraryMenu(
  context,
  card: (
    artPath: summary.artPath,
    title: title,
    subtitle: group == TrackGroup.album ? summary.artist : null,
    caption: songCount(summary.trackCount),
  ),
  groups: [
    [
      libraryAction(CupertinoIcons.arrow_up_right_square, 'Open', onOpen),
      homePinAction(
        context,
        ref,
        HomePin.group(
          group,
          summary.name,
          title: title,
          artPath: summary.artPath,
        ),
      ),
    ],
    ...collectionActions(
      context,
      ref,
      tracks: () =>
          ref.read(libraryRepositoryProvider).groupTracks(group, summary.name),
    ),
    [
      if (summary.artist case final artist? when group == TrackGroup.album)
        libraryAction(
          CupertinoIcons.music_mic,
          'Go to artist',
          () => ref.read(openGroupProvider.notifier).open((
            group: TrackGroup.artist,
            name: artist,
            artPath: null,
          )),
          detail: artist,
        ),
    ],
  ],
);

/// Asks for songs from the library and adds them to [playlist].
Future<void> addSongsTo(
  BuildContext context,
  WidgetRef ref,
  Playlist playlist,
) async {
  final repository = ref.read(libraryRepositoryProvider);
  final held = await repository.playlistTracks(playlist.id);
  if (!context.mounted) return;
  final chosen = await showTrackPicker(
    context,
    alreadyIn: {for (final track in held) track.id},
  );
  if (chosen != null) {
    await repository.addTracksToPlaylist(playlist.id, chosen);
  }
}

/// What changes [playlist] itself. [onDeleted] follows once it is gone.
List<List<LibraryAction>> playlistActions(
  BuildContext context,
  WidgetRef ref,
  Playlist playlist, {
  VoidCallback? onDeleted,
}) {
  final repository = ref.read(libraryRepositoryProvider);
  final covers = ref.read(coverStoreProvider);

  Future<void> setCover(String? path) async {
    await repository.setPlaylistCover(playlist.id, path);
    await covers.discard(playlist.coverPath);
  }

  return [
    [
      homePinAction(context, ref, HomePin.playlist(playlist.id, playlist.name)),
      if (playlist.trackCount > 0)
        libraryAction(CupertinoIcons.share, 'Share as text', () async {
          final tracks = await repository.playlistTracks(playlist.id);
          if (!context.mounted) return;
          await sharePlaylist(context, name: playlist.name, tracks: tracks);
        }),
    ],
    [
      libraryAction(CupertinoIcons.pencil, 'Rename', () async {
        final name = await askPlaylistName(context, initialName: playlist.name);
        if (name != null) await repository.renamePlaylist(playlist.id, name);
      }),
      libraryAction(CupertinoIcons.photo, 'Change cover', () async {
        final picked = await covers.pick();
        if (picked != null) await setCover(picked);
      }),
      if (playlist.coverPath != null)
        libraryAction(
          CupertinoIcons.clear_circled,
          'Remove cover',
          () => setCover(null),
        ),
    ],
    [
      libraryAction(
        CupertinoIcons.delete,
        'Delete playlist',
        destructive: true,
        () async {
          if (!await confirmPlaylistDeletion(context, [playlist.name])) return;
          await repository.deletePlaylist(playlist.id);
          await covers.discard(playlist.coverPath);
          onDeleted?.call();
        },
      ),
    ],
  ];
}

/// What can be done with a smart playlist itself.
List<List<LibraryAction>> smartPlaylistActions(
  BuildContext context,
  WidgetRef ref,
  SmartPlaylist playlist, {
  VoidCallback? onDeleted,
}) => [
  [
    homePinAction(context, ref, HomePin.smart(playlist.id, playlist.name)),
    libraryAction(
      CupertinoIcons.slider_horizontal_3,
      'Edit rules',
      () => openSmartPlaylistEditor(context, playlist: playlist),
    ),
  ],
  [
    libraryAction(
      CupertinoIcons.delete,
      'Delete playlist',
      destructive: true,
      () async {
        final playlists = ref.read(smartPlaylistsProvider.notifier);
        if (!await confirmPlaylistDeletion(context, [playlist.name])) return;
        playlists.delete(playlist.id);
        onDeleted?.call();
      },
    ),
  ],
];

/// Asks before the playlists called [names] are deleted.
Future<bool> confirmPlaylistDeletion(
  BuildContext context,
  List<String> names,
) async {
  final one = names.length == 1;
  final confirmed = await showNocDialog<bool>(
    context,
    builder: (context) => NocDialogCard(
      title: one
          ? 'Delete "${names.single}"?'
          : 'Delete ${names.length} playlists?',
      actions: [
        PillButton(
          label: 'Delete',
          destructive: true,
          onTap: () => Navigator.of(context).pop(true),
        ),
        PillButton(
          label: 'Cancel',
          onTap: () => Navigator.of(context).pop(false),
        ),
      ],
      children: [
        Text(
          one
              ? 'The playlist will be deleted. The songs stay in your library.'
              : 'The playlists will be deleted. The songs stay in your '
                    'library.',
        ),
      ],
    ),
  );
  return confirmed ?? false;
}
