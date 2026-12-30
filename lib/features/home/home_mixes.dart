import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/tr.dart';
import '../../data/models/track.dart';
import '../../data/repositories/library_repository.dart';
import '../../third_party/mornye/autoplay_rank.dart';
import '../../third_party/mornye/library_mixes.dart';
import '../library/scan/scan_controller.dart';

/// A mix with its songs as they are in the library now.
typedef LibraryMixView = ({LibraryMix mix, List<Track> tracks});

/// Songs a kept mix still needs once deleted ones drop out.
const _minVisibleSongs = 10;

const _cacheKey = 'home_library_mixes';

/// The day Home shows, as `2026-01-31`. It moves on when the app is opened
/// on another day, not at midnight under a page being read.
class HomeToday extends Notifier<String> {
  @override
  String build() {
    final lifecycle = AppLifecycleListener(
      onResume: () => state = mixDay(DateTime.now()),
    );
    ref.onDispose(lifecycle.dispose);
    return mixDay(DateTime.now());
  }
}

final homeTodayProvider = NotifierProvider<HomeToday, String>(HomeToday.new);

/// Whether the app has been up for a few seconds, so making the mixes does
/// not compete with the first screen and the launch scan.
class _StartupSettled extends Notifier<bool> {
  @override
  bool build() {
    final timer = Timer(const Duration(seconds: 6), () => state = true);
    ref.onDispose(timer.cancel);
    return false;
  }
}

final _startupSettledProvider = NotifierProvider<_StartupSettled, bool>(
  _StartupSettled.new,
);

/// Whether the mixes made on [cachedDay] from [cachedCount] songs give way to
/// new ones: on a new day, when the library grew or shrank by a tenth (at
/// least ten songs), or whenever it changes while it has made none.
bool libraryMixesStale({
  required String cachedDay,
  required int cachedCount,
  required bool cachedEmpty,
  required String day,
  required int count,
}) {
  if (cachedDay != day) return true;
  final change = (count - cachedCount).abs();
  if (cachedEmpty) return change > 0;
  return change >= 10 && change * 10 >= cachedCount;
}

/// The day's mixes of the library's own songs. They are made once a day off
/// the main thread and kept in preferences, so Home reopens to the same ones.
/// During startup and scans the kept mixes show, however old.
final libraryMixesProvider = FutureProvider<List<LibraryMixView>>((ref) async {
  final day = ref.watch(homeTodayProvider);
  final count = ref.watch(
    libraryStatsProvider.select((stats) => stats.value?.trackCount),
  );
  final scanning = ref.watch(
    scanControllerProvider.select((scan) => scan is ScanRunning),
  );
  final waits = !ref.watch(_startupSettledProvider) || scanning;
  final repository = ref.watch(libraryRepositoryProvider);
  final preferences = ref.watch(sharedPreferencesProvider);
  if (count == null) return const [];

  final cached = _decode(preferences.getString(_cacheKey));
  var mixes = cached?.mixes ?? const <LibraryMix>[];
  final stale =
      cached == null ||
      libraryMixesStale(
        cachedDay: cached.day,
        cachedCount: cached.count,
        cachedEmpty: cached.mixes.isEmpty,
        day: day,
        count: count,
      );
  if (stale && !waits) {
    mixes = count < libraryMixMinLibrary
        ? const []
        : await compute(
            buildLibraryMixes,
            await libraryMixRequest(repository, DateTime.now()),
            debugLabel: 'library-mixes',
          );
    await preferences.setString(
      _cacheKey,
      jsonEncode({
        'day': day,
        'count': count,
        'mixes': [for (final mix in mixes) mix.toJson()],
      }),
    );
  }

  final ids = {
    for (final mix in mixes)
      for (final id in mix.songIds) int.parse(id),
  };
  final byId = {
    for (final track in await repository.tracksByIds(ids.toList()))
      '${track.id}': track,
  };
  return [
    for (final mix in mixes)
      if ([for (final id in mix.songIds) ?byId[id]] case final tracks
          when tracks.length >= _minVisibleSongs)
        (mix: mix, tracks: tracks),
  ];
});

({String day, int count, List<LibraryMix> mixes})? _decode(String? value) {
  if (value == null) return null;
  try {
    if (jsonDecode(value) case {
      'day': final String day,
      'count': final int count,
      'mixes': final List<Object?> mixes,
    }) {
      return (
        day: day,
        count: count,
        mixes: [for (final mix in mixes) ?LibraryMix.fromJson(mix)],
      );
    }
  } on FormatException {
    // Made again below.
  }
  return null;
}

/// What the mixes of [now] are made from: every song, how often each was
/// played in the last 90 days, the last 14 of them counting twice, and in the
/// year before those.
Future<LibraryMixRequest> libraryMixRequest(
  LibraryRepository repository,
  DateTime now,
) async {
  final end = DateTime(now.year, now.month, now.day + 1);
  final season = DateTime(now.year, now.month, now.day - 89);
  final (tracks, lately, latest, past) = await (
    repository.tracks(),
    repository.playsBetween(season, end),
    repository.playsBetween(DateTime(now.year, now.month, now.day - 13), end),
    repository.playsBetween(
      DateTime(now.year, now.month, now.day - 364),
      season,
    ),
  ).wait;
  final plays = <String, double>{
    for (final MapEntry(key: id, value: count) in lately.entries)
      '$id': (count + (latest[id] ?? 0)).toDouble(),
  };
  // While little has been played, favourites stand for taste.
  if (plays.length < libraryMixFavoritesMinPlayed) {
    final loved = libraryMixHintPlays([
      for (final track in tracks)
        if (track.isFavorite) '${track.id}',
    ]);
    for (final MapEntry(key: id, value: count) in loved.entries) {
      plays[id] = (plays[id] ?? 0) + count;
    }
  }
  return LibraryMixRequest(
    songs: [
      for (final track in tracks)
        MixSong(
          id: '${track.id}',
          source: track.uri,
          title: track.title,
          artist: track.artist ?? '',
          album: track.album ?? '',
          genre: track.genre,
        ),
    ],
    at: now,
    plays: plays,
    pastPlays: {
      for (final MapEntry(key: id, value: count) in past.entries)
        '$id': count.toDouble(),
    },
    years: {for (final track in tracks) '${track.id}': ?track.year},
    added: {for (final track in tracks) '${track.id}': track.dateAdded},
  );
}

String libraryMixTitle(LibraryMix mix) => switch (mix.kind) {
  LibraryMixKind.favorites => tr('Favorites Mix'),
  LibraryMixKind.genre => tr('{value} Mix', {
    'value': tr(_genreNames[mix.key] ?? mix.label),
  }),
  LibraryMixKind.artist => tr('{mix} Mix', {'mix': mix.label}),
  LibraryMixKind.decade => tr('{mix}s Mix', {'mix': mix.label}),
  LibraryMixKind.fresh => tr('New Additions Mix'),
  LibraryMixKind.rediscover => tr('Rediscover Mix'),
  LibraryMixKind.discover => tr('Discover Mix'),
  LibraryMixKind.year => tr('{mix} Mix', {'mix': mix.label}),
  LibraryMixKind.deepCuts => tr('Deep Cuts Mix'),
  LibraryMixKind.artistRadio => tr('{mix} & Similar Artists', {
    'mix': mix.label,
  }),
};

/// The artists a mix is heard with; a station says that it is one.
String libraryMixSubtitle(LibraryMix mix) => switch (mix.artists) {
  _ when mix.kind == LibraryMixKind.artistRadio => tr('Radio Station'),
  [] => '',
  [final first] => first,
  [final first, final second] => tr('{first} and {second}', {
    'first': first,
    'second': second,
  }),
  [final first, final second, ...] => tr('{first}, {second} and more', {
    'first': first,
    'second': second,
  }),
};

const _genreNames = {
  'hiphop': 'Hip-Hop',
  'rnb': 'R&B',
  'pop': 'Pop',
  'kpop': 'K-Pop',
  'jpop': 'J-Pop',
  'rock': 'Rock',
  'metal': 'Metal',
  'punk': 'Punk',
  'indie': 'Indie & Alternative',
  'electronic': 'Electronic',
  'chill': 'Chill & Lo-Fi',
  'jazz': 'Jazz',
  'blues': 'Blues',
  'classical': 'Classical',
  'soundtrack': 'Soundtrack',
  'country': 'Country',
  'folk': 'Folk & Acoustic',
  'latin': 'Latin',
  'reggae': 'Reggae',
  'afro': 'Afrobeats',
  'gospel': 'Gospel & Worship',
  'dangdut': 'Dangdut',
};
