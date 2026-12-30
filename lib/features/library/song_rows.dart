import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/kept_options.dart';
import '../../core/widgets/first_entrance.dart';
import '../../core/widgets/song_artwork.dart';
import '../../data/models/track.dart';
import '../../third_party/mornye/queue_swipe.dart';
import '../home/home_shelves.dart' show homeInset;
import 'library_options.dart';
import 'library_selection.dart';
import 'library_tiles.dart';
import 'track_menu.dart';
import 'track_tile.dart';

/// [tracks] as the rows, or with [grid] the covers, of a page. A tap plays
/// [queue] from that song on, or picks the song while songs are being
/// selected.
class SongRows extends ConsumerWidget {
  const SongRows({
    super.key,
    required this.tracks,
    required this.selection,
    this.queue,
    this.first = 0,
    this.playlistId,
    this.grid = false,
    this.playButtons = false,
    this.albumArtist,
    this.numbered = false,
    this.divided = false,
  });

  final List<Track> tracks;
  final LibrarySelection selection;

  /// Everything the page lists, when [tracks] are only a part of it that
  /// starts at [first].
  final List<Track>? queue;
  final int first;
  final int? playlistId;
  final bool grid;
  final bool playButtons;

  /// An album's rows have their number in place of the cover, and name only
  /// an artist other than [albumArtist].
  final bool numbered;
  final String? albumArtist;

  /// Draws a thin line under each row.
  final bool divided;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final currentId = ref.watch(currentTrackIdProvider);
    // Only whether it is playing, so the list is not rebuilt on every other
    // change in the player's state.
    final playing = ref.watch(
      playbackStateProvider.select((state) => state.value?.playing ?? false),
    );
    final handler = ref.read(audioHandlerProvider);
    final options = ref.watch(keptOptionsProvider);
    final quality = options.named(LibraryOptions.quality, QualityLabel.values);
    final format = options.of(LibraryOptions.albumFormat);
    final time = options.named(LibraryOptions.albumTime, AlbumTrackTime.values);
    final swipes = options.of(LibraryOptions.swipeToQueue);
    final details = options.of(LibraryOptions.tapOpensDetails);

    QueueSwipeActions swipe(Track track) => QueueSwipeActions(
      ({required playNext}) => queueTrack(
        context,
        ref,
        track,
        playNext: playNext,
      ),
    );

    void menu(BuildContext anchor, Track track, {bool button = false}) =>
        showTrackMenu(
          anchor,
          ref,
          track,
          playlistId: playlistId,
          among: queue ?? tracks,
          button: button,
          onSelect: () => selection.start(track.id),
        );

    return ListenableBuilder(
      listenable: selection,
      builder: (context, _) {
        bool? picked(Track track) =>
            selection.active ? selection.ids.contains(track.id) : null;
        void play(int index) =>
            handler.playTracks(queue ?? tracks, initialIndex: first + index);
        void tap(int index) => selection.active
            ? selection.toggle(tracks[index].id)
            : details
            ? showTrackDetails(context, tracks[index], among: queue ?? tracks)
            : play(index);

        if (grid) {
          return CoverGrid(
            itemCount: tracks.length,
            itemBuilder: (context, index, width) {
              final track = tracks[index];
              return CoverTile(
                artPath: track.artPath,
                cover: SongArtwork(
                  track,
                  size: width,
                  radius: CoverTile.radius,
                ),
                title: track.title,
                subtitle: track.displayArtist,
                badge: quality.of(track),
                size: width,
                isCurrent: track.id == currentId,
                selected: picked(track),
                onTap: (_) => tap(index),
                onMenu: (anchor) => menu(anchor, track),
              );
            },
          );
        }
        Widget row(BuildContext context, int index) {
          final track = tracks[index];
          final tile = EntranceItem(
            index: first + index,
            child: QueueSwipe(
              actions: swipes ? swipe(track) : null,
              enabled: !selection.active,
              child: TrackTile(
                track: track,
                isCurrent: track.id == currentId,
                playButton: playButtons || details,
                playing: playing,
                number: numbered ? track.trackNumber ?? 0 : null,
                showArtist: !numbered || track.displayArtist != albumArtist,
                detail: !numbered
                    ? quality.of(track)
                    : format
                    ? QualityLabel.format.of(track)
                    : null,
                length: numbered ? time.of(track.duration) : null,
                selected: picked(track),
                onPlay: details ? () => play(index) : null,
                onPlayPause: playing ? handler.pause : handler.play,
                onTap: () => tap(index),
                onMenu: (anchor, {required button}) =>
                    menu(anchor, track, button: button),
              ),
            ),
          );
          return divided ? DividedRow(numbered: numbered, child: tile) : tile;
        }

        return numbered
            ? SliverList.builder(itemCount: tracks.length, itemBuilder: row)
            : SliverFixedExtentList.builder(
                itemExtent: TrackTile.extentOf(context),
                itemCount: tracks.length,
                itemBuilder: row,
              );
      },
    );
  }
}

/// A song's row with a thin line under it that starts where its words do,
/// after its cover or its number.
class DividedRow extends StatelessWidget {
  const DividedRow({super.key, this.numbered = false, required this.child});

  final bool numbered;
  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      child,
      PositionedDirectional(
        start: homeInset + (numbered ? 24 : 56) + 12,
        end: homeInset,
        bottom: 0,
        height: 0.5,
        child: ColoredBox(
          color: Theme.of(context).colorScheme.onSurface
              .withValues(alpha: 0.16),
        ),
      ),
    ],
  );
}
