import 'dart:ui' show PlatformDispatcher;

import 'kept_options.dart';

/// What [languageOption] is while the app follows the phone's language.
const systemLanguage = 'system';

/// The language the app speaks: [systemLanguage] or a code of [appLanguages].
const languageOption = KeptOption('app_language', systemLanguage);

/// The languages the app speaks, by code, each under its own name.
const appLanguages = {
  'en': 'English',
  'es': 'Español',
  'pt': 'Português',
  'ru': 'Русский',
  'ar': 'العربية',
  'hi': 'हिन्दी',
  'ne': 'नेपाली',
};

/// The code of the language to use for [chosen].
String resolveLanguage(String chosen) {
  if (appLanguages.containsKey(chosen)) return chosen;
  for (final locale in PlatformDispatcher.instance.locales) {
    if (appLanguages.containsKey(locale.languageCode)) {
      return locale.languageCode;
    }
  }
  return 'en';
}
