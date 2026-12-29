import 'package:audio_service/audio_service.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../data/models/track.dart';
import '../../data/repositories/library_repository.dart';
import '../../third_party/mornye/context_menu.dart';
import '../equalizer/equalizer_screen.dart';
import '../library/cover_viewer.dart';
import '../library/delete_track.dart';
import '../library/playlist_dialogs.dart';
import '../library/share.dart';
import '../library/song_files.dart';
import '../library/song_info_sheet.dart';
import '../library/track_menu.dart';
import '../library/wishlist.dart';
import 'gain_sheet.dart';
import 'playback_mapping.dart';
import 'sleep_timer_sheet.dart';
import 'tempo_sheet.dart';

/// The library's record of the playing track, or null while it still belongs
/// to the one before.
final playingTrackProvider = Provider<Track?>((ref) {
  final id = ref.watch(currentTrackIdProvider);
  final loaded = ref.watch(currentTrackProvider).value;
  return loaded != null && (loaded.id == id || (id == null && loaded.id == 0))
      ? loaded
      : null;
});

/// Asks the shell for the page of [track]'s album or artist. Null when there
/// is none, such as for a track that isn't in the library.
VoidCallback? openGroupOf(WidgetRef ref, Track? track, TrackGroup group) {
  final name = switch (group) {
    TrackGroup.album => track?.album,
    TrackGroup.artist => track?.artist,
    _ => null,
  };
  if (track == null || track.id == 0 || name == null) return null;
  return () => ref.read(openGroupProvider.notifier).open((
    group: group,
    name: name,
    artPath: group == TrackGroup.album ? track.artPath : null,
  ));
}

void _say(BuildContext context, String message) => ScaffoldMessenger.of(context)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(message)));

/// The player's menu for the playing [track], growing out of the button
/// [context] belongs to. [onLeave] closes the player before a page behind it
/// opens.
Future<void> showPlayingTrackMenu(
  BuildContext context,
  WidgetRef ref,
  Track track, {
  required VoidCallback onLeave,
}) async {
  final handler = ref.read(audioHandlerProvider);
  final inLibrary = track.id != 0;
  final openAlbum = openGroupOf(ref, track, TrackGroup.album);
  final openArtist = openGroupOf(ref, track, TrackGroup.artist);
  final gain = ref.read(currentGainProvider);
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
      return MornyeContextMenu(
        dense: true,
        groups: [
          [
            if (inLibrary)
              action(
                CupertinoIcons.text_badge_plus,
                'Add to playlist…',
                () => showAddToPlaylist(context, ref, track),
              ),
            action(CupertinoIcons.text_insert, 'Play next', () {
              handler.playNext(track);
              _say(context, 'Playing next: ${track.title}');
            }),
            action(CupertinoIcons.text_append, 'Add to queue', () {
              handler.addQueueItem(mediaItemFromTrack(track));
              _say(context, 'Added to queue: ${track.title}');
            }),
          ],
          [
            if (openAlbum != null)
              action(CupertinoIcons.square_stack, 'Go to album', () {
                onLeave();
                openAlbum();
              }, subtitle: track.album),
            if (openArtist != null)
              action(CupertinoIcons.music_mic, 'Go to artist', () {
                onLeave();
                openArtist();
              }, subtitle: track.artist),
          ],
          [
            action(
              CupertinoIcons.slider_horizontal_3,
              'Equaliser',
              () => Navigator.of(context, rootNavigator: true).push(
                MaterialPageRoute<void>(
                  builder: (_) => const EqualizerScreen(),
                ),
              ),
            ),
            action(
              CupertinoIcons.gauge,
              'Speed and pitch',
              () => showTempoSheet(context),
              subtitle: tempoSummary(ref.read(currentTempoProvider)),
            ),
            action(
              CupertinoIcons.speaker_2,
              'Volume',
              () => showGainSheet(context),
              subtitle: gain == 0 ? null : gainLabel(gain),
            ),
            action(
              CupertinoIcons.moon_zzz,
              'Sleep timer',
              () => showSleepTimerSheet(context, ref),
              subtitle: sleepTimerSummary(
                context,
                handler.sleepTimer.state.value,
              ),
            ),
            if (track.artPath != null)
              action(
                CupertinoIcons.photo,
                'View cover',
                () => openCoverViewer(
                  context,
                  cover: track.artPath,
                  songFile: track.uri,
                  title: track.title,
                  artist: track.artist,
                ),
              ),
            action(
              CupertinoIcons.share,
              'Share…',
              () => shareTrack(context, track),
            ),
            action(
              CupertinoIcons.info,
              'Details',
              () => showTrackDetails(context, track),
            ),
            if (SongFiles.canChange(track))
              action(
                CupertinoIcons.pencil,
                'Edit song info…',
                () => editSongInfo(context, ref, track),
              ),
          ],
          if (!inLibrary)
            [
              if (wishAction(
                    context,
                    ref,
                    WishedSong(
                      title: track.title,
                      artist: track.artist ?? '',
                      album: track.album ?? '',
                      coverUrl: track.artPath,
                    ),
                  )
                  case final wish)
                action(wish.icon, wish.label, wish.run),
            ],
          if (inLibrary)
            [
              action(
                CupertinoIcons.delete,
                'Delete from device',
                () => deleteTrack(context, ref, track),
                destructive: true,
              ),
            ],
        ],
      );
    },
  );
  if (context.mounted) action?.call();
}

/// What a hold on the mini-player shows: a card of what is playing, which
/// opens the player, over the actions that make sense without it.
Future<void> showMiniPlayerMenu(
  BuildContext context,
  WidgetRef ref, {
  required MediaItem item,
  required Track? track,
  required Rect? anchor,
  required Widget cover,
  required VoidCallback onOpenPlayer,
  required ValueChanged<bool> onLift,
}) async {
  final openAlbum = openGroupOf(ref, track, TrackGroup.album);
  final openArtist = openGroupOf(ref, track, TrackGroup.artist);
  final library = track != null && track.id != 0 ? track : null;
  final navigator = Navigator.of(context, rootNavigator: true);
  final action = await showMornyeContextMenu<VoidCallback>(
    context: context,
    anchor: anchor,
    preferAbove: true,
    onLift: onLift,
    preview: MornyeMenuPreview(
      cover: cover,
      title: item.title,
      subtitle: item.artist,
      caption: item.album,
      onTap: () => navigator.pop(onOpenPlayer),
    ),
    builder: (menu) {
      VoidCallback pick(VoidCallback run) =>
          () => Navigator.of(menu).pop(run);
      return MornyeContextMenu(
        groups: [
          if (library != null)
            [
              MornyeMenuAction(
                icon: library.isFavorite
                    ? CupertinoIcons.heart_fill
                    : CupertinoIcons.heart,
                label: library.isFavorite
                    ? 'Remove from favourites'
                    : 'Add to favourites',
                onPressed: pick(
                  () => ref
                      .read(libraryRepositoryProvider)
                      .setFavorite(library.id, favorite: !library.isFavorite),
                ),
              ),
              MornyeMenuAction(
                icon: CupertinoIcons.text_badge_plus,
                label: 'Add to playlist…',
                onPressed: pick(() => showAddToPlaylist(context, ref, library)),
              ),
            ],
          [
            if (openAlbum != null)
              MornyeMenuAction(
                icon: CupertinoIcons.square_stack,
                label: 'Go to album',
                subtitle: library?.album,
                onPressed: pick(openAlbum),
              ),
            if (openArtist != null)
              MornyeMenuAction(
                icon: CupertinoIcons.music_mic,
                label: 'Go to artist',
                subtitle: library?.artist,
                onPressed: pick(openArtist),
              ),
          ],
          [
            MornyeMenuAction(
              icon: CupertinoIcons.clear,
              label: 'Stop and clear queue',
              onPressed: pick(ref.read(audioHandlerProvider).clearQueue),
            ),
          ],
        ],
      );
    },
  );
  if (context.mounted) action?.call();
}
