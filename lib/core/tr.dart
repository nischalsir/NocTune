import 'package:intl/date_symbol_data_local.dart' show initializeDateFormatting;
import 'package:intl/intl.dart' show Intl;

import 'translations/translations.dart';

/// The language the app's own words are in, as its code, such as `en`.
String appLanguage = 'en';

/// [appLanguage] for a `DateFormat`: the names of days and months are read
/// the first time one is written.
String get dateLanguage {
  _dates;
  return appLanguage;
}

final _dates = initializeDateFormatting();

/// [english] in the language of the app, or as it is where there is no
/// translation. `{name}` stands for the value of that name, and
/// `{count, plural, =1{1 day} other{{count} days}}` for the words that go
/// with a number.
String tr(String english, [Map<String, Object> values = const {}]) =>
    trIn(appLanguage, english, values);

/// [tr] in another [language] than the app's own.
String trIn(
  String language,
  String english, [
  Map<String, Object> values = const {},
]) {
  final translated = translations[language]?[english];
  final text = translated ?? english;
  return text.contains('{')
      ? _fill(text, values, translated == null ? 'en' : language)
      : text;
}

String _fill(String text, Map<String, Object> values, String language) {
  final filled = StringBuffer();
  var at = 0;
  while (true) {
    final open = text.indexOf('{', at);
    if (open < 0) return (filled..write(text.substring(at))).toString();
    filled.write(text.substring(at, open));
    at = _closing(text, open) + 1;
    final inside = text.substring(open + 1, at - 1);
    final comma = inside.indexOf(',');
    if (comma < 0) {
      filled.write(values[inside] ?? '{$inside}');
    } else {
      final forms = _forms(
        inside.substring(inside.indexOf(',', comma + 1) + 1),
      );
      final count = values[inside.substring(0, comma)]! as int;
      filled.write(_fill(_form(forms, count, language), values, language));
    }
  }
}

/// Where the bracket opened at [open] closes.
int _closing(String text, int open) {
  var depth = 0;
  for (var i = open; ; i++) {
    if (text[i] == '{') depth++;
    if (text[i] == '}' && --depth == 0) return i;
  }
}

/// `=1{1 day} other{{count} days}` by name.
Map<String, String> _forms(String text) {
  final forms = <String, String>{};
  var at = 0;
  while (true) {
    final open = text.indexOf('{', at);
    if (open < 0) return forms;
    final close = _closing(text, open);
    forms[text.substring(at, open).trim()] = text.substring(open + 1, close);
    at = close + 1;
  }
}

String _form(Map<String, String> forms, int count, String language) =>
    forms['=$count'] ??
    Intl.pluralLogic(
      count,
      locale: language,
      zero: forms['zero'],
      one: forms['one'],
      two: forms['two'],
      few: forms['few'],
      many: forms['many'],
      other: forms['other']!,
    );
