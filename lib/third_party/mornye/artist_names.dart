// From Mornye (lib/utils/artist_utils.dart), https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder. Changed for NocTune: only the splitting of artist credits is kept.

final RegExp _artistNameSplitPattern = RegExp(
  r'\s*[,;\u0000]\s*|\s+&\s+|\s+x\s+|\s+\b(?:feat(?:uring|ured|ure)?|ft|with)\.?(?=\s|$)\s*',
  caseSensitive: false,
);

/// Group names that hold a separator. A credit that names one completely
/// keeps it whole, also beside other artists. Flat credits without IDs are
/// ambiguous, so only these names are kept.
const knownArtistNamesWithSeparators = [
  'Above & Beyond',
  'Belle & Sebastian',
  'Blood, Sweat & Tears',
  'Brooks & Dunn',
  'Chase & Status',
  'Crosby, Stills & Nash',
  'Crosby, Stills, Nash & Young',
  'Daryl Hall & John Oates',
  'Earth, Wind & Fire',
  'Echo & the Bunnymen',
  'Emerson, Lake & Palmer',
  'Hall & Oates',
  'Iron & Wine',
  'Kool & the Gang',
  'Mumford & Sons',
  'Peter, Paul and Mary',
  'Peter, Paul & Mary',
  'Sam & Dave',
  'Simon & Garfunkel',
  'Sly & the Family Stone',
  'Tyler, the Creator',
];

final _artistGroupKeys = {
  for (final name in knownArtistNamesWithSeparators) name.toLowerCase(),
};
final _maxArtistGroupParts = knownArtistNamesWithSeparators
    .map((name) => name.split(_artistNameSplitPattern).length)
    .reduce((a, b) => a > b ? a : b);

/// [raw] cut at each separator into credits, a group name being one credit.
/// The separator after each credit is kept, so "&" can be rejoined.
List<({int start, int end, String join})> _artistCredits(String raw) {
  final starts = [0];
  final ends = <int>[];
  final joins = <String>[];
  for (final match in _artistNameSplitPattern.allMatches(raw)) {
    ends.add(match.start);
    starts.add(match.end);
    joins.add(match[0]!.trim());
  }
  ends.add(raw.length);
  joins.add('');
  String part(int index) =>
      raw.substring(starts[index], ends[index]).trim().toLowerCase();

  final credits = <({int start, int end, String join})>[];
  for (var i = 0; i < starts.length;) {
    var last = i;
    if (joins[i] == ',' || joins[i] == '&') {
      var key = part(i);
      for (
        var j = i + 1;
        j < starts.length && j - i < _maxArtistGroupParts;
        j++
      ) {
        final join = joins[j - 1];
        if (join != ',' && join != '&') break;
        key += '${join == ',' ? ',' : ' &'} ${part(j)}';
        if (_artistGroupKeys.contains(key)) last = j;
      }
    }
    credits.add((start: starts[i], end: ends[last], join: joins[last]));
    i = last + 1;
  }
  return credits;
}

/// The names of [credits], with credits joined by "&" kept as one name
/// unless [splitAmpersands].
List<String> _artistCreditNames(
  String raw,
  List<({int start, int end, String join})> credits, {
  required bool splitAmpersands,
}) {
  final names = <String>[];
  int? start;
  for (final credit in credits) {
    start ??= credit.start;
    if (!splitAmpersands && credit.join == '&') continue;
    final name = raw.substring(start, credit.end).trim();
    if (name.isNotEmpty) names.add(name);
    start = null;
  }
  return names;
}

/// The artists an artist string credits, in order and each once: "A, B",
/// "A & B", "A feat. B", "A x B" and several tag values each list two. Known
/// group names that hold a separator stay whole.
List<String> splitArtistNames(String rawArtists) {
  final raw = rawArtists.trim();
  if (raw.isEmpty) return const [];
  final names = _artistCreditNames(
    raw,
    _artistCredits(raw),
    splitAmpersands: true,
  );
  final seen = <String>{};
  final unique = [
    for (final name in names)
      if (seen.add(name.toLowerCase())) name,
  ];
  return unique.isEmpty ? [raw] : unique;
}
