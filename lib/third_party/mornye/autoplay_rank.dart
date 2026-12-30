// From Mornye (lib/services/playable_media.dart and music_player_autoplay.dart), https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder. Changed for NocTune: a song holds only what the mixes read, and the ranking keeps only the parts they use: no listening history or session mood.

import 'dart:math';

import 'autoplay_signal.dart';

/// A library song as the mixes see it.
class MixSong {
  const MixSong({
    required this.id,
    required this.source,
    required this.title,
    required this.artist,
    required this.album,
    this.genre,
  });

  final String id;

  /// Where the audio is: a file path or a `content://` URI.
  final String source;
  final String title;
  final String artist;
  final String album;
  final String? genre;
}

/// [value] as it is compared: trimmed and in lower case.
String normalizeLookupText(String? value) => (value ?? '').trim().toLowerCase();

final _genreSeparators = RegExp(r'[,;/|&\x00]');

/// The genres of a tag such as `Pop; Dance/Electronic`, normalized.
Set<String> _genresOf(String? value) => {
  for (final part in (value ?? '').split(_genreSeparators))
    if (normalizeLookupText(part) case final genre when genre.isNotEmpty) genre,
};

/// Songs that play between two by one artist, while other artists fit.
const _artistGap = 4;

/// The latest songs, newest weighing most, that set the session's genres.
const _sessionWindow = 12;

/// A song autoplay picked, with the parts of its score: what the ranking
/// learns to weigh from the songs the listener keeps or skips. Each part is
/// in score points before its weight: `genre`, `artist` and `album` (the
/// seed's), `plays`, `preference` (learned), `novelty` and `fatigue` (of the
/// artist in this session), and `signal:<name>` and `follow:<name>` per
/// signal.
typedef AutoplayPick = ({MixSong song, Map<String, double> parts});

/// Picks songs like [rankAutoplayPicks], without their score parts.
List<MixSong> rankAutoplayTracks({
  required List<MixSong> session,
  required List<MixSong> candidates,
  required Set<String> dismissedSources,
  required Random random,
  required int limit,
  required double Function(MixSong) extra,
  double variety = 0,
}) => [
  for (final pick in rankAutoplayPicks(
    session: session,
    candidates: candidates,
    dismissedSources: dismissedSources,
    random: random,
    limit: limit,
    plays: extra,
    variety: variety,
  ))
    pick.song,
];

/// Up to [limit] of [candidates] to play after [session], newest last.
///
/// Songs score by how well their genres fit the session, by sharing the first
/// song's artist or album, and by [plays], with optional local learning on
/// top. Artists heard lately lose priority, an artist does not return within
/// [_artistGap] songs or twice in one refill while others fit, and songs of a
/// picked album lose priority. [signals] add what metadata cannot tell, such
/// as how well a song follows the one before. [exploration] adds a sampled
/// bonus for trying artists, and [weights] multiply the score parts by name
/// (1 when absent). [variety], from 0 to 1, lets chance weigh more than all
/// of that, up to a plain draw.
List<AutoplayPick> rankAutoplayPicks({
  required List<MixSong> session,
  required List<MixSong> candidates,
  required Set<String> dismissedSources,
  required Random random,
  required int limit,
  required double Function(MixSong) plays,
  double Function(MixSong)? preference,
  double Function(MixSong)? exploration,
  List<AutoplaySignal> signals = const [],
  Map<String, double> weights = const {},
  double variety = 0,
}) {
  String songKey(MixSong song) =>
      '${normalizeLookupText(song.artist)}|${normalizeLookupText(song.title)}';
  final sources = {
    for (final song in session) song.source,
    ...dismissedSources,
  };
  final songs = {for (final song in session) songKey(song)};
  final seedArtist = normalizeLookupText(session.first.artist);
  final seedAlbum = normalizeLookupText(session.first.album);

  final genreWeights = <String, double>{};
  var genreTotal = 0.0;
  // Songs back from the session's end, and plays, of each artist.
  final artistDistance = <String, int>{};
  final artistPlays = <String, int>{};
  for (var back = 0; back < session.length; back++) {
    final song = session[session.length - 1 - back];
    final artist = normalizeLookupText(song.artist);
    if (artist.isNotEmpty) {
      artistDistance.putIfAbsent(artist, () => back);
      artistPlays[artist] = (artistPlays[artist] ?? 0) + 1;
    }
    if (back >= _sessionWindow) continue;
    final genres = _genresOf(song.genre);
    if (genres.isEmpty) continue;
    final weight = pow(0.75, back).toDouble();
    genreTotal += weight;
    for (final genre in genres) {
      genreWeights[genre] = (genreWeights[genre] ?? 0) + weight / genres.length;
    }
  }

  final eligible = [
    for (final song in candidates)
      if (song.source.trim().isNotEmpty &&
          sources.add(song.source) &&
          songs.add(songKey(song)))
        song,
  ];
  for (final signal in signals) {
    signal.prepare(session, eligible);
  }

  final scored =
      <
        ({
          MixSong song,
          double score,
          String artist,
          String album,
          Map<String, double> parts,
        })
      >[];
  for (final song in eligible) {
    final artist = normalizeLookupText(song.artist);
    final album = normalizeLookupText(song.album);
    final parts = {'plays': plays(song)};
    if (genreTotal > 0) {
      var fit = 0.0;
      for (final genre in _genresOf(song.genre)) {
        fit += genreWeights[genre] ?? 0;
      }
      parts['genre'] = 6.0 * min(1.0, fit / genreTotal);
    }
    if (seedArtist.isNotEmpty && seedArtist == artist) parts['artist'] = 2;
    if (seedAlbum.isNotEmpty && seedAlbum == album) parts['album'] = 1;
    if (artist.isNotEmpty) {
      final distance = artistDistance[artist];
      if (distance == null) {
        // An artist the session has not reached yet.
        parts['novelty'] = 1;
      } else {
        parts['fatigue'] =
            -6 * pow(0.7, distance) - 1.5 * min(4, artistPlays[artist]!);
      }
    }
    if (preference != null) parts['preference'] = preference(song);
    for (final signal in signals) {
      parts['signal:${signal.name}'] = signal.score(song);
    }
    var fit = exploration?.call(song) ?? 0;
    for (final MapEntry(:key, :value) in parts.entries) {
      fit += (weights[key] ?? 1) * value;
    }
    final score =
        random.nextDouble() * (1.5 + 40 * variety) + (1 - variety) * fit;
    scored.add((
      song: song,
      score: score,
      artist: artist,
      album: album,
      parts: parts,
    ));
  }

  final selected = <AutoplayPick>[];
  // The artists that played last, newest at the end.
  final latest = [for (final song in session) normalizeLookupText(song.artist)];
  final picked = <String>{};
  final pickedAlbums = <String, int>{};
  // The song the next pick follows.
  var before = session.last;
  while (selected.length < limit && scored.isNotEmpty) {
    final spaced = {
      ...latest.skip(max(0, latest.length - (_artistGap - 1))),
      ...picked,
    };
    final totals = [
      for (final entry in scored)
        entry.score - (pickedAlbums[entry.album] ?? 0) * 3,
    ];
    // How each candidate follows the song before it, per signal.
    final transitions = [
      for (final signal in signals)
        [for (final entry in scored) signal.follow(before, entry.song)],
    ];
    for (final (s, values) in transitions.indexed) {
      final weight = weights['follow:${signals[s].name}'] ?? 1;
      for (var i = 0; i < scored.length; i++) {
        totals[i] += weight * values[i];
      }
    }
    int? best;
    // Artists spaced apart first, then only not twice in a row, then the
    // best of what is left.
    for (final rule in [
      spaced,
      {latest.last},
      const <String>{},
    ]) {
      for (var i = 0; i < scored.length; i++) {
        final artist = scored[i].artist;
        if (artist.isNotEmpty && rule.contains(artist)) continue;
        if (best == null || totals[i] > totals[best]) best = i;
      }
      if (best != null) break;
    }
    final next = scored.removeAt(best!);
    selected.add((
      song: next.song,
      parts: {
        ...next.parts,
        for (final (s, values) in transitions.indexed)
          'follow:${signals[s].name}': values[best],
      },
    ));
    before = next.song;
    latest.add(next.artist);
    if (next.artist.isNotEmpty) picked.add(next.artist);
    // Songs of one album, such as a compilation's, stay apart too.
    if (next.album.isNotEmpty) {
      pickedAlbums.update(next.album, (n) => n + 1, ifAbsent: () => 1);
    }
  }
  return selected;
}
