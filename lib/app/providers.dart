import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

import '../core/kept_options.dart';
import '../data/models/playlist.dart';
import '../data/models/track.dart';
import '../data/repositories/library_repository.dart';
import '../features/library/library_options.dart';
import '../features/playback/noc_audio_handler.dart';
import '../features/playback/online_plays.dart';
import '../features/playback/play_history_recorder.dart';
import '../features/playback/playback_mapping.dart';

// ---- Services created in main() before the first frame ----

final databaseProvider = Provider<Database>(
  (ref) => throw UnimplementedError('Overridden in main()'),
);

final sharedPreferencesProvider = Provider<SharedPreferences>(
  (ref) => throw UnimplementedError('Overridden in main()'),
);

final audioHandlerProvider = Provider<NocAudioHandler>(
  (ref) => throw UnimplementedError('Overridden in main()'),
);

final playHistoryRecorderProvider = Provider<PlayHistoryRecorder>(
  (ref) => throw UnimplementedError('Overridden in main()'),
);

final onlinePlaysProvider = Provider<OnlinePlays>(
  (ref) => OnlinePlays(ref.watch(sharedPreferencesProvider)),
);

/// Where NocTune keeps its own files on this device.
typedef AppPaths = ({
  /// Cached cover art; safe to delete, rebuilt by the next scan.
  String artworkDir,

  /// Imported audio. On iOS this is the folder shown in the Files app.
  String musicDir,

  /// Pictures the user chose as covers. Unlike the artwork cache, nothing
  /// rebuilds these.
  String coverDir,
});

final appPathsProvider = Provider<AppPaths>(
  (ref) => throw UnimplementedError('Overridden in main()'),
);

// ---- Library ----

final libraryRepositoryProvider = Provider<LibraryRepository>(
  (ref) => LibraryRepository(ref.watch(databaseProvider)),
);

/// Watches the repository and re-runs the calling provider after any write.
LibraryRepository _liveRepository(Ref ref) {
  final repository = ref.watch(libraryRepositoryProvider);
  final subscription = repository.changes.listen((_) => ref.invalidateSelf());
  ref.onDispose(subscription.cancel);
  return repository;
}

/// Whose names the artists in the library are.
final artistGroupingProvider = Provider<ArtistGrouping>(
  (ref) => ref.watch(
    keptOptionsProvider.select(
      (options) =>
          options.named(LibraryOptions.artistGrouping, ArtistGrouping.values),
    ),
  ),
);

typedef TrackOrder = ({TrackSort sort, bool ascending});

/// The order of the track list, kept across launches.
class TrackOrderController extends Notifier<TrackOrder> {
  static const _sortKey = 'library_sort';
  static const _ascendingKey = 'library_sort_ascending';

  @override
  TrackOrder build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    return (
      sort:
          TrackSort.values.asNameMap()[prefs.getString(_sortKey)] ??
          TrackSort.title,
      ascending: prefs.getBool(_ascendingKey) ?? true,
    );
  }

  void set(TrackOrder order) {
    state = order;
    ref.read(sharedPreferencesProvider)
      ..setString(_sortKey, state.sort.name)
      ..setBool(_ascendingKey, state.ascending);
  }
}

final trackOrderProvider = NotifierProvider<TrackOrderController, TrackOrder>(
  TrackOrderController.new,
);

final allTracksProvider = FutureProvider<List<Track>>((ref) {
  final order = ref.watch(trackOrderProvider);
  return _liveRepository(ref)
      .tracks(sort: order.sort, ascending: order.ascending);
});

final recentlyPlayedProvider = FutureProvider<List<Track>>(
  (ref) => _liveRepository(ref).recentlyPlayed(),
);

final mostPlayedProvider = FutureProvider<List<Track>>(
  (ref) => _liveRepository(ref).mostPlayed(limit: 100),
);

/// The last songs played, from the library and online, far enough back to
/// tell the latest albums.
final playedLatelyProvider = FutureProvider<List<Track>>((ref) async {
  final online = ref.watch(onlinePlaysProvider);
  online.addListener(ref.invalidateSelf);
  ref.onDispose(() => online.removeListener(ref.invalidateSelf));
  return mergePlays(
    await _liveRepository(ref).recentlyPlayed(limit: 200),
    online.value,
  );
});

/// The tracks with these ids, given as `3,1,2`, in that order.
final tracksByIdsProvider = FutureProvider.autoDispose
    .family<List<Track>, String>(
      (ref, ids) =>
          _liveRepository(ref)
              .tracksByIds(ids.split(',').map(int.parse).toList()),
    );

/// The most played albums or artists.
final topGroupsProvider =
    FutureProvider.family<List<TrackGroupSummary>, TrackGroup>(
      (ref, group) => _liveRepository(ref).topGroups(group),
    );

final recentlyAddedProvider = FutureProvider<List<Track>>(
  (ref) => _liveRepository(ref).recentlyAdded(),
);

final favoritesProvider = FutureProvider<List<Track>>(
  (ref) => _liveRepository(ref).favorites(),
);

final libraryStatsProvider = FutureProvider<LibraryStats>(
  (ref) => _liveRepository(ref).stats(),
);

final trackGroupsProvider =
    FutureProvider.family<List<TrackGroupSummary>, TrackGroup>(
      (ref, group) =>
          _liveRepository(ref).groups(group, artists: ref.watch(artistGroupingProvider)),
    );

final groupTracksProvider =
    FutureProvider.family<List<Track>, ({TrackGroup group, String name})>(
      (ref, key) =>
          _liveRepository(ref)
              .groupTracks(key.group, key.name, artists: ref.watch(artistGroupingProvider)),
    );

final playlistsProvider = FutureProvider<List<Playlist>>(
  (ref) => _liveRepository(ref).playlists(),
);

final playlistTracksProvider = FutureProvider.family<List<Track>, int>(
  (ref, playlistId) => _liveRepository(ref).playlistTracks(playlistId),
);

final duplicatesProvider = FutureProvider<List<List<Track>>>(
  (ref) => _liveRepository(ref).duplicates(),
);

final searchResultsProvider = FutureProvider.family<List<Track>, String>(
  (ref, query) => _liveRepository(ref).search(query),
);

// ---- Playback ----

/// The places in the queue in the order they play, and how far along it the
/// current track is. Shuffled, that is the player's own order.
final playOrderProvider = Provider<({List<int> order, int at})>((ref) {
  // The queue itself, not only its length: a shuffled song can be given
  // another turn.
  final count = ref.watch(queueProvider).value?.length ?? 0;
  final (current, shuffled) = ref.watch(
    playbackStateProvider.select(
      (state) => (
        state.value?.queueIndex ?? -1,
        (state.value?.shuffleMode ?? AudioServiceShuffleMode.none) !=
            AudioServiceShuffleMode.none,
      ),
    ),
  );
  final order = shuffled
      ? [
          for (final index in ref.watch(audioHandlerProvider).playOrder)
            if (index < count) index,
        ]
      : [for (var index = 0; index < count; index++) index];
  return (order: order, at: order.indexOf(current));
});

final playbackStateProvider = StreamProvider<PlaybackState>(
  (ref) => ref.watch(audioHandlerProvider).playbackState,
);

final currentMediaItemProvider = StreamProvider<MediaItem?>((ref) {
  MediaItem? last;
  return ref.watch(audioHandlerProvider).mediaItem.map((item) {
    // Items are equal when their ids are, so a new title, length or cover of
    // the playing song would go unnoticed.
    if (item == last && !identical(item, last)) {
      scheduleMicrotask(() {
        if (ref.mounted) ref.notifyListeners();
      });
    }
    return last = item;
  });
});

/// Library id of the track loaded in the player, if any.
final currentTrackIdProvider = Provider<int?>(
  (ref) =>
      ref.watch(currentMediaItemProvider).value?.extras?[kTrackIdExtra] as int?,
);

/// The library's record of the track loaded in the player: its favourite
/// state, audio format and so on. Falls back to the playing [MediaItem]
/// for online streaming tracks (`id == 0`).
final currentTrackProvider = FutureProvider<Track?>((ref) async {
  final id = ref.watch(currentTrackIdProvider);
  final item = ref.watch(currentMediaItemProvider).value;
  if (id == null || id == 0) {
    if (item != null) return mediaItemToTrack(item);
    return null;
  }
  return _liveRepository(ref).trackById(id);
});

final queueProvider = StreamProvider<List<MediaItem>>(
  (ref) => ref.watch(audioHandlerProvider).queue,
);

final playbackPositionProvider = StreamProvider<Duration>(
  (ref) => ref.watch(audioHandlerProvider).positionStream,
);

/// The position at a finer grain, for the lyrics highlight. Only listened
/// to while lyrics are on screen.
final lyricsPositionProvider = StreamProvider.autoDispose<Duration>(
  (ref) => ref.watch(audioHandlerProvider).precisePositionStream,
);

final playbackErrorProvider = StreamProvider<String>(
  (ref) => ref.watch(audioHandlerProvider).errors,
);

/// An album's or an artist's page asked for from the player, which sits
/// above the tabs those pages open in.
typedef GroupRequest = ({TrackGroup group, String name, String? artPath});

class OpenGroupController extends Notifier<GroupRequest?> {
  @override
  GroupRequest? build() => null;

  void open(GroupRequest request) => state = request;

  // The same page can be asked for twice.
  @override
  bool updateShouldNotify(GroupRequest? previous, GroupRequest? next) => true;
}

final openGroupProvider = NotifierProvider<OpenGroupController, GroupRequest?>(
  OpenGroupController.new,
);

/// Asks the shell to show the Library, from a page over the tabs.
class LibraryRequestController extends Notifier<int> {
  @override
  int build() => 0;

  void open() => state++;
}

final libraryRequestProvider = NotifierProvider<LibraryRequestController, int>(
  LibraryRequestController.new,
);

/// Asks the shell to look for something in Search.
class SearchRequestController extends Notifier<String?> {
  @override
  String? build() => null;

  void open(String query) => state = query;

  // The same thing can be looked for twice.
  @override
  bool updateShouldNotify(String? previous, String? next) => true;
}

final searchRequestProvider =
    NotifierProvider<SearchRequestController, String?>(
      SearchRequestController.new,
    );
