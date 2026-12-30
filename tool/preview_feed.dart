import 'package:noctune/features/extensions/extension_channel.dart';
import 'package:noctune/features/extensions/extension_models.dart';

/// Two sources whose front pages show every form a section can take.
class PreviewFeedChannel extends ExtensionChannel {
  const PreviewFeedChannel(this.covers);

  final List<String> covers;

  static final _list = [
    for (final (id, name) in [('gamma', 'Gamma Music'), ('delta', 'Delta')])
      InstalledExtension.fromMap({
        'id': id,
        'displayName': name,
        'version': '1.0.0',
        'hasHomeFeed': true,
        'hasCustomSearch': true,
      }),
  ];

  static const _songs = [
    ('Northern Lights', 'Aurora Vale'),
    ('Winter Harbour', 'Ellis Grey'),
    ('A Long Way Round to the Other Side of the Bay', 'Marlowe'),
    ('Copper Wire', 'Aurora Vale'),
    ('Halfway Home', 'The Quiet Hours'),
    ('Second Sunrise', 'Marlowe'),
    ('Salt', 'Ellis Grey'),
    ('Neon Weather', 'Kite Season'),
    ('Call It Off', 'June Harper'),
  ];

  @override
  bool get isSupported => true;

  @override
  Future<List<InstalledExtension>> init({required String musicDir}) async =>
      _list;

  @override
  Future<List<InstalledExtension>> list() async => _list;

  @override
  Future<List<Map<String, Object?>>> exploreFeed(
    String providerId, {
    String? section,
  }) async {
    var next = 0;
    Map<String, Object?> item(
      String type,
      String title, {
      String artist = '',
      Map<String, Object?> more = const {},
    }) => {
      'id': '$type-$title',
      'type': type,
      'item_type': type == 'category' ? 'track' : type,
      'title': title,
      'artist': artist,
      'provider_id': providerId,
      'provider_name': 'Gamma Music',
      'cover_url': type == 'category' ? '' : covers[next++ % covers.length],
      ...more,
    };
    final page = [
      if (section == null)
        {
          'uri': 'featured',
          'title': 'Featured',
          'layout': 'featured',
          'items': [
            item(
              'playlist',
              'Night Drive',
              more: {
                'heading': 'New this week',
                'description': 'Songs for empty roads.',
              },
            ),
            item(
              'album',
              'Tidewater',
              artist: 'Ellis Grey',
              more: {'heading': 'Album of the day'},
            ),
            item(
              'track',
              'Neon Weather',
              artist: 'Kite Season',
              more: {'heading': 'Out now'},
            ),
          ],
        },
      {
        'uri': 'quick',
        'title': 'Quick picks',
        'layout': 'quick-picks',
        'more': 'quick',
        'items': [
          for (final (title, artist) in _songs)
            item('track', title, artist: artist),
        ],
      },
      {
        'uri': 'artists',
        'title': 'Hot artists',
        'more': 'artists',
        'items': [
          for (final name in [
            'Aurora Vale',
            'Ellis Grey',
            'Marlowe',
            'Kite Season',
            'June Harper',
          ])
            item('artist', name),
        ],
      },
      {
        'uri': 'moods',
        'title': 'Moods and genres',
        'layout': 'moods',
        'items': [
          for (final (name, color) in [
            ('Focus', '#4F6D7A'),
            ('Party', '#C1440E'),
            ('Sleep', '#3C3A66'),
            ('Workout', '#2E7D32'),
            ('Romance', '#B23A6B'),
            ('Jazz', '#8A6D1C'),
          ])
            item('category', name, more: {'color': color}),
        ],
      },
      {
        'uri': 'chart',
        'title': 'Top songs',
        'ranked': true,
        'more': 'chart',
        'total': 50,
        'items': [
          for (final (title, artist) in _songs.reversed)
            item(
              'track',
              title,
              artist: artist,
              more: {'explicit': title == 'Salt'},
            ),
        ],
      },
      {
        'uri': 'albums',
        'title': 'New albums',
        'items': [
          for (final name in [
            'Tidewater',
            'Midnight Sessions',
            'Paper Moons',
            'Low Sun',
            'Field Notes',
            'Harbour',
          ])
            item('album', name, artist: 'Ellis Grey'),
        ],
      },
      {
        'uri': 'lists',
        'title': 'Made for the evening',
        'items': [
          for (final name in [
            'Slow Evening',
            'Kitchen Radio',
            'Soft Rain',
            'Late Train',
          ])
            item(
              'playlist',
              name,
              more: {
                'description': 'A quiet hour of songs that ask for nothing.',
              },
            ),
        ],
      },
    ];
    // A section's whole list is that section alone; a mood has several.
    final whole = page.where((map) => map['uri'] == section);
    return whole.isEmpty ? page : whole.toList();
  }

  @override
  Future<List<ExtensionTrackResult>> search(
    String query, {
    int limit = 50,
    String? filter,
    String? providerId,
  }) async => [
    if (query != 'zzzz')
      for (final (type, title, artist) in [
        ('artist', 'Aurora Vale', ''),
        ('album', 'Tidewater', 'Ellis Grey'),
        ('playlist', 'Night Drive', ''),
        ('track', 'Neon Weather', 'Kite Season'),
        ('track', 'Call It Off', 'June Harper'),
        ('track', 'Slow Motion', 'Kite Season'),
      ])
        ExtensionTrackResult(
          id: title,
          title: title,
          artist: artist,
          coverUrl: covers[title.length % covers.length],
          itemType: type,
          providerId: 'gamma',
          providerName: 'Gamma Music',
        ),
  ];
}
