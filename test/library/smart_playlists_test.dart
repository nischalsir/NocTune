import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/data/models/track.dart';
import 'package:noctune/features/library/smart_playlists.dart';
import 'package:noctune/third_party/mornye/smart_playlist.dart';

final _now = DateTime(2026, 6, 15, 12);

Track _track(
  String title, {
  String? genre,
  int? year,
  bool favourite = false,
  int addedDaysAgo = 400,
  int? playedDaysAgo,
}) => Track(
  uri: '/music/$title.flac',
  fileName: '$title.flac',
  folder: '/music',
  title: title,
  genre: genre,
  year: year,
  isFavorite: favourite,
  dateAdded: _now.subtract(Duration(days: addedDaysAgo)),
  dateModified: _now,
  lastPlayedAt: playedDaysAgo == null
      ? null
      : _now.subtract(Duration(days: playedDaysAgo)),
);

void main() {
  final tracks = [
    _track('Rock', genre: 'Rock', year: 1999, playedDaysAgo: 2),
    _track('Mixed', genre: 'Indie Rock; Pop', year: 2010, addedDaysAgo: 3),
    _track('Pop', genre: 'pop', year: 2020, favourite: true, playedDaysAgo: 60),
    _track('Bare'),
  ];

  List<String> found(
    String field,
    String operator, [
    List<String> values = const [],
  ]) => [
    for (final track in smartTracks(
      SmartPlaylistRules(
        rules: [SmartRule(field: field, operator: operator, values: values)],
      ),
      tracks,
      _now,
    ))
      track.title,
  ];

  test('a genre is one of those in the tag, or part of it', () {
    expect(found('genre', 'is', ['Pop']), ['Mixed', 'Pop']);
    expect(found('genre', 'is', ['rock']), ['Rock']);
    expect(found('genre', 'contains', ['rock']), ['Rock', 'Mixed']);
    expect(found('genre', 'is_not', ['pop']), ['Rock', 'Bare']);
    expect(found('genre', 'not_contains', ['rock']), ['Pop', 'Bare']);
  });

  test('a song without a year fits no year', () {
    expect(found('year', 'is', ['2010']), ['Mixed']);
    expect(found('year', 'before', ['2010']), ['Rock']);
    expect(found('year', 'after', ['2010']), ['Pop']);
    expect(found('year', 'between', ['1999', '2010']), ['Rock', 'Mixed']);
  });

  test('favourites and dates', () {
    expect(found('loved', 'is_true'), ['Pop']);
    expect(found('loved', 'is_false'), ['Rock', 'Mixed', 'Bare']);
    expect(found('date_added', 'in_last', ['7']), ['Mixed']);
    expect(found('date_added', 'not_in_last', ['7']), ['Rock', 'Pop', 'Bare']);
    expect(found('last_played', 'in_last', ['30']), ['Rock']);
    expect(found('last_played', 'not_in_last', ['30']), [
      'Mixed',
      'Pop',
      'Bare',
    ]);
    expect(found('last_played', 'never'), ['Mixed', 'Bare']);
  });

  test('every rule, any rule, and none', () {
    const rules = [
      SmartRule(field: 'genre', operator: 'contains', values: ['rock']),
      SmartRule(field: 'year', operator: 'after', values: ['2005']),
    ];
    List<String> match(SmartPlaylistRules rules) => [
      for (final track in smartTracks(rules, tracks, _now)) track.title,
    ];
    expect(match(const SmartPlaylistRules(rules: rules)), ['Mixed']);
    expect(
      match(const SmartPlaylistRules(match: SmartRuleMatch.any, rules: rules)),
      ['Rock', 'Mixed', 'Pop'],
    );
    expect(match(const SmartPlaylistRules()), isEmpty);
  });

  test('every condition on offer is understood', () {
    for (final field in smartRuleFields()) {
      for (final operator in field.operators) {
        final values = [
          for (var i = 0; i < operator.values; i++)
            switch (operator.input) {
              SmartRuleInput.text => 'pop',
              SmartRuleInput.days => '30',
              _ => '2010',
            },
        ];
        expect(
          smartRuleSentence(
            SmartRule(field: field.id, operator: operator.id, values: values),
          ),
          isNot(contains('_')),
        );
        // Between it and its opposite, no condition matches nothing at all.
        expect(
          found(field.id, operator.id, values),
          isNotEmpty,
          reason: '${field.id} ${operator.id}',
        );
      }
    }
  });
}
