import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../app/providers.dart';
import '../../data/models/playlist.dart';
import '../../data/models/track.dart';
import '../../data/repositories/library_repository.dart';
import '../../third_party/mornye/smart_playlist.dart';
import 'library_view.dart';

/// What rules can test, with the comparisons each offers.
List<SmartRuleField> smartRuleFields({List<String> genres = const []}) {
  const text = SmartRuleInput.text;
  const year = SmartRuleInput.year;
  const days = SmartRuleInput.days;
  const none = SmartRuleInput.none;
  return [
    SmartRuleField(SmartRuleFields.genre, const [
      SmartRuleOperator(SmartRuleOperators.isValue, text),
      SmartRuleOperator(SmartRuleOperators.isNot, text),
      SmartRuleOperator(SmartRuleOperators.contains, text),
      SmartRuleOperator(SmartRuleOperators.notContains, text),
    ], suggestions: genres),
    const SmartRuleField(SmartRuleFields.year, [
      SmartRuleOperator(SmartRuleOperators.isValue, year),
      SmartRuleOperator(SmartRuleOperators.before, year),
      SmartRuleOperator(SmartRuleOperators.after, year),
      SmartRuleOperator(SmartRuleOperators.between, year, values: 2),
    ]),
    const SmartRuleField(SmartRuleFields.loved, [
      SmartRuleOperator(SmartRuleOperators.isTrue, none, values: 0),
      SmartRuleOperator(SmartRuleOperators.isFalse, none, values: 0),
    ]),
    const SmartRuleField(SmartRuleFields.dateAdded, [
      SmartRuleOperator(SmartRuleOperators.inLast, days),
      SmartRuleOperator(SmartRuleOperators.notInLast, days),
    ]),
    const SmartRuleField(SmartRuleFields.lastPlayed, [
      SmartRuleOperator(SmartRuleOperators.inLast, days),
      SmartRuleOperator(SmartRuleOperators.notInLast, days),
      SmartRuleOperator(SmartRuleOperators.never, none, values: 0),
    ]),
  ];
}

final _genreSeparators = RegExp(r'[,;/|&\x00]');

/// Whether [track] fits [rule]. A song without a genre or year has none to
/// match, so it only fits rules that say what it isn't.
bool fitsSmartRule(SmartRule rule, Track track, DateTime now) {
  String value(int index) =>
      index < rule.values.length ? rule.values[index].trim() : '';
  int number(int index) => int.tryParse(value(index)) ?? 0;

  bool genre() {
    final tag = (track.genre ?? '').trim().toLowerCase();
    final wanted = value(0).toLowerCase();
    bool has() =>
        tag == wanted ||
        tag.split(_genreSeparators).any((part) => part.trim() == wanted);
    return switch (rule.operator) {
      SmartRuleOperators.isValue => has(),
      SmartRuleOperators.isNot => !has(),
      SmartRuleOperators.contains => tag.contains(wanted),
      SmartRuleOperators.notContains => !tag.contains(wanted),
      _ => false,
    };
  }

  bool year() {
    final year = track.year;
    if (year == null) return false;
    return switch (rule.operator) {
      SmartRuleOperators.isValue => year == number(0),
      SmartRuleOperators.before => year < number(0),
      SmartRuleOperators.after => year > number(0),
      SmartRuleOperators.between => year >= number(0) && year <= number(1),
      _ => false,
    };
  }

  bool date(DateTime? date) {
    final lately =
        date != null && date.isAfter(now.subtract(Duration(days: number(0))));
    return switch (rule.operator) {
      SmartRuleOperators.inLast => lately,
      SmartRuleOperators.notInLast => !lately,
      SmartRuleOperators.never => date == null,
      _ => false,
    };
  }

  return switch (rule.field) {
    SmartRuleFields.genre => genre(),
    SmartRuleFields.year => year(),
    SmartRuleFields.loved =>
      track.isFavorite == (rule.operator == SmartRuleOperators.isTrue),
    SmartRuleFields.dateAdded => date(track.dateAdded),
    SmartRuleFields.lastPlayed => date(track.lastPlayedAt),
    _ => false,
  };
}

/// The [tracks] that fit [rules]; none without any.
List<Track> smartTracks(
  SmartPlaylistRules rules,
  List<Track> tracks,
  DateTime now,
) {
  if (rules.rules.isEmpty) return const [];
  return [
    for (final track in tracks)
      if (switch (rules.match) {
        SmartRuleMatch.all => rules.rules.every(
          (rule) => fitsSmartRule(rule, track, now),
        ),
        SmartRuleMatch.any => rules.rules.any(
          (rule) => fitsSmartRule(rule, track, now),
        ),
      })
        track,
  ];
}

/// The smart playlists, by name: only their rules are kept, and their songs
/// are looked up whenever they are shown.
class SmartPlaylists extends Notifier<List<SmartPlaylist>> {
  static const key = 'smart_playlists';

  static List<SmartPlaylist> decode(String? saved) {
    if (saved == null) return const [];
    try {
      return [
        for (final entry in jsonDecode(saved) as List<Object?>)
          if (entry case {
            'id': final String id,
            'name': final String name,
            'rules': final Map<String, Object?> rules,
          })
            SmartPlaylist(
              id: id,
              name: name,
              rules: SmartPlaylistRules.fromJson(rules),
            ),
      ];
    } on FormatException {
      return const [];
    }
  }

  static String encode(List<SmartPlaylist> playlists) => jsonEncode([
    for (final playlist in playlists)
      {
        'id': playlist.id,
        'name': playlist.name,
        'rules': playlist.rules.toJson(),
      },
  ]);

  SharedPreferences get _preferences => ref.read(sharedPreferencesProvider);

  @override
  List<SmartPlaylist> build() =>
      decode(ref.watch(sharedPreferencesProvider).getString(key));

  void _set(List<SmartPlaylist> playlists) {
    state = playlists
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    _preferences.setString(key, encode(state));
  }

  /// Keeps a new playlist, which has no id yet, or an edited one.
  SmartPlaylist save(SmartPlaylist playlist) {
    final saved = playlist.id.isNotEmpty
        ? playlist
        : SmartPlaylist(
            id: '${DateTime.now().microsecondsSinceEpoch}',
            name: playlist.name,
            rules: playlist.rules,
          );
    _set([
      for (final other in state)
        if (other.id != saved.id) other,
      saved,
    ]);
    return saved;
  }

  void delete(String id) => _set([
    for (final playlist in state)
      if (playlist.id != id) playlist,
  ]);

  /// Adds the playlists of a backup, in place of those they are copies of.
  void restore(List<SmartPlaylist> playlists) {
    final restored = {for (final playlist in playlists) playlist.id};
    _set([
      for (final other in state)
        if (!restored.contains(other.id)) other,
      ...playlists,
    ]);
  }
}

final smartPlaylistsProvider =
    NotifierProvider<SmartPlaylists, List<SmartPlaylist>>(SmartPlaylists.new);

/// The songs that fit a set of rules now.
final smartTracksProvider = Provider.autoDispose
    .family<AsyncValue<List<Track>>, SmartPlaylistRules>(
      (ref, rules) => ref
          .watch(allTracksProvider)
          .whenData(
            (tracks) => CollectionSort.title.apply(
              smartTracks(rules, tracks, DateTime.now()),
            ),
          ),
    );

/// The fields of the rules, with the genres the library has.
final smartRuleFieldsProvider = Provider.autoDispose<List<SmartRuleField>>(
  (ref) => smartRuleFields(
    genres: [
      for (final genre
          in ref.watch(trackGroupsProvider(TrackGroup.genre)).value ??
              const <TrackGroupSummary>[])
        genre.name,
    ],
  ),
);
