import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../app/providers.dart';
import '../../core/app_log.dart';
import '../../core/kept_options.dart';
import '../../core/tr.dart';
import '../../third_party/mornye/artist_pictures.dart';
import '../extensions/extension_controller.dart';
import '../extensions/metadata_sources.dart';
import 'collection_actions.dart';
import 'cover_file.dart';
import 'library_options.dart';

final artistPictureStoreProvider = Provider<ArtistPictureStore>(
  (ref) => ArtistPictureStore(
    p.join(p.dirname(ref.watch(appPathsProvider).coverDir), 'artist_pictures'),
  ),
);

/// An artist's portrait, a file or a web address, and whether the listener
/// chose it.
typedef ArtistPortrait = ({String uri, bool custom});

/// The portrait of an artist in the library: the one chosen, else one found
/// by name. Without either the caller shows a cover of theirs, and the name
/// is looked up if the listener wants that.
final artistPortraitProvider = FutureProvider.autoDispose
    .family<ArtistPortrait?, String>((ref, artist) async {
      final ArtistPictureStore store;
      try {
        store = ref.watch(artistPictureStoreProvider);
      } on Object {
        // Without the app's folders, as in isolated tests.
        return null;
      }
      final wanted = ref.watch(
        keptOptionsProvider.select(
          (options) => options.of(LibraryOptions.artistPictures),
        ),
      );
      final lookup = ref.read(artistPictureLookupProvider);
      final custom = await store.customPath(artist);
      if (custom != null) return (uri: custom, custom: true);
      if (!wanted) return null;
      final found = (await store.read(artist))?.found;
      if (found != null) return (uri: found, custom: false);
      lookup.request(artist);
      return null;
    });

final artistPictureLookupProvider = Provider(ArtistPictureLookup.new);

/// Looks artists' pictures up by name, one at a time, as their rows show.
/// The name asked for last goes first, and names that scrolled far away are
/// dropped: they ask again when they show again.
class ArtistPictureLookup {
  ArtistPictureLookup(this._ref);

  /// Names kept waiting at most.
  static const kept = 40;

  /// Between two lookups, so a long list is not a burst of requests.
  static const pause = Duration(milliseconds: 300);

  /// Sources asked for one name at most: each is a request.
  static const _maxSources = 2;

  final Ref _ref;
  final _waiting = <String>[];
  bool _busy = false;

  void request(String artist) {
    _waiting
      ..remove(artist)
      ..add(artist);
    if (_waiting.length > kept) _waiting.removeAt(0);
    if (!_busy) unawaited(_run());
  }

  Future<void> _run() async {
    _busy = true;
    try {
      while (_waiting.isNotEmpty) {
        final asked = await _lookUp(_waiting.removeLast());
        if (asked) await Future<void>.delayed(pause);
      }
    } on Object catch (error) {
      // Nothing can be asked now; rows ask again when they next show.
      _waiting.clear();
      AppLog.instance.warning('Artist pictures', error);
    } finally {
      _busy = false;
    }
  }

  /// Whether a request was made. Throws when no source answered.
  Future<bool> _lookUp(String artist) async {
    final store = _ref.read(artistPictureStoreProvider);
    final record = await store.read(artist);
    if (record != null && !record.lookupDue(DateTime.now())) return false;
    final sources = _ref.read(metadataSourcesProvider).take(_maxSources);
    if (sources.isEmpty) return false;
    final channel = _ref.read(extensionChannelProvider);
    final wanted = artistKey(artist);
    var answered = false;
    Object? failure;
    String? picture;
    for (final source in sources) {
      try {
        final results = await channel.search(
          artist,
          limit: 5,
          filter: 'artists',
          providerId: source,
        );
        answered = true;
        // Only exactly the same name counts, so a namesake's spelling variant
        // or a tribute act never lends its face.
        for (final result in results) {
          if (!result.isArtist || artistKey(result.title) != wanted) continue;
          if (!result.coverUrl.startsWith('http')) continue;
          if (await isStandInPicture(result.coverUrl) == true) continue;
          picture = result.coverUrl;
          break;
        }
      } on Object catch (error) {
        failure = error;
      }
      if (picture != null) break;
    }
    if (!answered && failure != null) throw failure;
    await store.saveLookup(artist, picture);
    if (picture != null) _ref.invalidate(artistPortraitProvider(artist));
    return true;
  }
}

/// "Choose picture" and, once one is chosen, "Remove picture", for the menu
/// of [artist].
List<LibraryAction> artistPictureActions(
  BuildContext context,
  WidgetRef ref,
  String artist,
) {
  // The menu outlives the row that opened it.
  final container = ProviderScope.containerOf(context, listen: false);
  final messenger = ScaffoldMessenger.of(context);
  final chosen =
      ref.read(artistPortraitProvider(artist)).value?.custom ?? false;
  return [
    libraryAction(CupertinoIcons.photo, tr('Choose Picture'), () async {
      final picked = await FilePicker.pickFile(type: FileType.image);
      final path = picked?.path;
      if (path == null) return;
      try {
        await container
            .read(artistPictureStoreProvider)
            .setCustom(artist, path);
        container.invalidate(artistPortraitProvider(artist));
      } on Object {
        messenger.showSnackBar(
          SnackBar(content: Text(tr('Could not use this picture.'))),
        );
      }
      await FilePicker.clearTemporaryFiles();
    }),
    if (chosen)
      libraryAction(
        CupertinoIcons.clear_circled,
        tr('Remove Picture'),
        () async {
          await container.read(artistPictureStoreProvider).removeCustom(artist);
          container.invalidate(artistPortraitProvider(artist));
        },
      ),
  ];
}

/// [artist]'s portrait as a circle, over [cover] until there is one.
class ArtistPortraitCircle extends ConsumerWidget {
  const ArtistPortraitCircle({
    super.key,
    required this.artist,
    required this.size,
    required this.cover,
  });

  final String artist;
  final double size;
  final Widget cover;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final image = coverImage(
      ref.watch(artistPortraitProvider(artist)).value?.uri,
    );
    if (image == null) return cover;
    final width = (size * MediaQuery.devicePixelRatioOf(context)).round();
    return ClipOval(
      child: SizedBox.square(
        dimension: size,
        child: Image(
          image: ResizeImage(image, width: width),
          fit: BoxFit.cover,
          gaplessPlayback: true,
          excludeFromSemantics: true,
          frameBuilder: (_, child, frame, now) =>
              frame == null && !now ? cover : child,
          errorBuilder: (_, _, _) => cover,
        ),
      ),
    );
  }
}
