import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/app/providers.dart';
import 'package:noctune/data/models/playlist.dart';
import 'package:noctune/features/extensions/extension_channel.dart';
import 'package:noctune/features/extensions/extension_controller.dart';
import 'package:noctune/features/extensions/extension_models.dart';
import 'package:noctune/features/home/home_feed_picks.dart';
import 'package:noctune/features/home/home_mixes.dart';
import 'package:noctune/features/home/top_picks_shelf.dart';
import 'package:noctune/third_party/mornye/library_mixes.dart';
import 'package:shared_preferences/shared_preferences.dart';

ExtensionTrackResult _item(
  String type,
  String id, {
  String cover = 'https://example.com/a.jpg',
}) => ExtensionTrackResult.fromMap({
  'id': id,
  'name': 'Name $id',
  'artists': 'Someone',
  'cover_url': cover,
  'provider_id': 'source',
  'item_type': type,
});

List<ExtensionTrackResult> _items(String type, int count) => [
  for (var i = 0; i < count; i++) _item(type, '$type$i'),
];

class _Source extends ExtensionChannel {
  _Source(this.feeds);

  /// What each source answers; one that isn't here fails.
  final Map<String, List<ExtensionFeedSection>> feeds;
  final asked = <String>[];

  @override
  bool get isSupported => true;

  @override
  Future<List<InstalledExtension>> init({required String musicDir}) async => [
    for (final id in ['broken', 'source', 'plain'])
      InstalledExtension.fromMap({
        'id': id,
        'displayName': id,
        'enabled': true,
        'hasHomeFeed': id != 'plain',
      }),
  ];

  @override
  Future<List<ExtensionFeedSection>> browseFeed(String providerId) async {
    asked.add(providerId);
    return feeds[providerId] ?? (throw Exception('No answer'));
  }
}

class _Day extends HomeToday {
  _Day(this.day);

  final String day;

  @override
  String build() => day;
}

void main() {
  test('charts, songs and what has no cover are left out', () {
    final picks = pickFromFeed([
      (title: 'Top 50 charts', items: _items('playlist', 3)),
      (
        title: 'For you',
        items: [
          _item('track', 'song'),
          _item('artist', 'someone'),
          _item('playlist', 'bare', cover: ''),
          _item('playlist', 'good'),
          _item('playlist', 'good'),
          _item('playlist', ''),
          ExtensionTrackResult.fromMap(const {
            'id': 'top',
            'name': 'Top 100 Nepal',
            'cover_url': 'https://example.com/a.jpg',
            'item_type': 'playlist',
          }),
        ],
      ),
    ], '2026-12-29');
    expect([for (final item in picks) item.id], ['good']);
  });

  test('albums and playlists come by turns, the same all day', () {
    final feed = <ExtensionFeedSection>[
      (title: 'New', items: _items('album', 20)),
      (title: 'Moods', items: _items('playlist', 20)),
    ];
    List<String> on(String day) => [
      for (final item in pickFromFeed(feed, day)) item.uniqueKey,
    ];
    final picks = pickFromFeed(feed, '2026-12-29');
    expect(picks, hasLength(homeFeedPickCount));
    expect(picks.where((item) => item.isAlbum), hasLength(homeFeedPickAlbums));
    expect(
      [for (final item in picks.take(4)) item.itemType],
      ['album', 'playlist', 'album', 'playlist'],
    );
    expect(on('2026-12-29'), on('2026-12-29'));
    expect(on('2026-12-30'), isNot(on('2026-12-29')));
    // Albums fill the places there are no playlists for.
    expect(pickFromFeed([feed.first], '2026-12-29'), hasLength(9));
  });

  test('the cards are a mix, then an album or a playlist, by turns', () {
    LibraryMixView mix(String name) => (
      mix: LibraryMix(
        kind: LibraryMixKind.genre,
        key: name,
        label: name,
        artists: const [],
        songIds: const [],
      ),
      tracks: const [],
    );
    final picks = topPicksOf(
      mixes: [mix('Rock'), mix('Folk'), mix('Jazz')],
      albums: [
        for (final name in ['A', 'B', 'C', 'D'])
          TrackGroupSummary(name: name, trackCount: 1),
      ],
      online: [..._items('album', 2), ..._items('playlist', 2)],
    );
    expect(
      [
        for (final pick in picks)
          switch (pick) {
            MixPick(:final view) => view.mix.label,
            AlbumPick(:final album) => album.name,
            OnlinePick(:final item) => item.id,
          },
      ],
      [
        ...['Rock', 'A', 'Folk', 'playlist0', 'Jazz', 'album0'],
        ...['playlist1', 'B', 'album1', 'C'],
      ],
    );
    // Only banners have colours, and those next to each other differ.
    final seeds = topPickSeeds(picks);
    expect(
      [for (final seed in seeds.take(4)) seed == null],
      [false, true, false, false],
    );
  });

  group('the day\'s picks', () {
    Future<(List<ExtensionTrackResult>, _Source)> read(
      SharedPreferences saved,
      Map<String, List<ExtensionFeedSection>> feeds, {
      String day = '2026-12-29',
    }) async {
      final channel = _Source(feeds);
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(saved),
          extensionChannelProvider.overrideWithValue(channel),
          homeTodayProvider.overrideWith(() => _Day(day)),
        ],
      );
      addTearDown(container.dispose);
      container.listen(homeFeedPicksProvider, (_, _) {});
      // The extensions are read after the first build.
      await pumpEventQueue();
      return (await container.read(homeFeedPicksProvider.future), channel);
    }

    late SharedPreferences saved;
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      saved = await SharedPreferences.getInstance();
    });
    final feeds = {
      'source': [(title: 'Moods', items: _items('playlist', 3))],
    };

    test('come from the first source that answers and are kept', () async {
      final (picks, channel) = await read(saved, feeds);
      expect(picks, hasLength(3));
      expect(channel.asked, ['broken', 'source']);

      final (again, second) = await read(saved, feeds);
      expect(second.asked, isEmpty);
      expect(
        [for (final item in again) (item.uniqueKey, item.title, item.itemType)],
        [for (final item in picks) (item.uniqueKey, item.title, item.itemType)],
      );
    });

    test('stay from the last day when no source answers', () async {
      await read(saved, feeds);
      final (picks, channel) = await read(saved, const {}, day: '2026-12-30');
      expect(channel.asked, ['broken', 'source']);
      expect(picks, hasLength(3));
    });

    test('are none on a device that never read any', () async {
      final (picks, _) = await read(saved, const {});
      expect(picks, isEmpty);
    });
  });
}
