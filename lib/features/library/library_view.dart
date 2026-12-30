import 'dart:convert';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show IconData, StringCharacters;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/audio_format.dart';
import '../../core/kept_options.dart';
import '../../core/theme/app_look.dart';
import '../../core/tr.dart';
import '../../data/models/playlist.dart';
import '../../data/models/track.dart';
import '../../data/repositories/library_repository.dart';
import 'library_options.dart';

/// The parts of the library, in the order it ships. The names are saved, so
/// renaming a value drops it from what the listener arranged.
enum LibrarySection {
  playlists('Playlists', CupertinoIcons.music_note_list),
  favourites('Favourites', CupertinoIcons.heart),
  artists('Artists', CupertinoIcons.music_mic),
  albums('Albums', CupertinoIcons.square_stack),
  tracks('Songs', CupertinoIcons.music_note),
  genres('Genres', CupertinoIcons.guitars),
  folders('Folders', CupertinoIcons.folder),
  wishlist('Wishlist', CupertinoIcons.star),
  downloads('Downloads', CupertinoIcons.arrow_down_circle);

  const LibrarySection(this._label, this.icon);

  final String _label;
  String get label => tr(_label);
  final IconData icon;
}

/// Ways the albums can be ordered.
enum AlbumSort {
  title('Title A–Z', CupertinoIcons.textformat_abc),
  titleDown('Title Z–A', CupertinoIcons.textformat_abc),
  artist('Artist A–Z', CupertinoIcons.person),
  added('Recently added', CupertinoIcons.clock),
  yearDown('Year, newest first', CupertinoIcons.calendar),
  year('Year, oldest first', CupertinoIcons.calendar),
  sizeDown('Largest first', CupertinoIcons.floppy_disk),
  size('Smallest first', CupertinoIcons.floppy_disk);

  const AlbumSort(this._label, this.icon);

  final String _label;
  String get label => tr(_label);
  final IconData icon;

  List<TrackGroupSummary> apply(List<TrackGroupSummary> albums) {
    int byName(TrackGroupSummary a, TrackGroupSummary b) =>
        a.name.toLowerCase().compareTo(b.name.toLowerCase());
    // An album without the value goes last whichever way the rest run.
    int by<T extends Comparable<Object>>(T? a, T? b, {bool down = false}) =>
        a == null || b == null
        ? (a == null ? 1 : 0) - (b == null ? 1 : 0)
        : down
        ? b.compareTo(a)
        : a.compareTo(b);
    return [...albums]..sort((a, b) {
      final order = switch (this) {
        title => 0,
        titleDown => byName(b, a),
        artist => by(a.artist?.toLowerCase(), b.artist?.toLowerCase()),
        added => by<DateTime>(a.addedAt, b.addedAt, down: true),
        yearDown => by<num>(a.year, b.year, down: true),
        year => by<num>(a.year, b.year),
        sizeDown => b.sizeBytes.compareTo(a.sizeBytes),
        size => a.sizeBytes.compareTo(b.sizeBytes),
      };
      return order == 0 ? byName(a, b) : order;
    });
  }
}

/// Ways the playlists can be ordered.
enum PlaylistSort {
  custom('Custom order', CupertinoIcons.line_horizontal_3),
  latest('Newest first', CupertinoIcons.clock),
  oldest('Oldest first', CupertinoIcons.clock),
  title('Title A–Z', CupertinoIcons.textformat_abc),
  titleDown('Title Z–A', CupertinoIcons.textformat_abc);

  const PlaylistSort(this.label, this.icon);

  final String label;
  final IconData icon;

  /// [playlists], which arrive by name. [order] is the listener's own, by
  /// id; a playlist it does not know yet goes first.
  List<Playlist> apply(List<Playlist> playlists, List<int> order) =>
      switch (this) {
        title => playlists,
        titleDown => playlists.reversed.toList(),
        latest => [
          ...playlists,
        ]..sort((a, b) => b.createdAt.compareTo(a.createdAt)),
        oldest => [
          ...playlists,
        ]..sort((a, b) => a.createdAt.compareTo(b.createdAt)),
        custom => [
          ...playlists,
        ]..sort((a, b) => order.indexOf(a.id).compareTo(order.indexOf(b.id))),
      };
}

/// Ways one playlist, or the favourites, can list its songs.
enum CollectionSort {
  custom('Custom order', CupertinoIcons.line_horizontal_3),
  title('Title A–Z', CupertinoIcons.textformat_abc),
  artist('Artist A–Z', CupertinoIcons.person),
  album('Album A–Z', CupertinoIcons.square_stack),
  latest('Recently added', CupertinoIcons.clock),
  year('Year, newest first', CupertinoIcons.calendar);

  const CollectionSort(this.label, this.icon);

  final String label;
  final IconData icon;

  List<Track> apply(List<Track> tracks) {
    int text(String a, String b) => a.toLowerCase().compareTo(b.toLowerCase());
    final compare = switch (this) {
      custom => null,
      title => (Track a, Track b) => text(a.title, b.title),
      artist => (Track a, Track b) => text(a.displayArtist, b.displayArtist),
      album => (Track a, Track b) => switch (text(
        a.displayAlbum,
        b.displayAlbum,
      )) {
        0 => (a.trackNumber ?? 0).compareTo(b.trackNumber ?? 0),
        final order => order,
      },
      latest => (Track a, Track b) => b.dateAdded.compareTo(a.dateAdded),
      year => (Track a, Track b) => (b.year ?? 0).compareTo(a.year ?? 0),
    };
    if (compare == null) return tracks;
    return [...tracks]..sort((a, b) {
      final order = compare(a, b);
      return order == 0 ? text(a.title, b.title) : order;
    });
  }
}

enum QualityFilter {
  hiRes('Hi-Res'),
  cd('CD quality'),
  lossy('Lossy');

  const QualityFilter(this.label);

  final String label;
}

enum MetadataFilter {
  complete('Complete'),
  missingAny('Missing any'),
  missingArtist('Missing artist'),
  missingAlbum('Missing album'),
  missingYear('Missing year'),
  missingGenre('Missing genre'),
  missingTrackNumber('Missing track number'),
  missingCover('Missing cover');

  const MetadataFilter(this.label);

  final String label;
}

/// Which songs, and albums, are listed. Null lets everything through.
@immutable
class LibraryFilter {
  const LibraryFilter({this.quality, this.format, this.metadata});

  final QualityFilter? quality;

  /// A codec, as the scanner names it.
  final String? format;
  final MetadataFilter? metadata;

  int get count =>
      [quality, format, metadata].where((choice) => choice != null).length;

  bool matches(Track track) {
    if (format != null && track.codec != format) return false;
    if (quality != null &&
        quality !=
            (isHiRes(track)
                ? QualityFilter.hiRes
                : isLossless(track.codec)
                ? QualityFilter.cd
                : QualityFilter.lossy)) {
      return false;
    }
    final missing = {
      if (track.artist == null) MetadataFilter.missingArtist,
      if (track.album == null) MetadataFilter.missingAlbum,
      if (track.year == null) MetadataFilter.missingYear,
      if (track.genre == null) MetadataFilter.missingGenre,
      if (track.trackNumber == null) MetadataFilter.missingTrackNumber,
      if (track.artPath == null) MetadataFilter.missingCover,
    };
    return switch (metadata) {
      null => true,
      MetadataFilter.complete => missing.isEmpty,
      MetadataFilter.missingAny => missing.isNotEmpty,
      final wanted => missing.contains(wanted),
    };
  }

  @override
  bool operator ==(Object other) =>
      other is LibraryFilter &&
      quality == other.quality &&
      format == other.format &&
      metadata == other.metadata;

  @override
  int get hashCode => Object.hash(quality, format, metadata);
}

/// How the listener left the library: its sections, sorts and filters.
@immutable
class LibraryView {
  const LibraryView({
    this.order = LibrarySection.values,
    this.hidden = const {},
    this.albumSort = AlbumSort.title,
    this.playlistSort = PlaylistSort.title,
    this.songsGrid = false,
    this.artistSongs = false,
    this.filter = const LibraryFilter(),
    this.playlistOrder = const [],
    this.collectionSorts = const {},
  });

  /// Every section, in the listener's order.
  final List<LibrarySection> order;

  /// The sections turned off.
  final Set<LibrarySection> hidden;
  final AlbumSort albumSort;
  final PlaylistSort playlistSort;

  /// Songs as covers rather than rows.
  final bool songsGrid;

  /// An artist's page lists songs rather than albums.
  final bool artistSongs;
  final LibraryFilter filter;

  /// The ids of the playlists in the listener's own order.
  final List<int> playlistOrder;

  /// How a collection lists its songs, by the collection's own key.
  final Map<String, CollectionSort> collectionSorts;

  LibraryView copyWith({
    List<LibrarySection>? order,
    Set<LibrarySection>? hidden,
    AlbumSort? albumSort,
    PlaylistSort? playlistSort,
    bool? songsGrid,
    bool? artistSongs,
    LibraryFilter? filter,
    List<int>? playlistOrder,
    Map<String, CollectionSort>? collectionSorts,
  }) => LibraryView(
    order: order ?? this.order,
    hidden: hidden ?? this.hidden,
    albumSort: albumSort ?? this.albumSort,
    playlistSort: playlistSort ?? this.playlistSort,
    songsGrid: songsGrid ?? this.songsGrid,
    artistSongs: artistSongs ?? this.artistSongs,
    filter: filter ?? this.filter,
    playlistOrder: playlistOrder ?? this.playlistOrder,
    collectionSorts: collectionSorts ?? this.collectionSorts,
  );
}

/// Keeps the [LibraryView] across launches.
class LibraryViewController extends Notifier<LibraryView> {
  static const key = 'library_view';

  /// What names playlists by id, which another device numbers differently,
  /// so it stays out of backups.
  static const _playlistsKey = 'library_view_playlists';

  @override
  LibraryView build() {
    final preferences = ref.watch(sharedPreferencesProvider);
    // Anything unreadable is left out, so a damaged value still gives a
    // usable library.
    Map<String, Object?> read(String key) {
      try {
        return switch (jsonDecode(preferences.getString(key) ?? '{}')) {
          final Map<String, Object?> map => map,
          _ => const {},
        };
      } on FormatException {
        return const {};
      }
    }

    T? named<T extends Enum>(List<T> values, Object? name) =>
        values.asNameMap()[name];
    List<Object?> list(Object? value) => value is List ? value : const [];

    final view = read(key);
    final playlists = read(_playlistsKey);
    final order = [
      for (final name in list(view['order']))
        ?named(LibrarySection.values, name),
    ];
    // One the saved order does not know, such as a new one, goes after the
    // one it follows as shipped.
    for (final section in LibrarySection.values) {
      if (order.contains(section)) continue;
      final before = section.index == 0
          ? -1
          : order.indexOf(LibrarySection.values[section.index - 1]);
      order.insert(before + 1, section);
    }
    return LibraryView(
      order: order,
      hidden: {
        for (final name in list(view['hidden']))
          ?named(LibrarySection.values, name),
      },
      albumSort: named(AlbumSort.values, view['albums']) ?? AlbumSort.title,
      playlistSort:
          named(PlaylistSort.values, view['playlists']) ?? PlaylistSort.title,
      songsGrid: view['grid'] == true,
      artistSongs: view['artistSongs'] == true,
      filter: LibraryFilter(
        quality: named(QualityFilter.values, view['quality']),
        format: view['format'] is String ? view['format']! as String : null,
        metadata: named(MetadataFilter.values, view['metadata']),
      ),
      playlistOrder: list(playlists['order']).whereType<int>().toList(),
      collectionSorts: {
        if (playlists['sorts'] case final Map<String, Object?> sorts)
          for (final MapEntry(:key, :value) in sorts.entries)
            key: ?named(CollectionSort.values, value),
      },
    );
  }

  void change(LibraryView Function(LibraryView view) edit) {
    state = edit(state);
    ref.read(sharedPreferencesProvider)
      ..setString(
        key,
        jsonEncode({
          'order': [for (final section in state.order) section.name],
          'hidden': [for (final section in state.hidden) section.name],
          'albums': state.albumSort.name,
          'playlists': state.playlistSort.name,
          'grid': state.songsGrid,
          'artistSongs': state.artistSongs,
          'quality': state.filter.quality?.name,
          'format': state.filter.format,
          'metadata': state.filter.metadata?.name,
        }),
      )
      ..setString(
        _playlistsKey,
        jsonEncode({
          'order': state.playlistOrder,
          'sorts': {
            for (final MapEntry(:key, :value) in state.collectionSorts.entries)
              key: value.name,
          },
        }),
      );
  }

  void sortCollection(String collection, CollectionSort sort) => change(
    (view) => view.copyWith(
      collectionSorts: {...view.collectionSorts, collection: sort},
    ),
  );
}

final libraryViewProvider =
    NotifierProvider<LibraryViewController, LibraryView>(
      LibraryViewController.new,
    );

/// Whether the songs show as covers rather than rows. The Material look keeps
/// its own choice, as it starts with covers.
final songsAsCoversProvider = Provider<bool>(
  (ref) => ref.watch(materialLookProvider) != null
      ? ref.watch(
          keptOptionsProvider.select(
            (options) => options.of(LibraryOptions.songsAsCovers),
          ),
        )
      : ref.watch(libraryViewProvider.select((view) => view.songsGrid)),
);

void setSongsAsCovers(WidgetRef ref, bool covers) =>
    ref.read(materialLookProvider) != null
    ? ref
          .read(keptOptionsProvider.notifier)
          .set(LibraryOptions.songsAsCovers, covers)
    : ref
          .read(libraryViewProvider.notifier)
          .change((view) => view.copyWith(songsGrid: covers));

/// The songs the filter lets through, in the chosen order.
final filteredTracksProvider = Provider<AsyncValue<List<Track>>>((ref) {
  final filter = ref.watch(libraryViewProvider.select((view) => view.filter));
  final all = ref.watch(allTracksProvider);
  return filter.count == 0
      ? all
      : all.whenData((tracks) => tracks.where(filter.matches).toList());
});

/// The albums with a song the filter lets through, in the chosen order.
final filteredAlbumsProvider = Provider<AsyncValue<List<TrackGroupSummary>>>((
  ref,
) {
  final (filter, sort) = ref.watch(
    libraryViewProvider.select((view) => (view.filter, view.albumSort)),
  );
  final albums = ref.watch(trackGroupsProvider(TrackGroup.album));
  if (filter.count == 0) return albums.whenData(sort.apply);
  final names = {
    for (final track in ref.watch(filteredTracksProvider).value ?? const [])
      track.album,
  };
  return albums.whenData(
    (albums) => sort.apply([
      for (final album in albums)
        if (names.contains(album.name)) album,
    ]),
  );
});

/// The playlists in the chosen order.
final sortedPlaylistsProvider = Provider<AsyncValue<List<Playlist>>>((ref) {
  final (sort, order) = ref.watch(
    libraryViewProvider.select(
      (view) => (view.playlistSort, view.playlistOrder),
    ),
  );
  return ref
      .watch(playlistsProvider)
      .whenData((playlists) => sort.apply(playlists, order));
});

/// The ways to order the songs, each with the direction in its name.
const List<({TrackOrder order, String label, IconData icon})> songSorts = [
  (
    order: (sort: TrackSort.title, ascending: true),
    label: 'Title A–Z',
    icon: CupertinoIcons.textformat_abc,
  ),
  (
    order: (sort: TrackSort.title, ascending: false),
    label: 'Title Z–A',
    icon: CupertinoIcons.textformat_abc,
  ),
  (
    order: (sort: TrackSort.dateAdded, ascending: false),
    label: 'Latest',
    icon: CupertinoIcons.clock,
  ),
  (
    order: (sort: TrackSort.dateAdded, ascending: true),
    label: 'Oldest',
    icon: CupertinoIcons.clock,
  ),
  (
    order: (sort: TrackSort.artist, ascending: true),
    label: 'Artist A–Z',
    icon: CupertinoIcons.person,
  ),
  (
    order: (sort: TrackSort.artist, ascending: false),
    label: 'Artist Z–A',
    icon: CupertinoIcons.person,
  ),
  (
    order: (sort: TrackSort.album, ascending: true),
    label: 'Album A–Z',
    icon: CupertinoIcons.square_stack,
  ),
  (
    order: (sort: TrackSort.album, ascending: false),
    label: 'Album Z–A',
    icon: CupertinoIcons.square_stack,
  ),
  (
    order: (sort: TrackSort.year, ascending: false),
    label: 'Year, newest first',
    icon: CupertinoIcons.calendar,
  ),
  (
    order: (sort: TrackSort.year, ascending: true),
    label: 'Year, oldest first',
    icon: CupertinoIcons.calendar,
  ),
  (
    order: (sort: TrackSort.genre, ascending: true),
    label: 'Genre A–Z',
    icon: CupertinoIcons.guitars,
  ),
  (
    order: (sort: TrackSort.genre, ascending: false),
    label: 'Genre Z–A',
    icon: CupertinoIcons.guitars,
  ),
  (
    order: (sort: TrackSort.duration, ascending: false),
    label: 'Longest first',
    icon: CupertinoIcons.timer,
  ),
  (
    order: (sort: TrackSort.duration, ascending: true),
    label: 'Shortest first',
    icon: CupertinoIcons.timer,
  ),
  (
    order: (sort: TrackSort.size, ascending: false),
    label: 'Largest first',
    icon: CupertinoIcons.floppy_disk,
  ),
  (
    order: (sort: TrackSort.size, ascending: true),
    label: 'Smallest first',
    icon: CupertinoIcons.floppy_disk,
  ),
  (
    order: (sort: TrackSort.fileName, ascending: true),
    label: 'File name A–Z',
    icon: CupertinoIcons.doc,
  ),
  (
    order: (sort: TrackSort.fileName, ascending: false),
    label: 'File name Z–A',
    icon: CupertinoIcons.doc,
  ),
];

/// The first letter of [text] for a heading over the names that share it.
String sectionLetter(String? text) {
  final first = text == null || text.trim().isEmpty
      ? '#'
      : text.trim().characters.first.toUpperCase();
  return _letter.hasMatch(first) ? first : '#';
}

final _letter = RegExp(r'\p{L}', unicode: true);

const _months = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

/// The heading [track] goes under when songs are listed by [sort], or null
/// when that order has no readable groups.
String? trackSection(Track track, TrackSort sort, DateTime now) {
  switch (sort) {
    case TrackSort.title:
      return sectionLetter(track.title);
    case TrackSort.artist:
      return sectionLetter(track.artist);
    case TrackSort.album:
      return sectionLetter(track.album);
    case TrackSort.fileName:
      return sectionLetter(track.fileName);
    case TrackSort.year:
      return track.year?.toString() ?? tr('Unknown year');
    case TrackSort.genre:
      return track.genre ?? tr('Unknown genre');
    case TrackSort.dateAdded:
      final added = track.dateAdded;
      // In UTC, where every day is as long as the next.
      final days = DateTime.utc(
        now.year,
        now.month,
        now.day,
      ).difference(DateTime.utc(added.year, added.month, added.day)).inDays;
      return switch (days) {
        <= 0 => tr('Today'),
        1 => tr('Yesterday'),
        < 7 => tr('This week'),
        _ => '${tr(_months[added.month - 1])} ${added.year}',
      };
    case TrackSort.duration || TrackSort.size:
      return null;
  }
}
