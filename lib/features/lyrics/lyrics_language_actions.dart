// From Mornye (lib/widgets/lyrics_options_button.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune: the rows are part
// of its own menu, and translations are not saved into the songs.

import 'dart:async' show unawaited;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/tr.dart';
import '../../third_party/mornye/lyrics/lyric_model.dart' show ParsedLyrics;
import '../../third_party/mornye/lyrics/lyrics_ai_client.dart';
import '../../third_party/mornye/lyrics/lyrics_ai_words.dart';
import '../../third_party/mornye/lyrics/lyrics_translation.dart';
import '../../third_party/mornye/lyrics/lyrics_translation_languages.dart';
import '../../third_party/mornye/lyrics/lyrics_translation_provider.dart';
import '../settings/settings_page_frame.dart' show showSettingsMessage;
import 'lyrics.dart';
import 'lyrics_settings.dart';
import 'shown_lyrics.dart';

/// One row of the lyrics menu.
typedef LyricsLanguageAction = (IconData, String, VoidCallback);

/// What the lyrics menu offers for how [lyrics] sound and what they mean:
/// romanization and translation shown or hidden, and AI translation once a
/// provider is set up.
List<LyricsLanguageAction> lyricsLanguageActions(
  BuildContext context,
  WidgetRef ref,
  Lyrics lyrics,
) {
  final original = songLyricsOf(lyrics);
  final settings = ref.read(lyricsSettingsProvider);
  final options = ref.read(lyricsSettingsProvider.notifier);
  final translations = ref.read(lyricsTranslationProvider.notifier);
  final shown = translations.shown(original);
  final pronunciation = shown.lines.any(
    (line) => line.romanization?.trim().isNotEmpty == true,
  );
  final translation = lyricsHaveTranslation(shown);
  final source = LyricsTranslationSource.cached(original);
  final job = ref.read(lyricsTranslationProvider).job;
  final ready = lyricsAiReady(
    settings,
    ref.read(lyricsAiKeyProvider(settings.lyricsAiProvider)).value ?? '',
  );
  final inTarget = translations.inTargetLanguage(original);
  final showsBoth = settings.playerShowPronunciation;
  final romanizedMain = settings.lyricsRomanizedMainLine;

  Future<void> translate() => _translate(context, ref, original);

  return [
    if (pronunciation) ...[
      // The line under the main one: the original while they are swapped.
      (
        showsBoth ? CupertinoIcons.eye_slash : CupertinoIcons.eye,
        tr(switch ((romanizedMain, showsBoth)) {
          (true, true) => 'Hide Original',
          (true, false) => 'Show Original',
          (false, true) => 'Hide Pronunciation',
          (false, false) => 'Show Pronunciation',
        }),
        () => options.set(LyricsSettings.showRomanization, !showsBoth),
      ),
      (
        CupertinoIcons.arrow_up_arrow_down,
        tr(
          romanizedMain ? 'Original as main line' : 'Romanization as main line',
        ),
        () {
          // The original moves under the romanization, so that line shows.
          if (!romanizedMain && !showsBoth) {
            options.set(LyricsSettings.showRomanization, true);
          }
          options.set(LyricsSettings.romanizedMainLine, !romanizedMain);
        },
      ),
    ],
    if (translation)
      (
        CupertinoIcons.globe,
        tr(
          settings.playerShowTranslation
              ? 'Hide Translation'
              : 'Show Translation',
        ),
        () => options.set(
          LyricsSettings.showTranslation,
          !settings.playerShowTranslation,
        ),
      ),
    if (job != null)
      (CupertinoIcons.xmark, tr('Cancel Translation'), translations.cancel)
    else if (ready && !source.isEmpty) ...[
      // The language from settings applies at once; the picker is only for
      // another language. Lyrics already in it, or translated into it, only
      // offer the picker.
      if (!inTarget)
        (
          CupertinoIcons.sparkles,
          tr('Translate to {language}', {
            'language': translations.targetFor(original).nativeName,
          }),
          () => unawaited(translate()),
        ),
      (
        CupertinoIcons.globe,
        tr(inTarget ? 'Translate Into…' : 'Other Language…'),
        () async {
          if (await _chooseLanguage(context, ref, original)) await translate();
        },
      ),
    ],
  ];
}

/// Picks the language [lyrics] are translated into, which stays with this
/// song alone. False when none was picked.
Future<bool> _chooseLanguage(
  BuildContext context,
  WidgetRef ref,
  ParsedLyrics lyrics,
) async {
  final translations = ref.read(lyricsTranslationProvider.notifier);
  final provider = LyricsAiProvider.fromId(
    ref.read(lyricsSettingsProvider).lyricsAiProvider,
  );
  final picked = await showLyricsLanguagePicker(
    context,
    title: tr('Translate Into'),
    subtitle: tr('The lyrics are sent to {provider}.', {
      'provider': lyricsAiProviderName(provider),
    }),
    selected: translations.songLanguage(lyrics) ?? '',
    appDefaultLabel: tr('Default ({language})', {
      'language': translations.settingsTargetFor(lyrics).nativeName,
    }),
  );
  if (picked == null || !context.mounted) return false;
  translations.chooseSongLanguage(lyrics, picked);
  return true;
}

/// Translates into the song's language, and says what went wrong.
Future<void> _translate(
  BuildContext context,
  WidgetRef ref,
  ParsedLyrics lyrics,
) async {
  final translations = ref.read(lyricsTranslationProvider.notifier);
  final code = translations.targetFor(lyrics).code;
  if (!ref.read(lyricsSettingsProvider).playerShowTranslation) {
    ref
        .read(lyricsSettingsProvider.notifier)
        .set(LyricsSettings.showTranslation, true);
  }
  final outcome = await translations.translate(lyrics, language: code);
  if (!context.mounted || outcome.cancelled || outcome.busy) return;
  final message = switch (outcome) {
    LyricsTranslationOutcome(:final error?) => lyricsAiErrorMessage(error),
    LyricsTranslationOutcome(unchanged: true) => tr(
      'These lyrics are already in {language}',
      {'language': lyricsTranslationLanguageFor(code)?.nativeName ?? code},
    ),
    LyricsTranslationOutcome(:final missing) when missing > 0 => tr(
      '{count, plural, =1{1 line} other{{count} lines}} could not be translated',
      {'count': missing},
    ),
    _ => null,
  };
  if (message != null) showSettingsMessage(context, message);
}
