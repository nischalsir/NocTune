import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../data/models/playlist.dart';
import '../../data/models/track.dart';
import '../../data/repositories/library_repository.dart';
import '../../third_party/mornye/smart_playlist.dart';
import 'library_view.dart';
import 'smart_playlists.dart';

/// What the library holds that a search finds.
typedef LibraryMatches = ({
  List<Playlist> playlists,
  List<SmartPlaylist> smart,
  List<TrackGroupSummary> artists,
  List<TrackGroupSummary> albums,
  List<TrackGroupSummary> genres,
  AsyncValue<List<Track>> songs,
});

/// Most of one kind shown before the songs, which are all listed.
const _limit = 6;

/// What in the library matches [query].
LibraryMatches watchLibraryMatches(WidgetRef ref, String query) {
  final wanted = query.toLowerCase();
  List<T> named<T>(Iterable<T>? all, String Function(T item) name) => [
    ...?all
        ?.where((item) => name(item).toLowerCase().contains(wanted))
        .take(_limit),
  ];
  List<TrackGroupSummary> groups(TrackGroup group) =>
      named(ref.watch(trackGroupsProvider(group)).value, (item) => item.name);
  return (
    playlists: named(
      ref.watch(sortedPlaylistsProvider).value,
      (item) => item.name,
    ),
    smart: named(ref.watch(smartPlaylistsProvider), (item) => item.name),
    artists: groups(TrackGroup.artist),
    albums: groups(TrackGroup.album),
    genres: groups(TrackGroup.genre),
    songs: ref.watch(searchResultsProvider(query)),
  );
}
