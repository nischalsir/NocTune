import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/core/language.dart';
import 'package:noctune/core/tr.dart';
import 'package:noctune/core/translations/translations.dart';

final _plural = RegExp(r'\{(\w+),\s*plural');
final _name = RegExp(r'\{(\w+)[,}]');

Set<String> _names(RegExp pattern, String text) => {
  for (final match in pattern.allMatches(text)) match[1]!,
};

void main() {
  test('every language of the choice has its words', () {
    expect({'en', ...translations.keys}, unorderedEquals(appLanguages.keys));
    for (final words in translations.values) {
      expect(words.length, greaterThan(2000));
    }
  });

  test('a translation can be filled in with what the English one is', () {
    for (final MapEntry(key: language, value: words) in translations.entries) {
      for (final MapEntry(key: english, value: translated) in words.entries) {
        final counts = _names(_plural, english);
        // One text gives its number as a plain value, and it is a whole one.
        if (english == 'Up to {count} tracks at once') counts.add('count');
        expect(
          counts,
          containsAll(_names(_plural, translated)),
          reason: '$language: $translated',
        );
        final names = {...counts, ..._names(_name, translated)};
        for (final count in [0, 1, 2, 3, 5, 11, 21, 100]) {
          final filled = trIn(language, english, {
            for (final name in names)
              name: counts.contains(name) ? count : '<$name>',
          });
          expect(
            filled,
            allOf(isNotEmpty, isNot(contains('plural')), isNot(contains('{'))),
            reason: '$language: $translated',
          );
        }
      }
    }
  });

  test('the words follow the number as each language wants it', () {
    const songs = '{count, plural, =1{1 song} other{{shown} songs}}';
    String of(String language, int count) =>
        trIn(language, songs, {'count': count, 'shown': count});
    expect(of('en', 1), '1 song');
    expect(of('es', 1), '1 canción');
    expect(of('ru', 1), '1 песня');
    expect(of('ru', 3), '3 песни');
    expect(of('ru', 5), '5 песен');
    expect(of('ru', 21), '21 песня');
  });
}
