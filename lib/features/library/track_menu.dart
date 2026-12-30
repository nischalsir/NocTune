import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/audio_format.dart';
import '../../core/format.dart';
import '../../core/theme/app_look.dart';
import '../../core/tr.dart';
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
import 'song_page/song_page.dart';
import 'song_tools.dart';

/// Opens the actions for one track: under a card lifted from the row or
/// cover [context] belongs to, or, with [button], out of that button. Pass
/// [playlistId] when the track is shown inside a playlist, to offer removing
/// it from that playlist, [among] for the songs its page can turn to, and
/// [onSelect] where several can be picked.
Future<void> showTrackMenu(
  BuildContext context,
  WidgetRef ref,
  Track track, {
  int? playlistId,
  List<Track>? among,
  bool button = false,
  VoidCallback? onSelect,
}) {
  final repository = ref.read(libraryRepositoryProvider);
  final openAlbum = openGroupOf(ref, track, TrackGroup.album);
  final openArtist = openGroupOf(ref, track, TrackGroup.artist);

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
        libraryAction(
          CupertinoIcons.music_note_list,
          tr('Play next'),
          () => queueTrack(context, ref, track, playNext: true),
        ),
        libraryAction(
          CupertinoIcons.text_badge_plus,
          tr('Add to queue'),
          () => queueTrack(context, ref, track, playNext: false),
        ),
      ],
      [
        libraryAction(
          track.isFavorite ? CupertinoIcons.heart_slash : CupertinoIcons.heart,
          track.isFavorite
              ? tr('Remove from favourites')
              : tr('Add to favourites'),
          () => repository.setFavorite(track.id, favorite: !track.isFavorite),
        ),
        libraryAction(
          CupertinoIcons.text_badge_plus,
          tr('Add to playlist…'),
          () => showAddToPlaylist(context, ref, track),
        ),
        if (playlistId != null)
          libraryAction(
            CupertinoIcons.minus_circle,
            tr('Remove from this playlist'),
            () => repository.removeFromPlaylist(playlistId, track.id),
          ),
        if (onSelect != null)
          libraryAction(CupertinoIcons.list_bullet, tr('Select'), onSelect),
      ],
      [
        if (openAlbum != null)
          libraryAction(
            CupertinoIcons.square_stack,
            tr('Go to album'),
            openAlbum,
            detail: track.album,
          ),
        if (openArtist != null)
          libraryAction(
            CupertinoIcons.music_mic,
            tr('Go to artist'),
            openArtist,
            detail: track.artist,
          ),
        libraryAction(
          CupertinoIcons.share,
          tr('Share…'),
          () => shareTrack(context, track),
        ),
        libraryAction(
          CupertinoIcons.info,
          tr('Details'),
          () => showTrackDetails(context, track, among: among),
        ),
        if (SongFiles.canChange(track))
          libraryAction(
            CupertinoIcons.pencil,
            tr('Edit song info…'),
            () => editSongInfo(context, ref, track),
          ),
        if (AudioAnalysisService.supports(track))
          libraryAction(
            CupertinoIcons.wrench,
            tr('File tools…'),
            () => showSongTools(context, ref, [track]),
          ),
      ],
      [
        libraryAction(
          CupertinoIcons.delete,
          tr('Delete from device'),
          () => deleteTrack(context, ref, track),
          destructive: true,
        ),
      ],
    ],
  );
}

/// Queues [track] right after the playing one ([playNext]) or last, and says
/// so.
void queueTrack(
  BuildContext context,
  WidgetRef ref,
  Track track, {
  required bool playNext,
}) {
  final handler = ref.read(audioHandlerProvider);
  playNext
      ? handler.playNext(track)
      : handler.addQueueItem(mediaItemFromTrack(track));
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(
          playNext
              ? tr('Playing next: {track}', {'track': track.title})
              : tr('Added to queue: {track}', {'track': track.title}),
        ),
      ),
    );
}

/// Shows what is known about a track's file: its format, size and where it
/// is stored. In the Material look that is a page of its own; see
/// [openSongPage] for [among] and [onLeave].
void showTrackDetails(
  BuildContext context,
  Track track, {
  List<Track>? among,
  VoidCallback? onLeave,
}) {
  if (context.isMaterialLook) {
    return openSongPage(context, track, among: among, onLeave: onLeave);
  }
  final megabytes = (track.sizeBytes / (1024 * 1024)).toStringAsFixed(1);
  final rows = <(String, String)>[
    (tr('Title'), track.title),
    (tr('Artist'), track.displayArtist),
    (tr('Album'), track.displayAlbum),
    if (track.genre case final genre?) (tr('Genre'), genre),
    if (track.year case final year?) (tr('Year'), '$year'),
    (tr('Length'), formatDuration(track.duration)),
    (tr('Audio'), qualityLabel(track)),
    (tr('Size'), tr('{megabytes} MB', {'megabytes': megabytes})),
    (
      tr('Played'),
      tr('{count, plural, =1{1 time} other{{count} times}}', {
        'count': track.playCount,
      }),
    ),
    (tr('File'), track.fileName),
    (tr('Folder'), track.folder),
  ];
  showNocDialog<void>(
    context,
    builder: (context) => NocDialogCard(
      title: tr('Track details'),
      actions: [
        PillButton(
          label: tr('Close'),
          onTap: () => Navigator.of(context).pop(),
        ),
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
