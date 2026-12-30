import 'package:audio_service/audio_service.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/tr.dart';
import '../../data/models/track.dart';
import '../../data/repositories/library_repository.dart';
import '../../third_party/mornye/context_menu.dart';
import '../../third_party/mornye/material/steady_page_route.dart';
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

/// One more row of the player's menu.
typedef PlayerMenuRow = ({IconData icon, String label, VoidCallback run});

/// The player's menu for the playing [track], growing out of the button
/// [context] belongs to. [onLeave] closes the player before a page behind it
/// opens. [songRows] come first of what is about the song, [playerRows] of
/// what is about playing it.
Future<void> showPlayingTrackMenu(
  BuildContext context,
  WidgetRef ref,
  Track track, {
  required VoidCallback onLeave,
  List<PlayerMenuRow> songRows = const [],
  List<PlayerMenuRow> playerRows = const [],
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
            for (final row in songRows) action(row.icon, row.label, row.run),
            if (inLibrary)
              action(
                CupertinoIcons.text_badge_plus,
                tr('Add to playlist…'),
                () => showAddToPlaylist(context, ref, track),
              ),
            action(CupertinoIcons.music_note_list, tr('Play next'), () {
              handler.playNext(track);
              _say(
                context,
                tr('Playing next: {track}', {'track': track.title}),
              );
            }),
            action(CupertinoIcons.text_badge_plus, tr('Add to queue'), () {
              handler.addQueueItem(mediaItemFromTrack(track));
              _say(
                context,
                tr('Added to queue: {track}', {'track': track.title}),
              );
            }),
          ],
          [
            if (openAlbum != null)
              action(CupertinoIcons.square_stack, tr('Go to album'), () {
                onLeave();
                openAlbum();
              }, subtitle: track.album),
            if (openArtist != null)
              action(CupertinoIcons.music_mic, tr('Go to artist'), () {
                onLeave();
                openArtist();
              }, subtitle: track.artist),
          ],
          [
            for (final row in playerRows) action(row.icon, row.label, row.run),
            action(
              CupertinoIcons.slider_horizontal_3,
              tr('Equalizer'),
              () => Navigator.of(context, rootNavigator: true).push(
                SteadyPageRoute<void>(
                  builder: (_) => const EqualizerScreen(),
                ),
              ),
            ),
            action(
              CupertinoIcons.gauge,
              tr('Speed and pitch'),
              () => showTempoSheet(context),
              subtitle: tempoSummary(ref.read(currentTempoProvider)),
            ),
            action(
              CupertinoIcons.speaker_2,
              tr('Volume'),
              () => showGainSheet(context),
              subtitle: gain == 0 ? null : gainLabel(gain),
            ),
            action(
              CupertinoIcons.moon_zzz,
              tr('Sleep timer'),
              () => showSleepTimerSheet(context, ref),
              subtitle: sleepTimerSummary(
                context,
                handler.sleepTimer.state.value,
              ),
            ),
            if (track.artPath != null)
              action(
                CupertinoIcons.photo,
                tr('View cover'),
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
              tr('Share…'),
              () => shareTrack(context, track),
            ),
            action(
              CupertinoIcons.info,
              tr('Details'),
              () => showTrackDetails(context, track, onLeave: onLeave),
            ),
            if (SongFiles.canChange(track))
              action(
                CupertinoIcons.pencil,
                tr('Edit song info…'),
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
                tr('Delete from device'),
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
                    ? tr('Remove from favourites')
                    : tr('Add to favourites'),
                onPressed: pick(
                  () => ref
                      .read(libraryRepositoryProvider)
                      .setFavorite(library.id, favorite: !library.isFavorite),
                ),
              ),
              MornyeMenuAction(
                icon: CupertinoIcons.text_badge_plus,
                label: tr('Add to playlist…'),
                onPressed: pick(() => showAddToPlaylist(context, ref, library)),
              ),
            ],
          [
            if (openAlbum != null)
              MornyeMenuAction(
                icon: CupertinoIcons.square_stack,
                label: tr('Go to album'),
                subtitle: library?.album,
                onPressed: pick(openAlbum),
              ),
            if (openArtist != null)
              MornyeMenuAction(
                icon: CupertinoIcons.music_mic,
                label: tr('Go to artist'),
                subtitle: library?.artist,
                onPressed: pick(openArtist),
              ),
          ],
          [
            MornyeMenuAction(
              icon: CupertinoIcons.clear,
              label: tr('Stop and clear queue'),
              onPressed: pick(ref.read(audioHandlerProvider).clearQueue),
            ),
          ],
        ],
      );
    },
  );
  if (context.mounted) action?.call();
}
