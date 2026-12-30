// The covers, cards and rows of the Library in the Material look, from Mornye
// (lib/screens/queue_tab_covers.dart, queue_tab_collection_items.dart and
// queue_tab_item_widgets.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune's library, menus
// and player.

import 'package:audio_service/audio_service.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/kept_options.dart';
import '../../core/tr.dart';
import '../../core/widgets/song_artwork.dart';
import '../../data/models/playlist.dart';
import '../../data/models/track.dart';
import '../../data/repositories/library_repository.dart';
import '../../third_party/mornye/material/app_icon_button.dart';
import '../../third_party/mornye/material/cover_columns.dart';
import '../../third_party/mornye/material/cover_restack.dart';
import '../../third_party/mornye/material/expressive_pressable.dart';
import '../../third_party/mornye/material/fold_away.dart';
import '../../third_party/mornye/material/genre_card.dart';
import '../../third_party/mornye/material/glyph_swap.dart';
import '../../third_party/mornye/material/library_pocket.dart';
import '../../third_party/mornye/material/loading_shape.dart';
import '../../third_party/mornye/material/look_icon.dart';
import '../../third_party/mornye/material/material_layer.dart';
import '../../third_party/mornye/material/pocket_motion.dart';
import '../../third_party/mornye/material/shelf_tile_ink.dart';
import '../../third_party/mornye/material/skeletons.dart';
import '../../third_party/mornye/material/soft_cover.dart';
import '../../third_party/mornye/material/song_face.dart';
import '../../third_party/mornye/material/steady_page_route.dart';
import '../../third_party/mornye/material/track_card.dart';
import '../../third_party/mornye/onboarding/onboarding_shapes.dart';
import '../../third_party/mornye/queue_swipe.dart';
import '../../third_party/mornye/smart_playlist.dart';
import '../../third_party/mornye/zoom_route.dart';
import 'artist_portraits.dart';
import 'collection_actions.dart';
import 'collection_screen.dart';
import 'groups_page.dart';
import 'library_options.dart';
import 'library_selection.dart';
import 'playlists_page.dart';
import 'smart_playlists.dart';
import 'track_menu.dart';

// ----------------------------------------------------------------- Covers

List<String> _pictureName(String? cover) => [
  if (cover != null && cover.isNotEmpty) 'picture:$cover',
];

List<String> _artistName(String? artist) => [
  if (artist != null && artist.trim().isNotEmpty)
    'artist:${artist.trim().toLowerCase()}',
];

String _albumName(String album) => 'album:${album.trim().toLowerCase()}';

/// The picture at [source], filling its box.
class LibraryPicture extends StatelessWidget {
  const LibraryPicture(
    this.source, {
    super.key,
    this.icon = CupertinoIcons.music_note,
  });

  final String? source;

  /// Stands in for a picture that is not there.
  final IconData icon;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final colors = Theme.of(context).colorScheme;
      final side = box.maxWidth;
      final ground = ColoredBox(
        color: colors.surfaceContainerHighest,
        child: Center(
          child: LookIcon(
            icon,
            size: (side * .32).clamp(16.0, 44.0),
            color: colors.onSurfaceVariant,
          ),
        ),
      );
      final pixels = side * MediaQuery.devicePixelRatioOf(context);
      final picture = coverImageProvider(
        source,
        cacheWidth: (pixels / 100).ceil() * 100,
      );
      if (picture == null) return SizedBox.expand(child: ground);
      return SizedBox.expand(
        child: Image(
          image: picture,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          excludeFromSemantics: true,
          errorBuilder: (_, _, _) => ground,
        ),
      );
    },
  );
}

/// A square cover of the pile, in its artist's shape while it plays.
class _RestackedCover extends StatelessWidget {
  const _RestackedCover({
    required this.names,
    required this.radius,
    required this.artist,
    required this.playing,
    required this.index,
    required this.child,
  });

  final List<String> Function() names;
  final double radius;
  final String artist;
  final bool playing;
  final int index;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final shape = songShapeOf(artist);
    return RestackCover(
      names: names,
      radius: radius,
      outline: playing ? shape : null,
      index: index,
      child: SoftCover(
        radius: radius,
        outline: shape,
        shaped: playing,
        child: child,
      ),
    );
  }
}

/// The tint and the check of a cover that can be picked.
List<Widget> _coverCheck(
  ColorScheme colors, {
  required bool selecting,
  required bool selected,
  required double radius,
}) => [
  if (selecting && selected)
    DecoratedBox(
      decoration: BoxDecoration(
        color: colors.primary.withValues(alpha: 0.3),
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: colors.primary, width: 2),
      ),
    ),
  PositionedDirectional(
    end: 6,
    top: 6,
    child: IgnorePointer(
      child: SelectionCheckSwap(
        shown: selecting,
        size: 22,
        check: AnimatedSelectionCheckbox(
          selected: selected,
          colorScheme: colors,
          size: 22,
          unselectedColor: colors.surface,
        ),
      ),
    ),
  ),
];

/// A cover of the Library, named under it while the covers are large enough
/// to read a name.
class LibraryCoverCell extends StatelessWidget {
  const LibraryCoverCell({
    super.key,
    required this.columns,
    required this.cover,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.onLongPress,
    this.trailing,
    this.overlays = const [],
    this.centered = false,
    this.highlighted = false,
    this.selected = false,
    this.opensFromCover = false,
  });

  final int columns;
  final Widget cover;
  final String title;
  final String subtitle;

  /// Both are given the cell's own context, which its page grows out of and
  /// its menu opens from.
  final ValueChanged<BuildContext> onTap;
  final ValueChanged<BuildContext>? onLongPress;

  /// At the end of the two lines.
  final Widget? trailing;
  final List<Widget> overlays;
  final bool centered;

  /// Whether the name says that it plays.
  final bool highlighted;
  final bool selected;

  /// Whether its page grows out of the cover.
  final bool opensFromCover;

  /// Between the cover and its name.
  static double captionGap(CoverColumnsLook look) => look.large ? 8 : 6;

  @override
  Widget build(BuildContext context) {
    final look = coverColumnsLook(columns);
    final large = look.large;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final text = theme.textTheme;
    final lines = ExcludeSemantics(
      child: Column(
        crossAxisAlignment: centered
            ? CrossAxisAlignment.center
            : CrossAxisAlignment.start,
        children: [
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: (large ? text.bodyMedium : text.bodySmall)?.copyWith(
              fontWeight: FontWeight.w600,
              color: highlighted ? colors.primary : colors.onSurface,
            ),
          ),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: (large ? text.bodySmall : text.labelSmall)?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
    final trailing = this.trailing;
    final onLongPress = this.onLongPress;
    return Semantics(
      label: subtitle.isEmpty ? title : '$title, $subtitle',
      button: true,
      selected: selected,
      child: ExpressivePressable.builder(
        // Once the page grows out of the cover, do not press it in again.
        tapBounce: !opensFromCover,
        builder: (context, pressed) => ShelfTileInk(
          onTap: () => onTap(context),
          onLongPress: onLongPress == null ? null : () => onLongPress(context),
          onHighlightChanged: pressed,
          borderRadius: BorderRadius.circular(look.radius),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AspectRatio(
                aspectRatio: 1,
                child: Stack(
                  fit: StackFit.expand,
                  children: [cover, ...overlays],
                ),
              ),
              if (look.named) ...[
                SizedBox(height: captionGap(look)),
                if (trailing == null)
                  lines
                else
                  Row(
                    children: [
                      Expanded(child: lines),
                      trailing,
                    ],
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ Songs

/// What the player does with the song [id] now.
({bool current, bool playing, bool loading}) _watchSong(WidgetRef ref, int id) {
  if (!ref.watch(currentTrackIdProvider.select((now) => now == id))) {
    return (current: false, playing: false, loading: false);
  }
  final (playing, loading) = ref.watch(
    playbackStateProvider.select(
      (state) => (
        state.value?.playing ?? false,
        switch (state.value?.processingState) {
          AudioProcessingState.loading ||
          AudioProcessingState.buffering => true,
          _ => false,
        },
      ),
    ),
  );
  return (current: true, playing: playing, loading: playing && loading);
}

/// Plays a song, or pauses and resumes the one that plays: a bare glyph
/// beside the two lines under a cover, or the filled button of a row.
class LibrarySongButton extends ConsumerWidget {
  const LibrarySongButton({
    super.key,
    required this.track,
    required this.onPlay,
    this.caption = false,
  });

  final Track track;
  final VoidCallback onPlay;
  final bool caption;

  static const captionSize = Size(28, 32);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = _watchSong(ref, track.id);
    final handler = ref.read(audioHandlerProvider);
    final colors = Theme.of(context).colorScheme;
    final icon = state.playing ? Icons.pause : Icons.play_arrow;
    final tooltip = state.playing ? tr('Pause') : tr('Play');
    final onPressed = state.loading
        ? null
        : !state.current
        ? onPlay
        : state.playing
        ? handler.pause
        : handler.play;
    if (caption) {
      return AppIconButton(
        tooltip: tooltip,
        onPressed: onPressed,
        iconSize: 20,
        padding: EdgeInsets.zero,
        constraints: BoxConstraints.tight(captionSize),
        style: IconButton.styleFrom(
          minimumSize: captionSize,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        icon: state.loading
            ? AppLoadingIndicator(size: 16, color: colors.primary)
            : GlyphSwap(
                value: state.playing,
                child: LookIcon(
                  icon,
                  color: state.current
                      ? colors.primary
                      : colors.onSurfaceVariant,
                ),
              ),
      );
    }
    return AppIconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      icon: GlyphSwap(
        value: state.playing,
        child: LookIcon(icon, color: colors.onSecondaryContainer),
      ),
      style: IconButton.styleFrom(
        minimumSize: Size.square(context.tokens.minTouchTarget),
        backgroundColor: colors.secondaryContainer,
      ),
    );
  }
}

/// The songs a page lists, and what a tap or a hold on one of them does.
class LibrarySongs {
  const LibrarySongs(this.ref, this.tracks, this.selection, {this.playlistId});

  final WidgetRef ref;
  final List<Track> tracks;
  final LibrarySelection selection;

  /// The playlist they are listed in.
  final int? playlistId;

  void play(int index) =>
      ref.read(audioHandlerProvider).playTracks(tracks, initialIndex: index);

  void tap(BuildContext context, int index) {
    if (selection.active) return selection.toggle(tracks[index].id);
    ref.read(keptOptionsProvider).of(LibraryOptions.tapOpensDetails)
        ? showTrackDetails(context, tracks[index], among: tracks)
        : play(index);
  }

  void menu(BuildContext anchor, int index) {
    final track = tracks[index];
    showTrackMenu(
      anchor,
      ref,
      track,
      playlistId: playlistId,
      among: tracks,
      onSelect: () => selection.start(track.id),
    );
  }
}

/// A song among the covers, with its button beside the name.
class LibrarySongCell extends ConsumerWidget {
  const LibrarySongCell({
    super.key,
    required this.songs,
    required this.index,
    required this.columns,
  });

  final LibrarySongs songs;
  final int index;
  final int columns;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final track = songs.tracks[index];
    final look = coverColumnsLook(columns);
    final playing = ref.watch(
      currentTrackIdProvider.select((now) => now == track.id),
    );
    final selection = songs.selection;
    return ListenableBuilder(
      listenable: selection,
      child: LayoutBuilder(
        builder: (_, box) => SongArtwork(track, size: box.maxWidth, radius: 0),
      ),
      builder: (context, cover) {
        final selecting = selection.active;
        final selected = selecting && selection.ids.contains(track.id);
        return LibraryCoverCell(
          columns: columns,
          title: track.title,
          subtitle: track.displayArtist,
          highlighted: playing,
          selected: selected,
          onTap: (cell) => songs.tap(cell, index),
          onLongPress: selecting ? null : (cell) => songs.menu(cell, index),
          // The button's room stays while songs are picked, so the names do
          // not move.
          trailing: look.named
              ? FoldAway(
                  keepRoom: true,
                  shown: !selecting,
                  child: LibrarySongButton(
                    track: track,
                    onPlay: () => songs.play(index),
                    caption: true,
                  ),
                )
              : null,
          cover: _RestackedCover(
            names: () => [
              'song:${track.id}',
              if (track.album case final album?) _albumName(album),
              ..._pictureName(track.artPath),
              ..._artistName(track.artist),
              if (track.genre case final genre?)
                'genre:${genre.trim().toLowerCase()}',
            ],
            radius: look.radius,
            artist: track.artist ?? '',
            playing: playing,
            index: index,
            child: cover!,
          ),
          overlays: _coverCheck(
            Theme.of(context).colorScheme,
            selecting: selecting,
            selected: selected,
            radius: look.radius,
          ),
        );
      },
    );
  }
}

/// A song as a row of a connected run, with a filled button at its end.
class LibrarySongRow extends ConsumerWidget {
  const LibrarySongRow({
    super.key,
    required this.songs,
    required this.index,
    this.numbered = false,
    this.albumArtist,
  });

  final LibrarySongs songs;
  final int index;

  /// An album's row has its number in place of the cover, and names only an
  /// artist other than [albumArtist].
  final bool numbered;
  final String? albumArtist;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final track = songs.tracks[index];
    final state = _watchSong(ref, track.id);
    final (quality, length, swipes) = ref.watch(
      keptOptionsProvider.select(
        (options) => (
          !numbered
              ? options
                    .named(LibraryOptions.quality, QualityLabel.values)
                    .of(track)
              : options.of(LibraryOptions.albumFormat)
              ? QualityLabel.format.of(track)
              : null,
          !numbered
              ? null
              : options
                    .named(LibraryOptions.albumTime, AlbumTrackTime.values)
                    .of(track.duration),
          options.of(LibraryOptions.swipeToQueue),
        ),
      ),
    );
    final credit = [
      if (!numbered ||
          track.displayArtist.trim().toLowerCase() !=
              albumArtist?.trim().toLowerCase())
        track.displayArtist,
      ?quality,
    ].join(' · ');
    final selection = songs.selection;
    return ListenableBuilder(
      listenable: selection,
      builder: (context, _) => TrackCard(
        dense: !numbered,
        leadingRadius: numbered
            ? null
            : BorderRadius.circular(materialRowCoverRadius),
        leadingArtwork: !numbered,
        leadingWidth: numbered ? TrackNumber.width : null,
        leading: numbered
            ? TrackNumber(track.trackNumber)
            : SongArtwork(
                track,
                size: materialRowCoverSize,
                radius: materialRowCoverRadius,
              ),
        title: track.title,
        durationLabel: length,
        subtitle: credit.isEmpty
            ? null
            : Text(credit, maxLines: 1, overflow: TextOverflow.ellipsis),
        isCurrent: state.current,
        isPlaying: state.playing,
        isSelectionMode: selection.active,
        isSelected: selection.active && selection.ids.contains(track.id),
        onTap: () => songs.tap(context, index),
        onLongPress: selection.active ? null : () => songs.menu(context, index),
        trailing: LibrarySongButton(
          track: track,
          onPlay: () => songs.play(index),
        ),
        queueSwipe: swipes
            ? QueueSwipeActions(
                ({required playNext}) =>
                    queueTrack(context, ref, track, playNext: playNext),
              )
            : null,
      ),
    );
  }
}

/// A song's place on its album, in the row's supporting colour.
class TrackNumber extends StatelessWidget {
  const TrackNumber(this.number, {super.key});

  static const width = 24.0;

  final int? number;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    child: Text(
      (number ?? 0) > 0 ? '$number' : '-',
      style: const TextStyle(
        fontWeight: FontWeight.w500,
        fontFeatures: [FontFeature.tabularFigures()],
      ),
      textAlign: TextAlign.center,
    ),
  );
}

// --------------------------------------------- Albums, artists and genres

/// Opens the page of [summary]: out of the card in [context] with corners of
/// [radius], or over the page without one.
void openLibraryGroup(
  BuildContext context,
  TrackGroup group,
  TrackGroupSummary summary, {
  double? radius,
}) {
  Widget page(BuildContext _) =>
      GroupScreen(group: group, name: summary.name, artPath: summary.artPath);
  if (radius == null) {
    Navigator.of(context).push(SteadyPageRoute<void>(builder: page));
  } else {
    pushFromCard<void>(context, cardRadius: radius, builder: page);
  }
}

/// An album among the covers. Its page grows out of the cover.
class LibraryAlbumCell extends ConsumerWidget {
  const LibraryAlbumCell({
    super.key,
    required this.album,
    required this.index,
    required this.columns,
  });

  final TrackGroupSummary album;
  final int index;
  final int columns;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final look = coverColumnsLook(columns);
    final playing = ref.watch(
      currentMediaItemProvider.select(
        (item) =>
            item.value?.album?.trim().toLowerCase() ==
            album.name.trim().toLowerCase(),
      ),
    );
    void open(BuildContext cell) =>
        openLibraryGroup(cell, TrackGroup.album, album, radius: look.radius);
    return LibraryCoverCell(
      columns: columns,
      title: album.name,
      subtitle: album.artist ?? '',
      highlighted: playing,
      opensFromCover: true,
      onTap: open,
      onLongPress: (cell) => showGroupMenu(
        cell,
        ref,
        group: TrackGroup.album,
        summary: album,
        title: album.name,
        onOpen: () => open(cell),
      ),
      cover: _RestackedCover(
        names: () => [
          _albumName(album.name),
          ..._pictureName(album.artPath),
          ..._artistName(album.artist),
        ],
        radius: look.radius,
        artist: album.artist ?? '',
        playing: playing,
        index: index,
        child: LibraryPicture(album.artPath, icon: CupertinoIcons.square_stack),
      ),
    );
  }
}

/// An artist's own picture, or one of their covers until there is one.
class _ArtistPicture extends ConsumerWidget {
  const _ArtistPicture(this.artist);

  final TrackGroupSummary artist;

  @override
  Widget build(BuildContext context, WidgetRef ref) => LibraryPicture(
    ref.watch(artistPortraitProvider(artist.name)).value?.uri ?? artist.artPath,
    icon: CupertinoIcons.person,
  );
}

/// An artist among the covers, cut to a soft cookie.
class LibraryArtistCell extends ConsumerWidget {
  const LibraryArtistCell({
    super.key,
    required this.artist,
    required this.index,
    required this.columns,
  });

  final TrackGroupSummary artist;
  final int index;
  final int columns;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void open(BuildContext cell) =>
        openLibraryGroup(cell, TrackGroup.artist, artist);
    return LibraryCoverCell(
      columns: columns,
      centered: true,
      title: artist.name,
      subtitle: songCount(artist.trackCount),
      onTap: open,
      onLongPress: (cell) => showGroupMenu(
        cell,
        ref,
        group: TrackGroup.artist,
        summary: artist,
        title: artist.name,
        onOpen: () => open(cell),
      ),
      cover: RestackCover(
        names: () => [
          ..._artistName(artist.name),
          ..._pictureName(artist.artPath),
        ],
        outline: SoftShape.cookie9,
        index: index,
        child: SoftCover(
          radius: 0,
          outline: SoftShape.cookie9,
          shaped: true,
          child: _ArtistPicture(artist),
        ),
      ),
    );
  }
}

/// The different covers of a genre's songs, as many as its card holds.
final _genreCoversProvider = Provider.autoDispose.family<List<String>, String>(
  (ref, genre) => {
    for (final track
        in ref
                .watch(
                  groupTracksProvider((group: TrackGroup.genre, name: genre)),
                )
                .value ??
            const <Track>[])
      ?track.artPath,
  }.take(3).toList(),
);

/// A genre as a card in the colour of its covers.
class LibraryGenreCard extends ConsumerWidget {
  const LibraryGenreCard({super.key, required this.genre});

  final TrackGroupSummary genre;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final found = ref.watch(_genreCoversProvider(genre.name));
    final covers = found.isEmpty ? [genre.artPath] : found;
    void open() => openLibraryGroup(
      context,
      TrackGroup.genre,
      genre,
      radius: GenreCard.radius,
    );
    return GestureDetector(
      onLongPress: () => showGroupMenu(
        context,
        ref,
        group: TrackGroup.genre,
        summary: genre,
        title: genre.name,
        onOpen: open,
      ),
      child: GenreCard(
        name: genre.name,
        songs: songCount(genre.trackCount),
        colorSource: covers.first,
        onTap: open,
        covers: [
          for (final cover in covers)
            RestackCover(
              names: () => [
                ..._pictureName(cover),
                'genre:${genre.name.trim().toLowerCase()}',
              ],
              radius: GenreCard.coverRadius,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(GenreCard.coverRadius),
                child: LibraryPicture(cover),
              ),
            ),
        ],
      ),
    );
  }
}

/// The start of a row that isn't a song: a picture or a glyph, cut as a
/// song's cover is.
class LibraryRowTile extends StatelessWidget {
  const LibraryRowTile({super.key, required this.child, this.round = false});

  LibraryRowTile.glyph(IconData icon, {super.key})
    : child = _RowGlyph(icon),
      round = false;

  final Widget child;
  final bool round;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(
      round ? materialRowCoverSize / 2 : materialRowCoverRadius,
    ),
    child: SizedBox.square(dimension: materialRowCoverSize, child: child),
  );
}

class _RowGlyph extends StatelessWidget {
  const _RowGlyph(this.icon);

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ColoredBox(
      color: colors.surfaceContainerHighest,
      child: Center(child: LookIcon(icon, size: 24, color: colors.primary)),
    );
  }
}

/// An artist, album, genre or folder as a row of a connected run.
class LibraryGroupRow extends ConsumerWidget {
  const LibraryGroupRow({
    super.key,
    required this.group,
    required this.summary,
  });

  final TrackGroup group;
  final TrackGroupSummary summary;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final title = groupTitle(group, summary.name);
    final artist = group == TrackGroup.album ? summary.artist : null;
    void open() => openLibraryGroup(context, group, summary);
    return TrackCard(
      dense: true,
      leading: switch (group) {
        TrackGroup.artist => LibraryRowTile(
          round: true,
          child: _ArtistPicture(summary),
        ),
        TrackGroup.folder => LibraryRowTile.glyph(CupertinoIcons.folder),
        _ => LibraryRowTile(child: LibraryPicture(summary.artPath)),
      },
      title: title,
      subtitle: Text(
        [?artist, songCount(summary.trackCount)].join(' · '),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: const RowChevron(),
      onTap: open,
      onLongPress: () => showGroupMenu(
        context,
        ref,
        group: group,
        summary: summary,
        title: title,
        onOpen: open,
      ),
    );
  }
}

// -------------------------------------------------------------- Playlists

/// The newest songs of a playlist, the last one added first.
final _newestSongsProvider = Provider.autoDispose.family<List<Track>, int>(
  (ref, id) => (ref.watch(playlistTracksProvider(id)).value ?? const <Track>[])
      .reversed
      .take(PocketMotion.covers)
      .toList(),
);

/// A collection as a pocket its newest songs look out of, with its name and
/// how much it holds.
class LibraryPocketCell extends StatelessWidget {
  const LibraryPocketCell({
    super.key,
    required this.title,
    required this.count,
    required this.songs,
    required this.front,
    required this.onTap,
    this.onLongPress,
    this.name,
    this.selected,
  });

  final String title;
  final String count;
  final List<Track> songs;
  final Widget front;
  final ValueChanged<BuildContext> onTap;
  final ValueChanged<BuildContext>? onLongPress;

  /// What it stands for among the covers.
  final String? name;

  /// Whether it is picked, while playlists are being picked.
  final bool? selected;

  static final radius = coverColumnsLook(2).radius;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final selected = this.selected;
    final onLongPress = this.onLongPress;
    // It gives under a press, as Home's shelf tiles do, and its page grows
    // out of it.
    return ExpressivePressable.builder(
      builder: (context, pressed) => Semantics(
        button: true,
        selected: selected,
        label: '$title, $count',
        excludeSemantics: true,
        onTap: () => onTap(context),
        onLongPress: onLongPress == null ? null : () => onLongPress(context),
        child: ShelfTileInk(
          onTap: () => onTap(context),
          onLongPress: onLongPress == null ? null : () => onLongPress(context),
          onHighlightChanged: pressed,
          borderRadius: BorderRadius.circular(radius),
          bare: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              PocketCell(
                songs: songs,
                name: name,
                radius: radius,
                front: Stack(
                  fit: StackFit.expand,
                  children: [
                    front,
                    if (selected ?? false)
                      ColoredBox(color: colors.primary.withValues(alpha: 0.3)),
                    PositionedDirectional(
                      bottom: 10,
                      end: 10,
                      child: SelectionCheckSwap(
                        shown: selected != null,
                        size: 24,
                        check: AnimatedSelectionCheckbox(
                          selected: selected ?? false,
                          colorScheme: colors,
                          size: 24,
                          unselectedColor: colors.surface.withValues(
                            alpha: 0.85,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: colors.onSurface,
                ),
              ),
              Text(
                count,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The front of a pocket without a picture: the quiet fill, with only the
/// glyph in a colour.
class LibraryPocketGlyph extends StatelessWidget {
  const LibraryPocketGlyph(this.icon, this.color, {super.key});

  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: Theme.of(context).colorScheme.surfaceContainerLow,
    child: Center(child: LookIcon(icon, color: color, size: 40)),
  );
}

/// One of the listener's playlists as a pocket.
class LibraryPlaylistCell extends ConsumerWidget {
  const LibraryPlaylistCell({
    super.key,
    required this.playlist,
    required this.selection,
  });

  final Playlist playlist;
  final LibrarySelection selection;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final songs = ref.watch(_newestSongsProvider(playlist.id));
    void open(BuildContext cell) => pushFromCard<void>(
      cell,
      cardRadius: LibraryPocketCell.radius,
      builder: (_) => PlaylistScreen(playlist: playlist),
    );
    return ListenableBuilder(
      listenable: selection,
      builder: (context, _) => LibraryPocketCell(
        name: 'playlist:${playlist.id}',
        title: playlist.name,
        count: songCount(playlist.trackCount),
        songs: songs,
        front: LibraryPicture(
          playlist.cover,
          icon: CupertinoIcons.music_note_list,
        ),
        selected: selection.active ? selection.ids.contains(playlist.id) : null,
        onTap: selection.active ? (_) => selection.toggle(playlist.id) : open,
        onLongPress: selection.active
            ? null
            : (cell) => showPlaylistMenu(
                cell,
                ref,
                playlist,
                onOpen: () => open(cell),
                onSelect: () => selection.start(playlist.id),
              ),
      ),
    );
  }
}

/// A smart playlist as a pocket.
class LibrarySmartCell extends ConsumerWidget {
  const LibrarySmartCell({super.key, required this.playlist});

  final SmartPlaylist playlist;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tracks =
        ref.watch(smartTracksProvider(playlist.rules)).value ?? const <Track>[];
    void open(BuildContext cell) => pushFromCard<void>(
      cell,
      cardRadius: LibraryPocketCell.radius,
      builder: (_) => SmartPlaylistScreen(playlist: playlist),
    );
    return LibraryPocketCell(
      name: 'smart:${playlist.id}',
      title: playlist.name,
      count: songCount(tracks.length),
      songs: tracks.take(PocketMotion.covers).toList(),
      front: LibraryPocketGlyph(
        CupertinoIcons.wand_stars,
        Theme.of(context).colorScheme.secondary,
      ),
      onTap: open,
      onLongPress: (cell) =>
          showSmartPlaylistMenu(cell, ref, playlist, onOpen: () => open(cell)),
    );
  }
}

/// A playlist or a smart one as a row of a connected run.
class LibraryPlaylistRow extends ConsumerWidget {
  const LibraryPlaylistRow({super.key, required Playlist this.playlist})
    : smart = null;

  const LibraryPlaylistRow.smart({super.key, required SmartPlaylist playlist})
    : playlist = null,
      smart = playlist;

  final Playlist? playlist;
  final SmartPlaylist? smart;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void push(Widget page) =>
        Navigator.of(context)
            .push(SteadyPageRoute<void>(builder: (_) => page));
    final playlist = this.playlist;
    final smart = this.smart;
    if (smart != null) {
      final tracks = ref.watch(smartTracksProvider(smart.rules)).value;
      void open() => push(SmartPlaylistScreen(playlist: smart));
      return TrackCard(
        dense: true,
        leading: LibraryRowTile.glyph(CupertinoIcons.wand_stars),
        title: smart.name,
        subtitle: Text(tracks == null ? '' : songCount(tracks.length)),
        trailing: const RowChevron(),
        onTap: open,
        onLongPress: () =>
            showSmartPlaylistMenu(context, ref, smart, onOpen: open),
      );
    }
    void open() => push(PlaylistScreen(playlist: playlist!));
    return TrackCard(
      dense: true,
      leading: LibraryRowTile(
        child: LibraryPicture(
          playlist!.cover,
          icon: CupertinoIcons.music_note_list,
        ),
      ),
      title: playlist.name,
      subtitle: Text(songCount(playlist.trackCount)),
      trailing: const RowChevron(),
      onTap: open,
      onLongPress: () => showPlaylistMenu(context, ref, playlist, onOpen: open),
    );
  }
}
