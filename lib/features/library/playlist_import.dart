import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../app/providers.dart';
import '../../core/tr.dart';
import '../../core/widgets/noc_dialog.dart';
import '../../core/widgets/pill_button.dart';
import '../../data/models/playlist.dart';
import '../../data/models/track.dart';
import '../../third_party/mornye/playlist_file.dart';
import '../lyrics/lyrics_source.dart' show decodeLyricsBytes;
import 'collection_actions.dart';
import 'playlist_dialogs.dart';
import 'song_match.dart';
import 'wishlist.dart';

/// The songs a playlist file lists, by the kind its [name] ends in.
List<ListedSong> parsePlaylistFile(String name, List<int> bytes) {
  var text = decodeLyricsBytes(bytes);
  if (text.startsWith('\ufeff')) text = text.substring(1);
  return p.extension(name).toLowerCase() == '.csv'
      ? parseCsv(text)
      : parseM3u(text);
}

/// Lets the user pick a playlist file and makes a playlist of those of its
/// songs the library has. Returns it, or null when there is none.
Future<Playlist?> importPlaylistFile(
  BuildContext context,
  WidgetRef ref,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final repository = ref.read(libraryRepositoryProvider);
  final wishlist = ref.read(wishlistProvider.notifier);
  void say(String text) => messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  // Not every phone knows these kinds of file, so any can be picked.
  final picked = await FilePicker.pickFile();
  if (picked == null) return null;
  if (!const {
    '.m3u',
    '.m3u8',
    '.csv',
  }.contains(p.extension(picked.name).toLowerCase())) {
    say(tr('Choose an M3U, M3U8 or CSV file.'));
    return null;
  }
  final songs = parsePlaylistFile(picked.name, await picked.readAsBytes());
  if (songs.isEmpty) {
    say(tr('No songs were found in that file.'));
    return null;
  }
  final matcher = SongMatcher(await repository.tracks());
  final found = <Track>[];
  final missing = <ListedSong>[];
  for (final song in songs) {
    final track = matcher.find(song);
    track == null ? missing.add(song) : found.add(track);
  }
  if (!context.mounted) return null;
  if (missing.isNotEmpty) {
    final go = await _askAboutMissing(
      context,
      found: found.length,
      missing: missing,
      onWish: () => wishlist.add([
        for (final song in missing)
          WishedSong(title: song.title, artist: song.artist, album: song.album),
      ]),
    );
    if (go != true || !context.mounted) return null;
  }
  final name = await askPlaylistName(
    context,
    initialName: p.basenameWithoutExtension(picked.name),
    creating: true,
  );
  if (name == null) return null;
  final id = await repository.createPlaylist(name);
  // A playlist holds a song once.
  final ids = {for (final track in found) track.id};
  await repository.addTracksToPlaylist(id, [...ids]);
  say(
    tr('Added {songCount} to {name}', {
      'songCount': songCount(ids.length),
      'name': name,
    }),
  );
  return (await repository.playlists())
      .where((playlist) => playlist.id == id)
      .firstOrNull;
}

/// Says which songs the library doesn't have. True to go on with the rest.
Future<bool?> _askAboutMissing(
  BuildContext context, {
  required int found,
  required List<ListedSong> missing,
  required VoidCallback onWish,
}) {
  const shown = 6;
  var wished = false;
  return showNocDialog<bool>(
    context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => NocDialogCard(
        title: found == 0
            ? tr('None of these songs are in your library')
            : tr('{found} of {songCount} found', {
                'found': found,
                'songCount': songCount(found + missing.length),
              }),
        actions: [
          if (found > 0)
            PillButton(
              label: tr('Create playlist'),
              filled: true,
              onTap: () => Navigator.of(context).pop(true),
            ),
          PillButton(
            label: wished
                ? tr('On your wishlist')
                : tr('Add missing to wishlist'),
            onTap: wished
                ? null
                : () {
                    onWish();
                    setState(() => wished = true);
                  },
          ),
          PillButton(
            label: found > 0 ? tr('Cancel') : tr('Close'),
            onTap: () => Navigator.of(context).pop(false),
          ),
        ],
        children: [
          Text(
            [
              tr('Not in your library:'),
              for (final song in missing.take(shown))
                song.artist.isEmpty
                    ? song.title
                    : '${song.title} - ${song.artist}',
              if (missing.length > shown)
                tr('and {missing} more', {'missing': missing.length - shown}),
            ].join('\n'),
          ),
        ],
      ),
    ),
  );
}
