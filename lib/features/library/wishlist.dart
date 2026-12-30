import 'dart:convert';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/tr.dart';
import '../../core/widgets/artwork.dart';
import '../../data/models/track.dart';
import '../../third_party/mornye/playlist_file.dart';
import '../settings/settings_actions.dart';
import 'collection_actions.dart';
import 'library_page.dart';
import 'library_tiles.dart';
import 'song_match.dart';

/// A song the user would like to have.
@immutable
class WishedSong {
  const WishedSong({
    required this.title,
    this.artist = '',
    this.album = '',
    this.coverUrl,
  });

  final String title, artist, album;
  final String? coverUrl;

  /// The same for the same song, however it was named.
  String get key =>
      '${normalizeMatchText(title)}|${normalizeMatchText(artist)}';

  ListedSong get listed =>
      (title: title, artist: artist, album: album, path: null);

  Map<String, Object?> toJson() => {
    'title': title,
    if (artist.isNotEmpty) 'artist': artist,
    if (album.isNotEmpty) 'album': album,
    'cover': ?coverUrl,
  };

  static WishedSong? fromJson(Object? json) => switch (json) {
    {'title': final String title} when title.isNotEmpty => WishedSong(
      title: title,
      artist: json['artist'] as String? ?? '',
      album: json['album'] as String? ?? '',
      coverUrl: json['cover'] as String?,
    ),
    _ => null,
  };
}

/// The songs the user would like to have, newest first.
class Wishlist extends Notifier<List<WishedSong>> {
  static const key = 'wishlist';

  @override
  List<WishedSong> build() {
    final saved = ref.watch(sharedPreferencesProvider).getString(key);
    try {
      return [
        for (final song in jsonDecode(saved ?? '[]') as List<Object?>)
          ?WishedSong.fromJson(song),
      ];
    } on Object {
      return const [];
    }
  }

  bool has(WishedSong song) => state.any((other) => other.key == song.key);

  /// Puts [songs] at the top, and returns how many weren't there yet.
  int add(List<WishedSong> songs) {
    final known = {for (final song in state) song.key};
    final fresh = [
      for (final song in songs)
        if (known.add(song.key)) song,
    ];
    if (fresh.isNotEmpty) _save([...fresh, ...state]);
    return fresh.length;
  }

  void remove(Iterable<WishedSong> songs) {
    final gone = {for (final song in songs) song.key};
    _save([
      for (final song in state)
        if (!gone.contains(song.key)) song,
    ]);
  }

  void _save(List<WishedSong> songs) {
    state = songs;
    ref.read(sharedPreferencesProvider).setString(key, jsonEncode(songs));
  }
}

final wishlistProvider = NotifierProvider<Wishlist, List<WishedSong>>(
  Wishlist.new,
);

/// The menu entry that puts [song] on the wishlist, or takes it off.
LibraryAction wishAction(BuildContext context, WidgetRef ref, WishedSong song) {
  final wishlist = ref.read(wishlistProvider.notifier);
  final wished = wishlist.has(song);
  return libraryAction(
    wished ? CupertinoIcons.star_slash : CupertinoIcons.star,
    wished ? tr('Remove from wishlist') : tr('Add to wishlist'),
    () {
      wished ? wishlist.remove([song]) : wishlist.add([song]);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              wished
                  ? tr('Removed from your wishlist')
                  : tr('On your wishlist: {song}', {'song': song.title}),
            ),
          ),
        );
    },
  );
}

/// The songs of the wishlist that are in the library by now, by their key.
final _ownedWishesProvider = Provider.autoDispose<Map<String, Track>>((ref) {
  final matcher = SongMatcher(
    ref.watch(allTracksProvider).value ?? const <Track>[],
  );
  return {
    for (final song in ref.watch(wishlistProvider))
      song.key: ?matcher.find(song.listed),
  };
});

/// The songs the user would like to have. A tap looks for one, or plays it
/// once the library has it.
class WishlistPage extends ConsumerWidget {
  const WishlistPage({super.key});

  Future<void> _removeOwned(
    BuildContext context,
    WidgetRef ref,
    List<WishedSong> owned,
  ) async {
    final sure = await confirmSetting(
      context,
      title: tr('Remove songs you have?'),
      message: [
        tr(
          '{count, plural, =1{1 song on your wishlist is already in your library. Only the wishlist changes. Your files stay.} other{{count} songs on your wishlist are already in your library. Only the wishlist changes. Your files stay.}}',
          {'count': owned.length},
        ),
      ],
      confirm: tr('Remove'),
    );
    if (sure) ref.read(wishlistProvider.notifier).remove(owned);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final songs = ref.watch(wishlistProvider);
    final owned = ref.watch(_ownedWishesProvider);
    final had = [
      for (final song in songs)
        if (owned.containsKey(song.key)) song,
    ];
    final wishlist = ref.read(wishlistProvider.notifier);
    final colors = Theme.of(context).colorScheme;

    return LibraryPage(
      title: tr('Wishlist'),
      actions: [
        if (had.isNotEmpty)
          (
            icon: CupertinoIcons.checkmark_seal,
            label: tr('Remove songs you have ({had})', {'had': had.length}),
            onPressed: (context) => _removeOwned(context, ref, had),
          ),
      ],
      slivers: (context) => [
        if (songs.isEmpty)
          LibraryEmpty(
            icon: CupertinoIcons.star,
            title: tr('Nothing on your wishlist'),
            message: tr(
              'Hold a song you find in Search, or open its menu, to add it '
              'here.',
            ),
          )
        else
          SliverList.builder(
            itemCount: songs.length,
            itemBuilder: (context, index) {
              final song = songs[index];
              final mine = owned[song.key];
              void search() => ref
                  .read(searchRequestProvider.notifier)
                  .open('${song.title} ${song.artist}'.trim());
              void menu(BuildContext anchor) => showLibraryMenu(
                anchor,
                card: (
                  artPath: mine?.artPath ?? song.coverUrl,
                  title: song.title,
                  subtitle: song.artist,
                  caption: song.album,
                ),
                groups: [
                  [
                    if (mine != null)
                      libraryAction(
                        CupertinoIcons.play_fill,
                        tr('Play'),
                        () => playCollection(ref, [mine]),
                      ),
                    libraryAction(
                      CupertinoIcons.search,
                      tr('Search for it'),
                      search,
                    ),
                  ],
                  [
                    libraryAction(
                      CupertinoIcons.star_slash,
                      tr('Remove from wishlist'),
                      () => wishlist.remove([song]),
                      destructive: true,
                    ),
                  ],
                ],
              );
              return CollectionRow(
                key: ValueKey(song.key),
                cover: Artwork(
                  path: mine?.artPath ?? song.coverUrl,
                  size: CollectionRow.coverSize,
                  radius: 10,
                ),
                title: song.title,
                subtitle: [
                  if (song.artist.isNotEmpty) song.artist,
                  if (mine != null) tr('In your library'),
                ].join(' · '),
                chevron: false,
                onTap: mine == null
                    ? search
                    : () => playCollection(ref, [mine]),
                onMenu: menu,
              );
            },
          ),
        if (songs.isNotEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
              child: Text(
                tr(
                  '{songCount}. A tap searches for a song. Hold '
                  'one for more.',
                  {'songCount': songCount(songs.length)},
                ),
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: colors.onSurfaceVariant),
              ),
            ),
          ),
      ],
    );
  }
}
