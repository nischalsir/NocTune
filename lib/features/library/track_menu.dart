import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/audio_format.dart';
import '../../core/format.dart';
import '../../core/widgets/noc_dialog.dart';
import '../../core/widgets/pill_button.dart';
import '../../data/models/track.dart';
import '../../data/repositories/library_repository.dart';
import '../playback/analysis/audio_analysis.dart';
import '../playback/playback_mapping.dart';
import '../playback/playing_track_menu.dart' show openGroupOf;
import 'collection_actions.dart';
import 'delete_track.dart';
import 'playlist_dialogs.dart';
import 'share.dart';
import 'song_files.dart';
import 'song_info_sheet.dart';
import 'song_tools.dart';

/// Opens the actions for one track: under a card lifted from the row or
/// cover [context] belongs to, or, with [button], out of that button. Pass
/// [playlistId] when the track is shown inside a playlist, to offer removing
/// it from that playlist, and [onSelect] where several can be picked.
Future<void> showTrackMenu(
  BuildContext context,
  WidgetRef ref,
  Track track, {
  int? playlistId,
  bool button = false,
  VoidCallback? onSelect,
}) {
  final handler = ref.read(audioHandlerProvider);
  final repository = ref.read(libraryRepositoryProvider);
  final openAlbum = openGroupOf(ref, track, TrackGroup.album);
  final openArtist = openGroupOf(ref, track, TrackGroup.artist);

  void confirm(String message) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));

  return showLibraryMenu(
    context,
    card: button
        ? null
        : (
            artPath: track.artPath,
            title: track.title,
            subtitle: track.displayArtist,
            caption: track.album,
          ),
    groups: [
      [
        libraryAction(CupertinoIcons.text_insert, 'Play next', () {
          handler.playNext(track);
          confirm('Playing next: ${track.title}');
        }),
        libraryAction(CupertinoIcons.text_append, 'Add to queue', () {
          handler.addQueueItem(mediaItemFromTrack(track));
          confirm('Added to queue: ${track.title}');
        }),
      ],
      [
        libraryAction(
          track.isFavorite ? CupertinoIcons.heart_slash : CupertinoIcons.heart,
          track.isFavorite ? 'Remove from favourites' : 'Add to favourites',
          () => repository.setFavorite(track.id, favorite: !track.isFavorite),
        ),
        libraryAction(
          CupertinoIcons.text_badge_plus,
          'Add to playlist…',
          () => showAddToPlaylist(context, ref, track),
        ),
        if (playlistId != null)
          libraryAction(
            CupertinoIcons.minus_circle,
            'Remove from this playlist',
            () => repository.removeFromPlaylist(playlistId, track.id),
          ),
        if (onSelect != null)
          libraryAction(CupertinoIcons.checkmark_circle, 'Select', onSelect),
      ],
      [
        if (openAlbum != null)
          libraryAction(
            CupertinoIcons.square_stack,
            'Go to album',
            openAlbum,
            detail: track.album,
          ),
        if (openArtist != null)
          libraryAction(
            CupertinoIcons.music_mic,
            'Go to artist',
            openArtist,
            detail: track.artist,
          ),
        libraryAction(
          CupertinoIcons.share,
          'Share…',
          () => shareTrack(context, track),
        ),
        libraryAction(
          CupertinoIcons.info,
          'Details',
          () => showTrackDetails(context, track),
        ),
        if (SongFiles.canChange(track))
          libraryAction(
            CupertinoIcons.pencil,
            'Edit song info…',
            () => editSongInfo(context, ref, track),
          ),
        if (AudioAnalysisService.supports(track))
          libraryAction(
            CupertinoIcons.wrench,
            'File tools…',
            () => showSongTools(context, ref, [track]),
          ),
      ],
      [
        libraryAction(
          CupertinoIcons.delete,
          'Delete from device',
          () => deleteTrack(context, ref, track),
          destructive: true,
        ),
      ],
    ],
  );
}

/// Shows what is known about a track's file: its format, size and where it
/// is stored.
void showTrackDetails(BuildContext context, Track track) {
  final megabytes = (track.sizeBytes / (1024 * 1024)).toStringAsFixed(1);
  final rows = <(String, String)>[
    ('Title', track.title),
    ('Artist', track.displayArtist),
    ('Album', track.displayAlbum),
    if (track.genre case final genre?) ('Genre', genre),
    if (track.year case final year?) ('Year', '$year'),
    ('Length', formatDuration(track.duration)),
    ('Audio', qualityLabel(track)),
    ('Size', '$megabytes MB'),
    ('Played', '${track.playCount} times'),
    ('File', track.fileName),
    ('Folder', track.folder),
  ];
  showNocDialog<void>(
    context,
    builder: (context) => NocDialogCard(
      title: 'Track details',
      actions: [
        PillButton(label: 'Close', onTap: () => Navigator.of(context).pop()),
      ],
      children: [
        for (final (label, value) in rows)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label.toUpperCase(),
                  style: Theme.of(context).textTheme.labelSmall,
                ),
                SelectableText(value),
              ],
            ),
          ),
      ],
    ),
  );
}
