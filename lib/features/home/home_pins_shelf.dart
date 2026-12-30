// From Mornye (lib/screens/home_tab_pins.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune's collections and
// pages, and only as the shelf of the glass style.

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/tr.dart';
import '../../core/widgets/artwork.dart';
import '../../data/models/playlist.dart';
import '../../data/models/track.dart';
import '../../third_party/mornye/material/steady_page_route.dart';
import '../../third_party/mornye/smart_playlist.dart';
import '../../third_party/mornye/zoom_route.dart';
import '../library/collection_actions.dart';
import '../library/collection_screen.dart';
import '../library/covers.dart';
import '../library/library_tiles.dart';
import '../library/smart_playlists.dart';
import 'home_pins.dart';
import 'home_shortcuts.dart';
import 'home_shelves.dart';

/// What the listener pinned: covers that each open their page.
class HomePinsShelf extends ConsumerWidget {
  const HomePinsShelf({super.key, required this.pins});

  final List<HomePin> pins;

  @override
  Widget build(BuildContext context, WidgetRef ref) => HomeShelf(
    itemCount: pins.length,
    itemBuilder: (_, index) =>
        _PinTile(key: ValueKey(pins[index]), pin: pins[index]),
  );
}

/// A pin among the Material look's shortcuts.
class HomePinPill extends StatelessWidget {
  const HomePinPill({super.key, required this.pin, required this.more});

  final HomePin pin;

  /// Menu rows beyond the pin's own, read when the menu opens.
  final List<LibraryAction> Function(BuildContext pill) more;

  @override
  Widget build(BuildContext context) => _PinTile(pin: pin, more: more);
}

class _PinTile extends ConsumerWidget {
  const _PinTile({super.key, required this.pin, this.more});

  final HomePin pin;

  /// Set for a pill.
  final List<LibraryAction> Function(BuildContext pill)? more;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // A playlist shows under the name and cover it has now.
    final (title, about, icon, artPath) = switch (pin.kind) {
      HomePinKind.album => (
        pin.title,
        tr('Album'),
        CupertinoIcons.square_stack,
        pin.artPath,
      ),
      HomePinKind.artist => (
        pin.title,
        tr('Artist'),
        CupertinoIcons.music_mic,
        pin.artPath,
      ),
      HomePinKind.genre => (
        pin.title,
        tr('Genre'),
        CupertinoIcons.tag,
        pin.artPath,
      ),
      HomePinKind.folder => (
        pin.title,
        tr('Folder'),
        CupertinoIcons.folder,
        pin.artPath,
      ),
      HomePinKind.playlist => () {
        final playlist = _playlist(ref.watch(playlistsProvider).value);
        return (
          playlist?.name ?? pin.title,
          tr('Playlist'),
          CupertinoIcons.music_note_list,
          playlist?.cover,
        );
      }(),
      HomePinKind.smart => () {
        final playlist = _smart(ref.watch(smartPlaylistsProvider));
        return (
          playlist?.name ?? pin.title,
          tr('Smart playlist'),
          CupertinoIcons.wand_stars,
          playlist == null
              ? null
              : _firstCover(ref.watch(smartTracksProvider(playlist.rules))),
        );
      }(),
      HomePinKind.favourites => (
        pin.title,
        tr('Playlist'),
        CupertinoIcons.heart,
        ref.watch(favouritesCoverProvider) ??
            _firstCover(ref.watch(favoritesProvider)),
      ),
    };
    void menu(BuildContext tile) {
      final pins = ref.read(homePinsProvider.notifier);
      showLibraryMenu(
        tile,
        card: (artPath: artPath, title: title, subtitle: about, caption: null),
        groups: [
          [
            if (ref.read(homePinsProvider).first != pin)
              libraryAction(
                CupertinoIcons.arrow_left_to_line,
                tr('Move to front'),
                () => pins.moveToFront(pin),
              ),
            libraryAction(
              CupertinoIcons.pin_slash,
              tr('Unpin'),
              () => pins.remove(pin),
            ),
          ],
          [...?more?.call(tile)],
        ],
      );
    }

    if (more != null) {
      const size = HomePill.thumbnailSize;
      return HomePill(
        label: title,
        icon: icon,
        leading: artPath == null
            ? null
            : Artwork(
                path: artPath,
                size: size,
                radius: pin.kind == HomePinKind.artist ? size / 2 : 8,
              ),
        onTap: () => _open(context, ref),
        onMenu: menu,
      );
    }
    return HomeShelfTile(
      artPath: artPath,
      cover: artPath == null
          ? CollectionIcon(icon, size: homeCoverSize)
          : pin.kind == HomePinKind.artist
          ? Artwork(
              path: artPath,
              size: homeCoverSize,
              radius: homeCoverSize / 2,
            )
          : null,
      title: title,
      subtitle: about,
      onTap: () => _open(context, ref),
      onLongPress: menu,
    );
  }

  static String? _firstCover(AsyncValue<List<Track>> tracks) =>
      tracks.value?.map((track) => track.artPath).nonNulls.firstOrNull;

  Playlist? _playlist(List<Playlist>? playlists) =>
      playlists?.where((playlist) => '${playlist.id}' == pin.id).firstOrNull;

  SmartPlaylist? _smart(List<SmartPlaylist> playlists) =>
      playlists.where((playlist) => playlist.id == pin.id).firstOrNull;

  /// Opens what is pinned as the Library does. One that is gone says so and
  /// offers to unpin it.
  Future<void> _open(BuildContext context, WidgetRef ref) async {
    final repository = ref.read(libraryRepositoryProvider);
    final pins = ref.read(homePinsProvider.notifier);
    final Widget? page;
    if (pin.group case final group?) {
      final tracks = await repository.groupTracks(
        group,
        pin.id,
        artists: ref.read(artistGroupingProvider),
      );
      page = tracks.isEmpty
          ? null
          : GroupScreen(group: group, name: pin.id, artPath: pin.artPath);
    } else if (pin.kind == HomePinKind.playlist) {
      final playlist = _playlist(await repository.playlists());
      page = playlist == null ? null : PlaylistScreen(playlist: playlist);
    } else if (pin.kind == HomePinKind.smart) {
      final playlist = _smart(ref.read(smartPlaylistsProvider));
      page = playlist == null ? null : SmartPlaylistScreen(playlist: playlist);
    } else {
      page = const FavouritesScreen();
    }
    if (!context.mounted) return;
    if (page == null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              tr('{pin} is no longer in your Library', {'pin': pin.title}),
            ),
            action: SnackBarAction(
              label: tr('Unpin'),
              onPressed: () => pins.remove(pin),
            ),
          ),
        );
      return;
    }
    // Albums and playlists grow out of their cover.
    if (pin.kind == HomePinKind.album || pin.kind == HomePinKind.playlist) {
      await pushFromCard<void>(
        context,
        cardRadius: homeCoverRadius,
        builder: (_) => page!,
      );
    } else {
      await Navigator.of(context)
          .push(SteadyPageRoute<void>(builder: (_) => page!));
    }
  }
}
