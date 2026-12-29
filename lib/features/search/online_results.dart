import 'dart:async';

import 'package:flutter/cupertino.dart'
    show CupertinoActivityIndicator, CupertinoButton, CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/format.dart';
import '../../core/widgets/artwork.dart';
import '../../core/widgets/cover_surface.dart';
import '../../core/widgets/play_pause_icon.dart';
import '../../data/models/track.dart';
import '../../third_party/mornye/action_button.dart';
import '../../third_party/mornye/collection_artwork.dart';
import '../../third_party/mornye/search_rows.dart';
import '../extensions/download_format_picker.dart';
import '../extensions/extension_actions.dart';
import '../extensions/extension_controller.dart';
import '../extensions/extension_models.dart';
import '../home/home_shelves.dart';
import '../home/taste_artists_shelf.dart';
import '../library/collection_actions.dart';
import '../library/collection_related.dart';
import '../library/collection_screen.dart';
import '../library/cover_viewer.dart';
import '../library/library_page.dart';
import '../library/share.dart';
import '../library/song_rows.dart';
import '../library/track_menu.dart';
import '../library/wishlist.dart';
import '../playback/playback_mapping.dart';

/// The library's songs by file and by name, to tell which of the songs found
/// online are already in it.
final _ownedProvider =
    Provider.autoDispose<
      ({Map<String, Track> byFile, Map<String, Track> byName})
    >((ref) {
      final byFile = <String, Track>{};
      final byName = <String, Track>{};
      for (final track in ref.watch(allTracksProvider).value ?? <Track>[]) {
        byFile[track.uri] = track;
        byName.putIfAbsent(_name(track.title, track.artist), () => track);
      }
      return (byFile: byFile, byName: byName);
    });

String _name(String title, String? artist) =>
    '$title\n${artist ?? ''}'.toLowerCase();

/// The library's copy of [result], if there is one in [owned].
Track? _ownedBy(
  ({Map<String, Track> byFile, Map<String, Track> byName}) owned,
  WidgetRef ref,
  ExtensionTrackResult result,
) =>
    owned.byFile[ref
        .read(extensionControllerProvider)
        .downloadedPaths[result.uniqueKey]] ??
    owned.byName[_name(result.title, result.artist)];

String _by(ExtensionTrackResult result) =>
    result.artist.isNotEmpty ? result.artist : result.providerName;

String? _coverOf(String url) => url.startsWith('http') ? url : null;

void _say(BuildContext context, String message) => ScaffoldMessenger.of(context)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(message)));

void openOnlineCollection(BuildContext context, ExtensionTrackResult result) =>
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => result.isArtist
            ? OnlineArtistPage(artist: result)
            : OnlineAlbumPage(album: result),
      ),
    );

/// The cover of a song, with a play or pause sign over the one in the player.
class ResultCover extends StatelessWidget {
  const ResultCover({
    super.key,
    required this.path,
    this.round = false,
    this.current = false,
    this.playing = false,
  });

  final String? path;
  final bool round;
  final bool current;
  final bool playing;

  @override
  Widget build(BuildContext context) {
    const size = MornyeResultRow.coverSize;
    final radius = round ? size / 2 : MornyeResultRow.coverRadius;
    final colors = Theme.of(context).colorScheme;
    final cover = path == null
        // Lighter than the usual empty cover, which is the card's colour.
        ? Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              color: colors.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(radius),
            ),
            child: Icon(
              round ? CupertinoIcons.person_fill : CupertinoIcons.music_note,
              size: 24,
              color: colors.onSurfaceVariant,
            ),
          )
        : Artwork(path: path, size: size, radius: radius);
    if (!current) return cover;
    return Stack(
      alignment: Alignment.center,
      children: [
        cover,
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.4),
              borderRadius: BorderRadius.circular(radius),
            ),
          ),
        ),
        PlayPauseIcon(playing: playing, size: 26, color: Colors.white),
      ],
    );
  }
}

/// The button at the end of a row that opens its menu.
class ResultMenuButton extends StatelessWidget {
  const ResultMenuButton({super.key, required this.title, required this.onTap});

  final String title;
  final ValueChanged<BuildContext> onTap;

  @override
  Widget build(BuildContext context) => _RowButton(
    label: 'More for $title',
    icon: CupertinoIcons.ellipsis,
    onTap: onTap,
  );
}

class _RowButton extends StatelessWidget {
  const _RowButton({
    super.key,
    required this.label,
    required this.icon,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final ValueChanged<BuildContext> onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: label,
    child: Builder(
      builder: (button) => CupertinoButton(
        padding: EdgeInsets.zero,
        minimumSize: const Size.square(40),
        onPressed: () => onTap(button),
        child: Icon(
          icon,
          size: 19,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    ),
  );
}

/// An album, playlist or artist found online.
class OnlineCollectionRow extends StatelessWidget {
  const OnlineCollectionRow({super.key, required this.result, this.onOpened});

  final ExtensionTrackResult result;
  final VoidCallback? onOpened;

  @override
  Widget build(BuildContext context) => MornyeResultRow(
    cover: ResultCover(path: _coverOf(result.coverUrl), round: result.isArtist),
    title: result.title,
    subtitle: [
      if (result.isArtist)
        'Artist'
      else ...[
        result.isPlaylist ? 'Playlist' : 'Album',
        if (result.artist.isNotEmpty) result.artist,
      ],
      if (result.providerName.isNotEmpty) result.providerName,
    ].join(' · '),
    onTap: () {
      onOpened?.call();
      openOnlineCollection(context, result);
    },
  );
}

/// A song found online: a tap plays it with [queue] after it, or pauses it
/// while it is the one playing.
class OnlineSongRow extends ConsumerWidget {
  const OnlineSongRow({
    super.key,
    required this.result,
    required this.queue,
    this.onPlayed,
    this.number,
    this.margin = 12,
    this.showSource = true,
  });

  final ExtensionTrackResult result;
  final List<ExtensionTrackResult> queue;

  /// Told when the song is played, queued or downloaded.
  final VoidCallback? onPlayed;

  /// Shown in place of the cover, on an album's page.
  final int? number;
  final double margin;

  /// Names the source after the artist, where the page does not.
  final bool showSource;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = Theme.of(context).colorScheme;
    final (downloading, savedPath) = ref.watch(
      extensionControllerProvider.select(
        (state) => (
          state.downloadingKeys.contains(result.uniqueKey),
          state.downloadedPaths[result.uniqueKey],
        ),
      ),
    );
    final local = _ownedBy(ref.watch(_ownedProvider), ref, result);
    final current = ref.watch(
      currentMediaItemProvider.select((item) {
        final playing = item.value;
        return playing != null &&
            (playing.id == local?.uri ||
                _name(playing.title, playing.artist) ==
                    _name(result.title, _by(result)));
      }),
    );
    final playing =
        current &&
        ref.watch(
          playbackStateProvider.select(
            (state) => state.value?.playing ?? false,
          ),
        );

    void play() {
      onPlayed?.call();
      if (current) {
        final handler = ref.read(audioHandlerProvider);
        playing ? handler.pause() : handler.play();
        return;
      }
      playOnlineExtensionTrack(context, ref, result, queue: queue);
    }

    void menu(BuildContext anchor, {required bool button}) =>
        showOnlineSongMenu(
          anchor,
          ref,
          result,
          button: button,
          onPlayed: onPlayed,
        );

    final number = this.number;
    return MornyeResultRow(
      margin: margin,
      cover: number == null
          ? ResultCover(
              path: local?.artPath ?? _coverOf(result.coverUrl),
              current: current,
              playing: playing,
            )
          : SizedBox(
              width: 24,
              child: Center(
                child: current
                    ? PlayPauseIcon(
                        playing: playing,
                        size: 18,
                        color: colors.primary,
                      )
                    : Text(
                        '$number',
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.visible,
                        style: Theme.of(context).textTheme.bodyMedium
                            ?.copyWith(color: colors.onSurfaceVariant),
                      ),
              ),
            ),
      title: result.title,
      subtitle: [
        _by(result),
        // An album's page names the source once, at its top.
        if (number == null &&
            showSource &&
            result.artist.isNotEmpty &&
            result.providerName.isNotEmpty)
          result.providerName,
      ].join(' · '),
      current: current,
      onTap: play,
      onHold: (row) => menu(row, button: false),
      actions: [
        if (downloading)
          Tooltip(
            message: 'Downloading ${result.title}',
            child: const SizedBox.square(
              dimension: 40,
              child: CupertinoActivityIndicator(radius: 9),
            ),
          )
        else if (local != null || savedPath != null)
          Tooltip(
            message: 'In your library',
            child: SizedBox.square(
              dimension: 40,
              child: Icon(
                CupertinoIcons.checkmark_circle_fill,
                size: 19,
                color: colors.primary,
              ),
            ),
          )
        else
          _RowButton(
            key: ValueKey('download-ext-${result.uniqueKey}'),
            label: 'Download ${result.title}',
            icon: CupertinoIcons.arrow_down_circle,
            onTap: (_) {
              onPlayed?.call();
              downloadSuggestedTrack(context, ref, result);
            },
          ),
        ResultMenuButton(
          title: result.title,
          onTap: (anchor) => menu(anchor, button: true),
        ),
      ],
    );
  }
}

/// What can be done with [result]: all a song of the library has once it is in
/// it. Favourites and playlists hold the library's songs, so before that they
/// wait for a download.
Future<void> showOnlineSongMenu(
  BuildContext context,
  WidgetRef ref,
  ExtensionTrackResult result, {
  bool button = false,
  VoidCallback? onPlayed,
}) {
  final local = _ownedBy(ref.read(_ownedProvider), ref, result);
  if (local != null) return showTrackMenu(context, ref, local, button: button);
  final handler = ref.read(audioHandlerProvider);
  final downloads = ref.read(extensionControllerProvider);
  ExtensionTrackResult? linked(String key, String type, String title) {
    final id = result.raw[key];
    if (id is! String || id.isEmpty || title.isEmpty) return null;
    return ExtensionTrackResult(
      id: id,
      title: title,
      artist: result.artist,
      coverUrl: type == 'album' ? result.coverUrl : '',
      providerId: result.providerId,
      providerName: result.providerName,
      itemType: type,
    );
  }

  final album = linked('album_id', 'album', result.album);
  final artist = linked('artist_id', 'artist', result.artist);
  return showLibraryMenu(
    context,
    card: button
        ? null
        : (
            artPath: _coverOf(result.coverUrl),
            title: result.title,
            subtitle: _by(result),
            caption: result.album,
          ),
    groups: [
      [
        libraryAction(CupertinoIcons.text_insert, 'Play next', () {
          onPlayed?.call();
          handler.playNext(onlineTrackOf(ref, result));
          _say(context, 'Playing next: ${result.title}');
        }),
        libraryAction(CupertinoIcons.text_append, 'Add to queue', () {
          onPlayed?.call();
          handler.addQueueItem(mediaItemFromTrack(onlineTrackOf(ref, result)));
          _say(context, 'Added to queue: ${result.title}');
        }),
      ],
      [
        if (!downloads.downloadedPaths.containsKey(result.uniqueKey) &&
            !downloads.downloadingKeys.contains(result.uniqueKey))
          libraryAction(CupertinoIcons.arrow_down_circle, 'Download', () {
            onPlayed?.call();
            downloadSuggestedTrack(context, ref, result);
          }),
        wishAction(
          context,
          ref,
          WishedSong(
            title: result.title,
            artist: result.artist,
            album: result.album,
            coverUrl: _coverOf(result.coverUrl),
          ),
        ),
        if (_coverOf(result.coverUrl) case final cover?)
          libraryAction(
            CupertinoIcons.photo,
            'View cover',
            () => openCoverViewer(
              context,
              cover: cover,
              title: result.title,
              artist: result.artist,
            ),
          ),
      ],
      [
        if (album != null)
          libraryAction(
            CupertinoIcons.square_stack,
            'Go to album',
            () => openOnlineCollection(context, album),
            detail: album.title,
          ),
        if (artist != null)
          libraryAction(
            CupertinoIcons.music_mic,
            'Go to artist',
            () => openOnlineCollection(context, artist),
            detail: artist.title,
          ),
      ],
    ],
  );
}

/// Plays [tracks] from the first of them, or mixed.
void _playOnline(
  BuildContext context,
  WidgetRef ref,
  List<ExtensionTrackResult> tracks, {
  bool shuffled = false,
}) {
  final queue = shuffled ? ([...tracks]..shuffle()) : tracks;
  unawaited(playOnlineExtensionTrack(context, ref, queue.first, queue: queue));
}

/// The page both kinds of online collection are drawn on: its header, and
/// what [slivers] lists once [load] has answered.
class _OnlinePage<T extends Object> extends ConsumerStatefulWidget {
  const _OnlinePage({
    super.key,
    required this.result,
    required this.load,
    required this.header,
    required this.tracks,
    required this.slivers,
    required this.end,
    this.buttons,
  });

  final ExtensionTrackResult result;
  final Future<T?> Function() load;

  /// The name, cover, artist and extra details to show, before and after
  /// the answer is there.
  final ({String title, String cover, String? artist, List<String> details})
  Function(T? loaded)
  header;

  /// What Play and the menu are about.
  final List<ExtensionTrackResult> Function(T loaded) tracks;
  final List<Widget> Function(T loaded) slivers;

  /// The button after Play.
  final Widget Function(T loaded)? end;

  /// Stand in place of all the buttons, given what plays the songs.
  final List<Widget> Function(T loaded, void Function({bool shuffled}) play)?
  buttons;

  @override
  ConsumerState<_OnlinePage<T>> createState() => _OnlinePageState<T>();
}

class _OnlinePageState<T extends Object> extends ConsumerState<_OnlinePage<T>> {
  T? _loaded;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    String? error;
    T? loaded;
    try {
      loaded = await widget.load();
      if (loaded == null) {
        error = '${widget.result.providerName} did not answer.';
      }
    } on Object catch (e) {
      error = extensionError(e);
    }
    if (mounted) {
      setState(() {
        _loaded = loaded;
        _error = error;
      });
    }
  }

  void _retry() {
    setState(() => _error = null);
    unawaited(_load());
  }

  @override
  Widget build(BuildContext context) {
    final loaded = _loaded;
    final (:title, :cover, :artist, :details) = widget.header(loaded);
    final tracks = loaded == null
        ? const <ExtensionTrackResult>[]
        : widget.tracks(loaded);
    final coverSize = (MediaQuery.sizeOf(context).width * 0.65).clamp(
      140.0,
      280.0,
    );
    // A playlist's picture fills the top of its page, as a mix's do. An
    // artist's page keeps the app's own colours.
    final playlist = widget.result.isPlaylist;
    void play({bool shuffled = false}) =>
        _playOnline(context, ref, tracks, shuffled: shuffled);
    final top = CollectionHeader(
      title: title,
      artwork: playlist ? [_coverOf(cover)] : null,
      cover: _coverOf(cover),
      coverSize: coverSize,
      roundCover: widget.result.isArtist,
      artist: artist,
      details: [
        ...details,
        if (widget.result.providerName.isNotEmpty) widget.result.providerName,
      ].join(' · '),
      onShuffle: () => play(shuffled: true),
      onPlay: tracks.isEmpty ? null : play,
      end: loaded == null ? null : widget.end?.call(loaded),
      buttons: loaded == null ? null : widget.buttons?.call(loaded, play),
    );
    final page = LibraryPage(
      title: title,
      largeTitle: false,
      titleAt: playlist
          ? fullArtworkTitleTop(context) -
                MediaQuery.paddingOf(context).top -
                LibraryPage.barHeight
          : coverSize + 62,
      artwork: playlist ? top : null,
      actions: [
        if (tracks.isNotEmpty && !widget.result.isArtist)
          (
            icon: CupertinoIcons.share,
            label: 'Share',
            onPressed: (button) => sharePlaylist(
              button,
              name: title,
              tracks: [for (final track in tracks) onlineTrackOf(ref, track)],
            ),
          ),
        if (tracks.isNotEmpty)
          (
            icon: CupertinoIcons.ellipsis,
            label: 'Options',
            onPressed: (button) => showLibraryMenu(
              button,
              groups: [
                [
                  libraryAction(
                    CupertinoIcons.text_insert,
                    'Play next',
                    () => playCollectionNext(context, ref, [
                      for (final track in tracks) onlineTrackOf(ref, track),
                    ]),
                  ),
                  libraryAction(
                    CupertinoIcons.text_append,
                    'Add to queue',
                    () => queueCollection(context, ref, [
                      for (final track in tracks) onlineTrackOf(ref, track),
                    ]),
                  ),
                ],
              ],
            ),
          ),
      ],
      slivers: (context) => [
        if (!playlist) SliverToBoxAdapter(child: top),
        if (_error case final error?)
          SliverToBoxAdapter(
            child: MornyeSearchError(
              title: "Couldn't load this ${widget.result.itemType}",
              message: error,
              onRetry: _retry,
            ),
          )
        else if (loaded == null)
          SliverToBoxAdapter(
            child: MornyeSearchSkeleton(label: 'Loading $title'),
          )
        else
          ...widget.slivers(loaded),
      ],
    );
    return widget.result.isArtist
        ? page
        : CoverSurface(cover: _coverOf(cover), child: page);
  }
}

/// An album or playlist found online and its songs, which can be downloaded
/// together.
class OnlineAlbumPage extends ConsumerStatefulWidget {
  const OnlineAlbumPage({super.key, required this.album});

  final ExtensionTrackResult album;

  @override
  ConsumerState<OnlineAlbumPage> createState() => _OnlineAlbumPageState();
}

class _OnlineAlbumPageState extends ConsumerState<OnlineAlbumPage> {
  bool _downloading = false;

  Future<void> _downloadAll(ExtensionAlbumDetails album) async {
    final selection = await showExtensionDownloadPicker(
      context,
      ref,
      title: album.name.isNotEmpty ? album.name : widget.album.title,
      artist: album.artist.isNotEmpty ? album.artist : widget.album.artist,
      coverUrl: album.coverUrl.isNotEmpty
          ? album.coverUrl
          : widget.album.coverUrl,
      recommendedProviderId: widget.album.providerId,
    );
    if (selection == null || !mounted) return;
    setState(() => _downloading = true);
    var downloaded = 0;
    Object? problem;
    for (final track in album.tracks) {
      if (!mounted) return;
      try {
        final path = await ref
            .read(extensionControllerProvider.notifier)
            .downloadTrack(
              track,
              providerId: selection.providerId,
              quality: selection.qualityId,
            );
        if (path != null) downloaded++;
      } on Object catch (error) {
        // On with the songs that are left.
        problem = error;
      }
    }
    if (!mounted) return;
    setState(() => _downloading = false);
    _say(
      context,
      downloaded == 0 && problem != null
          ? 'Download failed: ${extensionError(problem)}'
          : 'Downloaded $downloaded of ${album.tracks.length} tracks to '
                'library.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final album = widget.album;
    return _OnlinePage<ExtensionAlbumDetails>(
      result: album,
      load: () {
        final channel = ref.read(extensionChannelProvider);
        return album.isPlaylist
            ? channel.getPlaylist(
                providerId: album.providerId,
                playlistId: album.id,
              )
            : channel.getAlbum(providerId: album.providerId, albumId: album.id);
      },
      tracks: (loaded) => loaded.tracks,
      header: (loaded) {
        final artist = loaded?.artist ?? '';
        final length = (loaded?.tracks ?? const []).fold(
          Duration.zero,
          (total, track) => total + track.duration,
        );
        return (
          title: loaded == null || loaded.name.isEmpty
              ? album.title
              : loaded.name,
          cover: loaded == null || loaded.coverUrl.isEmpty
              ? album.coverUrl
              : loaded.coverUrl,
          artist: album.isPlaylist
              ? null
              : artist.isNotEmpty
              ? artist
              : album.artist.isNotEmpty
              ? album.artist
              : null,
          details: [
            if (loaded != null) songCount(loaded.tracks.length),
            if (length > Duration.zero) formatLongDuration(length),
          ],
        );
      },
      end: (loaded) => _downloading
          ? const Tooltip(
              message: 'Downloading…',
              child: SizedBox.square(
                dimension: 48,
                child: CupertinoActivityIndicator(),
              ),
            )
          : CollectionRoundButton(
              icon: CupertinoIcons.arrow_down_to_line,
              label: 'Download album',
              onPressed: () => _downloadAll(loaded),
            ),
      buttons: !album.isPlaylist
          ? null
          : (loaded, play) => [
              CollectionRoundButton(
                icon: CupertinoIcons.play_fill,
                label: 'Play',
                onPressed: play,
              ),
              CollectionPill(
                icon: CupertinoIcons.arrow_down_circle_fill,
                label: _downloading ? 'Downloading…' : 'Download',
                kind: MornyeActionKind.tonal,
                onPressed: _downloading ? null : () => _downloadAll(loaded),
              ),
              CollectionRoundButton(
                icon: CupertinoIcons.shuffle,
                label: 'Shuffle',
                onPressed: () => play(shuffled: true),
              ),
            ],
      slivers: (loaded) {
        final tracks = loaded.tracks;
        if (tracks.isEmpty) {
          return [
            LibraryEmpty(
              icon: CupertinoIcons.music_note,
              title: 'No songs',
              message: 'This ${album.itemType} came back empty.',
            ),
          ];
        }
        final artistId = tracks.first.raw['artist_id'];
        final artist = loaded.artist.isNotEmpty ? loaded.artist : album.artist;
        return [
          SliverList.builder(
            itemCount: tracks.length,
            itemBuilder: (context, index) => DividedRow(
              numbered: !album.isPlaylist,
              child: OnlineSongRow(
                result: tracks[index],
                queue: tracks,
                number: album.isPlaylist ? null : index + 1,
                margin: homeInset,
                showSource: false,
              ),
            ),
          ),
          CollectionFooter(
            released: album.isPlaylist ? null : loaded.releaseDate,
            lengths: [for (final track in tracks) track.duration],
          ),
          CollectionEndSliver(
            builder: (_) => [
              CollectionSuggestionsSliver(
                collection: 'online:${album.uniqueKey}',
                tracks: [
                  for (final track in tracks) onlineSuggestionSeed(track),
                ],
                source: album.providerId,
              ),
              if (!album.isPlaylist &&
                  artistId is String &&
                  artistId.isNotEmpty &&
                  artist.isNotEmpty)
                OnlineAlbumShelves(
                  album: album,
                  artistId: artistId,
                  artist: artist,
                ),
            ],
          ),
        ];
      },
    );
  }
}

/// An artist found online: their best known songs, and their albums.
class OnlineArtistPage extends ConsumerWidget {
  const OnlineArtistPage({super.key, required this.artist});

  final ExtensionTrackResult artist;

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      _OnlinePage<ExtensionArtistDetails>(
        result: artist,
        load: () => ref
            .read(extensionChannelProvider)
            .getArtist(providerId: artist.providerId, artistId: artist.id),
        tracks: (loaded) => loaded.topTracks,
        header: (loaded) => (
          title: loaded == null || loaded.name.isEmpty
              ? artist.title
              : loaded.name,
          cover: loaded == null || loaded.coverUrl.isEmpty
              ? artist.coverUrl
              : loaded.coverUrl,
          artist: null,
          details: const [],
        ),
        end: null,
        slivers: (loaded) => [
          if (loaded.topTracks.isEmpty && loaded.albums.isEmpty)
            const LibraryEmpty(
              icon: CupertinoIcons.music_mic,
              title: 'Nothing here',
              message: 'No songs or albums were found for this artist.',
            ),
          if (loaded.topTracks.isNotEmpty) ...[
            const SliverToBoxAdapter(child: MornyeResultHeading('Top songs')),
            SliverList.builder(
              itemCount: loaded.topTracks.length,
              itemBuilder: (context, index) => OnlineSongRow(
                result: loaded.topTracks[index],
                queue: loaded.topTracks,
                margin: homeInset,
              ),
            ),
          ],
          if (loaded.albums.isNotEmpty) ...[
            const SliverToBoxAdapter(child: MornyeResultHeading('Albums')),
            const SliverToBoxAdapter(child: SizedBox(height: 8)),
            SliverToBoxAdapter(
              child: HomeShelf(
                itemCount: loaded.albums.length,
                itemBuilder: (context, index) {
                  final album = loaded.albums[index];
                  return HomeShelfTile(
                    artPath: _coverOf(album.coverUrl),
                    title: album.title,
                    subtitle: album.releaseDate.split('-').first,
                    onTap: () => openOnlineCollection(context, album),
                  );
                },
              ),
            ),
          ],
        ],
      );
}
