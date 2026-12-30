import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models/track.dart';
import '../../third_party/mornye/playlist_file.dart';
import 'extension_channel.dart';
import 'extension_controller.dart';
import 'extension_models.dart';

/// The extensions that can be asked about songs, albums and artists, in the
/// order they are asked.
final metadataSourcesProvider = Provider<List<String>>((ref) {
  final extensions = ref.watch(
    extensionControllerProvider.select((state) => state.extensions),
  );
  return [
    for (final extension in extensions)
      if (extension.enabled &&
          (extension.hasMetadataProvider || extension.hasCustomSearch))
        extension.id,
  ];
});

/// Asks the extensions about what is in the library.
class MetadataLookup {
  const MetadataLookup(this.sources, this.channel);

  final List<String> sources;
  final ExtensionChannel channel;

  /// What the sources know about [track]: the first that has a song of that
  /// name by that artist and about that length. Null when none does; throws
  /// when none of them answered.
  Future<ExtensionTrackResult?> song(Track track) async {
    final title = normalizeMatchText(track.title);
    final artist = normalizeMatchText(track.artist ?? '');
    if (title.isEmpty || artist.isEmpty) return null;
    var answered = false;
    Object? failure;
    for (final source in sources) {
      final List<ExtensionTrackResult> results;
      try {
        results = await channel.search(
          '${track.title} ${track.artist}',
          limit: 10,
          filter: 'tracks',
          providerId: source,
        );
      } on Object catch (error) {
        failure = error;
        continue;
      }
      answered = true;
      final fitting = [
        for (final result in results)
          if (result.isTrack &&
              normalizeMatchText(result.title) == title &&
              _shareWords(normalizeMatchText(result.artist), artist) &&
              _aboutAsLong(result.duration, track.duration))
            result,
      ];
      if (fitting.isEmpty) continue;
      // The one from the album the song says it is on, if there is one.
      final album = normalizeMatchText(track.album ?? '');
      return fitting.firstWhere(
        (result) => normalizeMatchText(result.album) == album,
        orElse: () => fitting.first,
      );
    }
    if (!answered && failure != null) throw failure;
    return null;
  }

  static bool _shareWords(String a, String b) =>
      ' $a '.contains(' $b ') || ' $b '.contains(' $a ');

  static bool _aboutAsLong(Duration a, Duration b) =>
      a == Duration.zero ||
      b == Duration.zero ||
      (a - b).abs() < const Duration(seconds: 6);
}

final metadataLookupProvider = Provider<MetadataLookup>(
  (ref) => MetadataLookup(
    ref.watch(metadataSourcesProvider),
    ref.watch(extensionChannelProvider),
  ),
);
