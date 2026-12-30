// From Mornye (lib/screens/home_tab_stage.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune: its own songs,
// albums and player.

import 'dart:async';
import 'dart:math' as math;

import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/tr.dart';
import '../../core/widgets/artwork.dart';
import '../../core/widgets/song_artwork.dart';
import '../../data/models/playlist.dart';
import '../../data/models/track.dart';
import '../../data/repositories/library_repository.dart';
import '../../third_party/mornye/library_mixes.dart';
import '../../third_party/mornye/material/home_stage.dart';
import '../../third_party/mornye/material/material_layer.dart'
    hide playbackPositionProvider;
import '../../third_party/mornye/material/mini_player_handoff.dart';
import '../../third_party/mornye/material/skeletons.dart';
import '../../third_party/mornye/material/stage_layout.dart';
import '../../third_party/mornye/material/stage_songs.dart';
import '../../third_party/mornye/material/steady_page_route.dart';
import '../library/collection_actions.dart';
import '../library/collection_screen.dart';
import '../library/covers.dart';
import '../playback/now_playing_screen.dart';
import '../playback/playback_mapping.dart';
import '../search/online_results.dart';
import 'home_mixes.dart';
import 'home_pins.dart';
import 'playing_pick.dart';
import 'top_picks_shelf.dart';

/// The most pictures the stage turns through.
const _stageLimit = 12;

const _resumePick = 'resume';
const _lovedPick = 'loved';

/// How long a press waits before its button says that the songs still load.
const _patienceFor = Duration(milliseconds: 260);

/// Something the stage can show, given what the player does with it.
typedef _Choice = ({String id, StagePick Function(StageNow? now) pick});

/// Whether the song of the last session leads the stage: the player holds it
/// until something else is played.
bool stageResumes(WidgetRef ref) {
  final some = ref.watch(
    currentMediaItemProvider.select((item) => item.value != null),
  );
  // Read again with each queue.
  ref.watch(queueProvider.select((queue) => queue.value?.firstOrNull?.id));
  return some && ref.read(audioHandlerProvider).resumesSession;
}

/// Top Picks on the Material Home: the last session, the day's mixes, the
/// favourites, a few albums and what an online source puts forward as one
/// stage, or only the last session where the person turned the others off.
class HomeStageSection extends ConsumerStatefulWidget {
  const HomeStageSection({
    super.key,
    required this.padding,
    this.picks = const [],
    this.resumes = false,
    this.offersLoved = true,
    this.onFront,
  });

  final EdgeInsetsGeometry padding;
  final List<TopPick> picks;

  /// Whether the last session leads.
  final bool resumes;
  final bool offersLoved;

  /// The cover of the picture in front, which the page takes its colours
  /// from.
  final ValueChanged<String?>? onFront;

  @override
  ConsumerState<HomeStageSection> createState() => _HomeStageSectionState();
}

class _HomeStageSectionState extends ConsumerState<HomeStageSection>
    with AutomaticKeepAliveClientMixin<HomeStageSection> {
  /// The pick whose songs were asked for, and whether that takes long.
  String? _starting;
  bool _waits = false;
  Timer? _patience;

  /// What the stage showed last, for a section that folds away with it.
  List<StagePick> _shown = const [];

  /// The mix or album that plays from here, and its place.
  (int, _Choice)? _onAir;

  /// Stays while songs load, so that it can say when they are gone.
  @override
  bool get wantKeepAlive => _starting != null;

  @override
  void dispose() {
    _patience?.cancel();
    super.dispose();
  }

  Future<void> _start(
    String id,
    StageLift lift,
    Future<void> Function() play,
  ) async {
    if (_starting != null) return;
    final handoff = MiniPlayerHandoff.begin(
      context,
      source: lift.source,
      radius: lift.radius,
      cover: Builder(builder: (context) => lift.cover(context, 256)),
    );
    setState(() => _starting = id);
    updateKeepAlive();
    _patience = Timer(
      _patienceFor,
      () => setState(() => _waits = _starting != null),
    );
    var started = false;
    try {
      started = await ref.read(playingPickProvider.notifier).follow(id, play);
    } finally {
      _patience?.cancel();
      handoff?.settle(started: started);
      if (mounted) {
        setState(() {
          _starting = null;
          _waits = false;
        });
        updateKeepAlive();
      }
    }
  }

  void _toggle() {
    final handler = ref.read(audioHandlerProvider);
    unawaited(
      handler.playbackState.value.playing ? handler.pause() : handler.play(),
    );
  }

  void _open(Widget page) =>
      Navigator.of(context).push(SteadyPageRoute<void>(builder: (_) => page));

  StagePick? _resume(MediaItem? item, bool playing) {
    if (item == null) return null;
    final artist = item.artist ?? '';
    final length = item.duration ?? Duration.zero;
    final left = length - ref.read(audioHandlerProvider).position;
    final track = ref.watch(currentTrackProvider).value;
    final art = artUriToPathOrUrl(item.artUri);
    return StagePick(
      id: _resumePick,
      title: item.title,
      details: [
        if (artist.isNotEmpty) artist,
        if (!playing && left > Duration.zero)
          tr('{time} left', {'time': formatClock(left.inSeconds)}),
      ].join(', '),
      covers: [
        (context, side) => track != null && track.title == item.title
            ? SongArtwork(track, size: side, radius: 0)
            : Artwork(path: art, size: side, radius: 0),
      ],
      tint: art,
      now: StageNow(duration: length, playing: playing),
      onOpen: () => showNowPlaying(context),
      onPlay: (_) => _toggle(),
    );
  }

  /// A mix, an album or the favourites: [tracks] reads its songs, [open] its
  /// page.
  StagePick _pick({
    required String id,
    required String title,
    required String details,
    required List<StageCover> covers,
    required String? tint,
    required StageNow? now,
    required VoidCallback open,
    required Future<List<Track>> Function() tracks,
    required List<Track>? Function(WidgetRef reader) named,
    List<Track> shown = const [],
    HomePin? pin,
    bool heart = false,
  }) {
    Future<void> play([int from = 0]) async {
      final songs = await tracks();
      await ref
          .read(audioHandlerProvider)
          .playTracks(songs, initialIndex: math.min(from, songs.length));
    }

    return StagePick(
      id: id,
      title: title,
      details: details,
      covers: covers,
      tint: tint,
      heart: heart,
      loading: _waits && _starting == id,
      now: now,
      onOpen: open,
      onPlay: (lift) => now == null ? _start(id, lift, play) : _toggle(),
      songs: (reader, most) => now != null
          ? _songsOnAir(reader, most)
          : [
              for (final (index, song)
                  in (named(reader) ?? const <Track>[]).take(most).indexed)
                StageSong(
                  title: song.title,
                  artist: song.displayArtist,
                  piece: switch (shown.indexWhere(
                    (piece) => piece.artPath == song.artPath,
                  )) {
                    -1 => null,
                    final piece => piece,
                  },
                  onPlay: (lift) => _start(id, lift, () => play(index)),
                ),
            ],
      onMenu: (context, _) => showLibraryMenu(
        context,
        card: (artPath: tint, title: title, subtitle: details, caption: null),
        groups: [
          [
            libraryAction(Icons.open_in_new, tr('Open'), open),
            if (pin != null) homePinAction(this.context, ref, pin),
          ],
          ...collectionActions(this.context, ref, tracks: tracks),
        ],
      ),
    );
  }

  /// The song on air and those after it. Only [reader] is rebuilt with them.
  List<StageSong> _songsOnAir(WidgetRef reader, int most) {
    final queue = reader.watch(queueProvider).value ?? const <MediaItem>[];
    final id = reader.watch(
      currentMediaItemProvider.select((item) => item.value?.id),
    );
    final order = reader.watch(playOrderProvider).order;
    final at = order.indexWhere((i) => i < queue.length && queue[i].id == id);
    if (at < 0) return const [];
    final from = math.max(0, math.min(at, order.length - most));
    return [
      for (final index in order.skip(from).take(most))
        if (index < queue.length)
          StageSong(
            title: queue[index].title,
            artist: queue[index].artist ?? '',
            current: queue[index].id == id,
            onPlay: (_) => queue[index].id == id
                ? _toggle()
                : ref.read(audioHandlerProvider).skipToQueueItem(index),
          ),
    ];
  }

  /// One song of each album in [tracks], for a picture made of covers; the
  /// first song where none has a cover.
  static List<Track> _collage(List<Track> tracks) {
    final seen = <String>{};
    final covered = [
      for (final track in tracks)
        if (track.artPath case final art? when seen.add(art)) track,
    ];
    return (covered.isEmpty ? tracks.take(1) : covered)
        .take(stagePieces.length)
        .toList();
  }

  static List<StageCover> _covers(List<Track> picks) => [
    for (final track in picks)
      (context, side) => SongArtwork(track, size: side, radius: 0),
  ];

  StagePick _mix(LibraryMixView view, StageNow? now) {
    final (:mix, :tracks) = view;
    final picks = _collage(tracks);
    final title = libraryMixTitle(mix);
    final subtitle = libraryMixSubtitle(mix);
    final cover = picks.firstOrNull?.artPath;
    return _pick(
      id: _mixId(mix),
      title: title,
      details: subtitle.isEmpty ? tr('Made for You') : subtitle,
      covers: _covers(picks),
      tint: cover,
      now: now,
      shown: picks,
      open: () => _open(
        MixScreen(
          title: title,
          trackIds: [for (final track in tracks) track.id],
          subtitle: subtitle.isEmpty ? null : subtitle,
          artPath: cover,
        ),
      ),
      tracks: () async => tracks,
      named: (_) => tracks,
    );
  }

  StagePick _loved(StageNow? now) {
    final loved = ref.watch(favoritesProvider).value ?? const <Track>[];
    final picks = _collage(loved);
    return _pick(
      id: _lovedPick,
      title: tr('Favourites'),
      details: songCount(loved.length),
      covers: _covers(picks),
      tint: ref.watch(favouritesCoverProvider) ?? picks.firstOrNull?.artPath,
      heart: true,
      now: now,
      shown: picks,
      pin: HomePin.favourites,
      open: () => _open(const FavouritesScreen()),
      tracks: () async => loved,
      named: (_) => loved,
    );
  }

  StagePick _album(TrackGroupSummary album, StageNow? now) {
    final key = (group: TrackGroup.album, name: album.name);
    return _pick(
      id: 'album:${album.name}',
      title: album.name,
      details: album.artist ?? '',
      covers: [
        (context, side) => Artwork(path: album.artPath, size: side, radius: 0),
      ],
      tint: album.artPath,
      now: now,
      pin: HomePin.group(
        TrackGroup.album,
        album.name,
        title: album.name,
        artPath: album.artPath,
      ),
      open: () => _open(
        GroupScreen(
          group: TrackGroup.album,
          name: album.name,
          artPath: album.artPath,
        ),
      ),
      tracks: () => ref.read(groupTracksProvider(key).future),
      named: (reader) => reader.watch(groupTracksProvider(key)).value,
    );
  }

  /// A playlist or an album of an online source, which opens rather than
  /// plays: its songs are looked up there.
  StagePick _online(OnlinePick pick) {
    final item = pick.item;
    final scheme = Theme.of(context).colorScheme;
    void open() => openOnlineCollection(context, item);
    return StagePick(
      id: 'online:${item.uniqueKey}',
      title: item.title,
      details: item.artist.isNotEmpty
          ? item.artist
          : item.isPlaylist
          ? tr('Playlist')
          : tr('Album'),
      covers: [
        (context, side) => Artwork(path: item.coverUrl, size: side, radius: 0),
      ],
      tint: item.coverUrl,
      onOpen: open,
      onPlay: (_) => open(),
      action: StageAction(
        icon: Icons.arrow_forward,
        label: tr('Open'),
        color: scheme.primary,
        onColor: scheme.onPrimary,
      ),
    );
  }

  static String _mixId(LibraryMix mix) => 'mix:${mix.kind.name}:${mix.key}';

  /// Keeps the mix or album on air among [choices] where it stood, also once
  /// the mixes of a new day have taken its place.
  void _keepOnAir(List<_Choice> choices, String? playing) {
    if (playing == null || playing == _lovedPick) return;
    final at = choices.indexWhere((choice) => choice.id == playing);
    if (at >= 0) {
      _onAir = (at, choices[at]);
    } else if (_onAir case (final place, final choice)
        when choice.id == playing) {
      choices.insert(math.min(place, choices.length), choice);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final playingId = ref.watch(playingPickProvider);
    final follows = playingId != null || widget.resumes;
    final item = follows ? ref.watch(currentMediaItemProvider).value : null;
    final playing =
        follows &&
        ref.watch(
          playbackStateProvider.select((s) => s.value?.playing ?? false),
        );
    StageNow? nowOf(String id) =>
        item == null || id != playingId || id == _starting
        ? null
        : StageNow(
            song: item.title,
            artist: item.artist,
            duration: item.duration ?? Duration.zero,
            playing: playing,
          );

    final picks = [if (widget.resumes) ?_resume(item, playing)];
    final mixes = <_Choice>[
      for (final pick in widget.picks)
        if (pick case MixPick(:final view) when view.tracks.isNotEmpty)
          (id: _mixId(view.mix), pick: (now) => _mix(view, now)),
    ];
    final albums = <_Choice>[
      for (final pick in widget.picks)
        if (pick case AlbumPick(:final album))
          (id: 'album:${album.name}', pick: (now) => _album(album, now)),
    ];
    final hasLoved =
        widget.offersLoved &&
        ref.watch(
          favoritesProvider.select((loved) => loved.value?.isNotEmpty ?? false),
        );
    // One of each kind first, then the rest of them.
    final choices = <_Choice>[
      ...mixes.take(1),
      if (hasLoved) (id: _lovedPick, pick: _loved),
      ...albums.take(1),
      ...mixes.skip(1),
      ...albums.skip(1),
      for (final pick in widget.picks)
        if (pick is OnlinePick)
          (id: 'online:${pick.item.uniqueKey}', pick: (_) => _online(pick)),
    ].take(_stageLimit - picks.length).toList();
    _keepOnAir(choices, playingId);
    for (final choice in choices) {
      picks.add(choice.pick(nowOf(choice.id)));
    }
    if (picks.isNotEmpty) _shown = picks;
    return Padding(
      padding: widget.padding,
      child: RepaintBoundary(
        child: HomeStage(
          picks: _shown,
          onFront: (pick) => widget.onFront?.call(pick.tint),
        ),
      ),
    );
  }
}

/// The stage's place while the first picks of the day are read.
class HomeStageSkeleton extends StatelessWidget {
  const HomeStageSkeleton({super.key, required this.padding});

  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => Padding(
    padding: padding,
    child: ExcludeSemantics(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final form = StageForm.of(width);
          final count = form.strips.length + 1;
          return SizedBox(
            height: HomeStage.heightFor(context, width),
            child: Align(
              alignment: Alignment.topCenter,
              child: ShimmerLoading(
                child: Row(
                  spacing: StageForm.gap,
                  children: [
                    for (final place in form.places(0, count, width))
                      SkeletonBox(
                        width: place.width,
                        height: form.height,
                        borderRadius: math.min(
                          StageForm.corner,
                          place.width / 2,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    ),
  );
}
