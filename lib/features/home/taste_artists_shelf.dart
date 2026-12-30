import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/app_log.dart';
import '../../core/theme/noc_palette.dart';
import '../../core/tr.dart';
import '../../core/widgets/noc_dialog.dart';
import '../../core/widgets/pill_button.dart';
import '../../data/models/track.dart';
import '../../data/repositories/library_repository.dart';
import '../../third_party/mornye/action_button.dart';
import '../../third_party/mornye/material/look_icon.dart';
import '../extensions/download_format_picker.dart';
import '../extensions/extension_actions.dart';
import '../extensions/extension_controller.dart';
import '../extensions/extension_models.dart';
import '../playback/playback_mapping.dart';

const _kSelectedTasteArtistsKey = 'selected_taste_artists';
const _kTasteOnboardingPromptedKey = 'taste_artists_prompted';

/// Curated artists across genres for optional taste tuning (Spotify /
/// LastWave style).
const kCuratedGenreArtists = <({String name, String genre})>[
  (name: 'The Weeknd', genre: 'Pop & R&B'),
  (name: 'Arijit Singh', genre: 'Bollywood & Desi'),
  (name: 'Drake', genre: 'Hip-Hop & Rap'),
  (name: 'Taylor Swift', genre: 'Pop'),
  (name: 'Karan Aujla', genre: 'Bollywood & Desi'),
  (name: 'Billie Eilish', genre: 'Pop & Indie'),
  (name: 'Coldplay', genre: 'Rock & Indie'),
  (name: 'A.R. Rahman', genre: 'Bollywood & Desi'),
  (name: 'Kendrick Lamar', genre: 'Hip-Hop & Rap'),
  (name: 'Lana Del Rey', genre: 'Pop & Indie'),
  (name: 'Diljit Dosanjh', genre: 'Bollywood & Desi'),
  (name: 'Travis Scott', genre: 'Hip-Hop & Rap'),
  (name: 'Daft Punk', genre: 'Electronic'),
  (name: 'Anuv Jain', genre: 'Bollywood & Desi'),
  (name: 'Arctic Monkeys', genre: 'Rock & Indie'),
  (name: 'SZA', genre: 'Pop & R&B'),
  (name: 'Post Malone', genre: 'Pop & Hip-Hop'),
  (name: 'BTS', genre: 'K-Pop'),
  (name: 'Eminem', genre: 'Hip-Hop & Rap'),
  (name: 'Pritam', genre: 'Bollywood & Desi'),
  (name: 'Linkin Park', genre: 'Rock & Indie'),
  (name: 'Alan Walker', genre: 'Electronic'),
  (name: 'Shreya Ghoshal', genre: 'Bollywood & Desi'),
  (name: 'Joji', genre: 'Lo-Fi & R&B'),
];

const kTasteGenres = <String>[
  'All',
  'Pop',
  'Bollywood & Desi',
  'Hip-Hop & Rap',
  'Rock & Indie',
  'Pop & R&B',
  'Electronic',
  'K-Pop',
  'Lo-Fi & R&B',
];

class TasteArtistsController extends Notifier<List<String>> {
  @override
  List<String> build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    return prefs.getStringList(_kSelectedTasteArtistsKey) ?? const [];
  }

  Future<void> setArtists(List<String> artists) async {
    final cleaned = [
      for (final a in artists)
        if (a.trim().isNotEmpty) a.trim(),
    ];
    state = cleaned;
    final prefs = ref.read(sharedPreferencesProvider);
    await prefs.setStringList(_kSelectedTasteArtistsKey, cleaned);
    await prefs.setBool(_kTasteOnboardingPromptedKey, true);
  }
}

final tasteArtistsProvider =
    NotifierProvider<TasteArtistsController, List<String>>(
      TasteArtistsController.new,
    );

class DiscoveryRefresh extends Notifier<int> {
  @override
  int build() => 0;

  void bump() => state++;
}

final discoveryRefreshProvider =
    NotifierProvider<DiscoveryRefresh, int>(DiscoveryRefresh.new);

bool _isUsableArtistName(String raw) {
  final s = raw.trim();
  if (s.isEmpty || s.length < 2) return false;
  final lower = s.toLowerCase();
  return lower != 'unknown' &&
      lower != 'unknown artist' &&
      lower != '<unknown>' &&
      lower != 'various artists';
}

/// Automatically builds the feed behind the Recommended for You page from the
/// user's real listening history (recent plays, most-played tracks,
/// favourites, top library artists) combined with optional user-selected taste
/// artists, without requiring manual setup.
final homeDiscoveryFeedProvider =
    FutureProvider.autoDispose<ExtensionHomeFeed>((ref) async {
      final channel = ref.watch(extensionChannelProvider);
      if (!channel.isSupported) return const ExtensionHomeFeed();

      final nonce = ref.watch(discoveryRefreshProvider);
      final tasteArtists = ref.watch(tasteArtistsProvider);
      // The history as it is now. Following it would look everything up
      // again, and change the songs, each time one of them is played.
      final (topArtists, recentTracks, mostPlayed, favorites) = await (
        ref.listen(topGroupsProvider(TrackGroup.artist).future, (_, _) {}).read(),
        ref.listen(recentlyPlayedProvider.future, (_, _) {}).read(),
        ref.listen(mostPlayedProvider.future, (_, _) {}).read(),
        ref.listen(favoritesProvider.future, (_, _) {}).read(),
      ).wait;

      final seedArtists = <String>[];
      final seenArtists = <String>{};
      void addArtist(String? raw) {
        if (raw == null) return;
        final primary = raw.split(RegExp(r'[,;&/]')).first.trim();
        if (!_isUsableArtistName(primary)) return;
        if (seenArtists.add(primary.toLowerCase())) {
          seedArtists.add(primary);
        }
      }

      for (final a in tasteArtists) {
        addArtist(a);
      }
      for (final g in topArtists.take(6)) {
        addArtist(g.name);
      }
      for (final t in recentTracks.take(6)) {
        addArtist(t.artist);
      }
      for (final t in favorites.take(4)) {
        addArtist(t.artist);
      }
      for (final t in mostPlayed.take(6)) {
        addArtist(t.artist);
      }

      if (seedArtists.isEmpty) {
        for (final entry in kCuratedGenreArtists.take(8)) {
          addArtist(entry.name);
        }
      }

      final seedTracks = <String>[];
      final seenTrackQueries = <String>{};
      void addTrackSeed(Track t) {
        final title = t.title.trim();
        final artist = (t.artist ?? '').split(RegExp(r'[,;&/]')).first.trim();
        if (title.isEmpty || !_isUsableArtistName(artist)) return;
        final q = '$title $artist';
        if (seenTrackQueries.add(q.toLowerCase())) {
          seedTracks.add(q);
        }
      }

      for (final t in recentTracks.take(4)) {
        addTrackSeed(t);
      }
      for (final t in favorites.take(3)) {
        addTrackSeed(t);
      }
      for (final t in mostPlayed.take(4)) {
        addTrackSeed(t);
      }

      // Rotate seed slice when the user taps Refresh so each refresh surfaces fresh tracks.
      List<String> rotate(List<String> list, int offset) {
        if (list.length <= 1 || offset == 0) return list;
        final shift = offset % list.length;
        return [...list.sublist(shift), ...list.sublist(0, shift)];
      }

      final activeArtists = rotate(seedArtists, nonce * 2).take(5).toList();
      final activeTracks = rotate(seedTracks, nonce).take(3).toList();

      final nativeFeed = await channel.getHomeFeed(
        seedArtists: activeArtists,
        seedTracks: activeTracks,
        providerId: 'ytmusic',
      );
      if (!nativeFeed.isEmpty) {
        // Kept, so that opening the page again shows the same songs.
        ref.keepAlive();
        return nativeFeed;
      }

      // Fallback when channel.getHomeFeed is unimplemented (e.g. in widget test fakes):
      // query channel.search across seed artists with per-artist cap.
      final batches = <List<ExtensionTrackResult>>[];
      for (final artist in activeArtists.take(4)) {
        final res = await channel.search(
          artist,
          limit: 10,
          filter: 'tracks',
          providerId: 'ytmusic',
        );
        batches.add([for (final item in res) if (item.isTrack) item]);
      }
      final combined = <ExtensionTrackResult>[];
      final seenKeys = <String>{};
      final artistCounts = <String, int>{};
      final maxBatch = batches.fold<int>(
        0,
        (prev, b) => b.length > prev ? b.length : prev,
      );
      for (var i = 0; i < maxBatch; i++) {
        for (final batch in batches) {
          if (i >= batch.length) continue;
          final item = batch[i];
          final key =
              '${item.title.toLowerCase().trim()}:${item.artist.toLowerCase().trim()}';
          if (!seenKeys.add(key)) continue;
          final normArtist = item.artist
              .toLowerCase()
              .split(',')
              .first
              .trim();
          final count = artistCounts[normArtist] ?? 0;
          if (normArtist.isNotEmpty && count >= 2) continue;
          if (normArtist.isNotEmpty) artistCounts[normArtist] = count + 1;
          combined.add(item);
        }
      }
      if (combined.isNotEmpty) ref.keepAlive();
      return ExtensionHomeFeed(forYou: combined);
    });

/// Backwards-compatible provider exposing the primary personalized suggestions.
final onlineArtistSuggestionsProvider =
    FutureProvider.autoDispose<List<ExtensionTrackResult>>((ref) async {
      final feed = await ref.watch(homeDiscoveryFeedProvider.future);
      return feed.forYou;
    });

/// Opens the genre & artist picker dialog using NocTune's glass dialog style.
Future<void> showTasteArtistPickerDialog(
  BuildContext context,
  WidgetRef ref,
) async {
  final current = Set<String>.of(ref.read(tasteArtistsProvider));
  var selectedGenre = tr('All');
  final customController = TextEditingController();

  await showNocDialog<void>(
    context,
    builder: (context) => StatefulBuilder(
      builder: (context, setModalState) {
        final palette = context.noc;
        final text = Theme.of(context).textTheme;
        final filtered = [
          for (final entry in kCuratedGenreArtists)
            if (selectedGenre == 'All' ||
                entry.genre.toLowerCase().contains(selectedGenre.toLowerCase()))
              entry,
        ];

        return NocDialogCard(
          title: tr('Tune your taste & artists'),
          actions: [
            PillButton(
              label: current.isEmpty
                  ? tr('Use library history')
                  : tr('Save ({current} selected)', {'current': current.length}),
              filled: true,
              onTap: () async {
                await ref
                    .read(tasteArtistsProvider.notifier)
                    .setArtists(current.toList());
                if (context.mounted) Navigator.of(context).pop();
              },
            ),
            PillButton(
              label: tr('Cancel'),
              onTap: () {
                if (context.mounted) Navigator.of(context).pop();
              },
            ),
          ],
          children: [
            Text(
              tr('NocTune automatically learns from your library & plays. You can '
              'also pin favourite artists here to boost them in what is recommended.'),
              style: text.bodyMedium?.copyWith(color: palette.textSecondary),
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 48,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  for (final genre in kTasteGenres)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 8),
                      child: MornyeChoiceChip(
                        label: tr(genre),
                        selected: selectedGenre == genre,
                        onSelected: () =>
                            setModalState(() => selectedGenre = genre),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: customController,
                    decoration: InputDecoration(
                      hintText: tr('Add any artist name…'),
                      isDense: true,
                    ),
                    onSubmitted: (val) {
                      final trimmed = val.trim();
                      if (trimmed.isNotEmpty) {
                        setModalState(() {
                          current.add(trimmed);
                          customController.clear();
                        });
                      }
                    },
                  ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  tooltip: tr('Add artist'),
                  onPressed: () {
                    final trimmed = customController.text.trim();
                    if (trimmed.isNotEmpty) {
                      setModalState(() {
                        current.add(trimmed);
                        customController.clear();
                      });
                    }
                  },
                  icon: const LookIcon(CupertinoIcons.add_circled),
                ),
              ],
            ),
            const SizedBox(height: 12),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 240),
              child: SingleChildScrollView(
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final entry in filtered)
                      MornyeChoiceChip(
                        label: '${entry.name} · ${tr(entry.genre)}',
                        selected: current.contains(entry.name),
                        exclusive: false,
                        onSelected: () => setModalState(() {
                          if (!current.remove(entry.name)) {
                            current.add(entry.name);
                          }
                        }),
                      ),
                    for (final custom in current)
                      if (!kCuratedGenreArtists.any((e) => e.name == custom))
                        MornyeChoiceChip(
                          label: custom,
                          selected: true,
                          exclusive: false,
                          onSelected: () =>
                              setModalState(() => current.remove(custom)),
                        ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    ),
  );
  customController.dispose();
}

String _nameOf(String title, String? artist) =>
    '$title\n${artist ?? ''}'.toLowerCase();

/// The names of the library's songs, by which a song found online is known
/// again.
final _libraryNamesProvider = Provider.autoDispose<Set<String>>(
  (ref) => {
    for (final track in ref.watch(allTracksProvider).value ?? const <Track>[])
      _nameOf(track.title, track.artist),
  },
);

/// Whether [item] is on this phone already, however it came here: the song
/// that [playOnlineExtensionTrack] would then play from its file.
bool watchOwnsSong(WidgetRef ref, ExtensionTrackResult item) =>
    ref.watch(
      extensionControllerProvider.select(
        (state) => state.downloadedPaths.containsKey(item.uniqueKey),
      ),
    ) ||
    ref.watch(
      _libraryNamesProvider.select(
        (names) => names.contains(_nameOf(item.title, item.artist)),
      ),
    );

Track? _findLocalTrackMatch(
  ExtensionTrackResult item,
  List<Track> allLibrary,
  Map<String, String> downloadedPaths,
) {
  final savedPath = downloadedPaths[item.uniqueKey];
  for (final t in allLibrary) {
    if ((savedPath != null && t.uri == savedPath) ||
        (t.title.toLowerCase() == item.title.toLowerCase() &&
            (t.artist ?? '').toLowerCase() == item.artist.toLowerCase())) {
      return t;
    }
  }
  return null;
}

Track _buildOnlinePlayableTrack(
  ExtensionTrackResult item,
  String uri, {
  String? resolvedCodec,
  int? resolvedBitrate,
  int? resolvedSampleRate,
  int? resolvedDurationMs,
}) {
  final savedDate = DateTime.now();
  final effectiveDuration =
      (resolvedDurationMs != null && resolvedDurationMs > 0)
      ? Duration(milliseconds: resolvedDurationMs)
      : item.duration;
  return Track(
    id: 0,
    uri: uri,
    fileName: item.title,
    folder: '${item.providerId}|${item.id}',
    title: item.title,
    artist: item.artist.isNotEmpty ? item.artist : item.providerName,
    album: item.album.isNotEmpty ? item.album : item.providerName,
    duration: effectiveDuration,
    artPath: item.coverUrl.isNotEmpty ? item.coverUrl : null,
    codec: (resolvedCodec != null && resolvedCodec.isNotEmpty)
        ? resolvedCodec
        : null,
    bitrate: (resolvedBitrate != null && resolvedBitrate > 0)
        ? resolvedBitrate
        : null,
    sampleRate: (resolvedSampleRate != null && resolvedSampleRate > 0)
        ? resolvedSampleRate
        : null,
    dateAdded: savedDate,
    dateModified: savedDate,
  );
}

/// [item] as the player queues it: the library's own copy where there is one,
/// and otherwise a stream that is looked up when its turn comes.
Track onlineTrackOf(WidgetRef ref, ExtensionTrackResult item) {
  final downloaded = ref.read(extensionControllerProvider).downloadedPaths;
  return _findLocalTrackMatch(
        item,
        ref.read(allTracksProvider).value ?? const <Track>[],
        downloaded,
      ) ??
      _buildOnlinePlayableTrack(
        item,
        downloaded[item.uniqueKey] ??
            ref.read(extensionChannelProvider).buildLazyStreamUri(item),
      );
}

Future<void> _appendRelatedOnlineTracks(
  WidgetRef ref, {
  required ExtensionTrackResult seed,
  required String query,
}) async {
  try {
    final channel = ref.read(extensionChannelProvider);
    final results = await channel.search(
      query,
      limit: 15,
      filter: 'tracks',
      providerId: seed.providerId.isNotEmpty ? seed.providerId : null,
    );
    final handler = ref.read(audioHandlerProvider);
    final allLibrary = ref.read(allTracksProvider).value ?? const <Track>[];
    final downloadedPaths = ref.read(extensionControllerProvider).downloadedPaths;
    for (final item in results) {
      if (!item.isTrack || item.uniqueKey == seed.uniqueKey) continue;
      final local = _findLocalTrackMatch(item, allLibrary, downloadedPaths);
      final nextTrack =
          local ??
          _buildOnlinePlayableTrack(
            item,
            downloadedPaths[item.uniqueKey] ?? channel.buildLazyStreamUri(item),
          );
      await handler.addQueueItem(mediaItemFromTrack(nextTrack));
    }
  } on Object {
    // Best-effort radio continuation when only 1 search result was played.
  }
}

/// Plays an [ExtensionTrackResult] online immediately via `resolvePlayableUri`
/// and queues the surrounding [queue] tracks so the Next and Previous buttons
/// advance seamlessly through online tracks.
Future<void> playOnlineExtensionTrack(
  BuildContext context,
  WidgetRef ref,
  ExtensionTrackResult result, {
  List<ExtensionTrackResult> queue = const [],
}) async {
  final allLibrary = ref.read(allTracksProvider).value ?? const <Track>[];
  final extState = ref.read(extensionControllerProvider);
  final channel = ref.read(extensionChannelProvider);
  // The row that was tapped may be gone by the time the song has loaded.
  final providers = ProviderScope.containerOf(context, listen: false);

  final trackItems = [
    for (final item in queue)
      if (item.isTrack) item,
  ];
  final foundIdx = trackItems.indexWhere(
    (item) => item.uniqueKey == result.uniqueKey,
  );
  final activeQueue = foundIdx >= 0 ? trackItems : [result];
  final startIndex = foundIdx >= 0 ? foundIdx : 0;

  final localMatch = _findLocalTrackMatch(
    result,
    allLibrary,
    extState.downloadedPaths,
  );
  if (localMatch != null && activeQueue.length == 1) {
    await ref.read(audioHandlerProvider).playTracks([localMatch]);
    return;
  }

  final handler = providers.read(audioHandlerProvider);
  final asked = handler.ask();
  if (localMatch == null && context.mounted) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 2),
          content: Text(tr('Loading "{result}"…', {'result': result.title})),
        ),
      );
  }
  try {
    final String primaryUri;
    if (localMatch != null) {
      primaryUri = localMatch.uri;
    } else {
      final resolved = await ref
          .read(extensionControllerProvider.notifier)
          .resolvePlayableUri(result);
      // Another song was picked while this one was being looked up.
      if (!handler.isLatest(asked)) return;
      if (resolved == null || resolved.isEmpty) {
        throw StateError('No playable stream found for "${result.title}".');
      }
      primaryUri = resolved;
    }

    final latestDownloaded = providers
        .read(extensionControllerProvider)
        .downloadedPaths;
    final playableQueue = <Track>[
      for (final (idx, item) in activeQueue.indexed)
        if (idx == startIndex)
          localMatch ??
              _buildOnlinePlayableTrack(
                item,
                primaryUri,
                resolvedCodec: channel.lastResolvedCodec,
                resolvedBitrate: channel.lastResolvedBitrate,
                resolvedSampleRate: channel.lastResolvedSampleRate,
                resolvedDurationMs: channel.lastResolvedDurationMs,
              )
        else
          _findLocalTrackMatch(item, allLibrary, latestDownloaded) ??
              _buildOnlinePlayableTrack(
                item,
                latestDownloaded[item.uniqueKey] ??
                    channel.buildLazyStreamUri(item),
              ),
    ];

    await handler.playTracks(playableQueue, initialIndex: startIndex);

    if (activeQueue.length == 1 && context.mounted) {
      final seedQuery = result.artist.trim().isNotEmpty
          ? result.artist.trim()
          : result.title.trim();
      if (seedQuery.isNotEmpty) {
        unawaited(
          _appendRelatedOnlineTracks(ref, seed: result, query: seedQuery),
        );
      }
    }
  } on Object catch (e) {
    if (!context.mounted || !handler.isLatest(asked)) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            tr('"{result}" can\'t be played right now. Check your '
            'internet connection or try another song.', {'result': result.title}),
          ),
        ),
      );
    AppLog.instance.warning('Online', 'Could not play a song: $e');
  }
}

Future<void> downloadSuggestedTrack(
  BuildContext context,
  WidgetRef ref,
  ExtensionTrackResult item,
) async {
  final selection = await showExtensionDownloadPicker(
    context,
    ref,
    title: item.title,
    artist: item.artist,
    coverUrl: item.coverUrl,
    recommendedProviderId: item.providerId,
  );
  if (selection == null || !context.mounted) return;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(
          tr('Downloading "{item}" ({qualityLabel}) via {providerName}…', {'item': item.title, 'qualityLabel': selection.qualityLabel, 'providerName': selection.providerName}),
        ),
      ),
    );
  try {
    final savedPath = await ref
        .read(extensionControllerProvider.notifier)
        .downloadTrack(
          item,
          providerId: selection.providerId,
          quality: selection.qualityId,
        );
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            savedPath != null
                ? tr('Downloaded "{item}" to library.', {'item': item.title})
                : tr('Could not download "{item}".', {'item': item.title}),
          ),
        ),
      );
  } on Object catch (e) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(tr('Download failed: {extensionError}', {'extensionError': extensionError(e)}))));
  }
}
