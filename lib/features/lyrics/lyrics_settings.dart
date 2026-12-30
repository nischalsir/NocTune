import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../app/providers.dart';
import '../../core/kept_options.dart';

/// Which version of a line the lock screen shows, where there is one.
enum LockScreenLyricsPreference { original, romanization, translation }

typedef LyricsOption<T extends Object> = KeptOption<T>;

/// How lyrics look, what stands beside them, where else they show and how
/// they are saved.
@immutable
class LyricsSettings {
  const LyricsSettings([this._chosen = const {}]);

  factory LyricsSettings.load(SharedPreferences prefs) => LyricsSettings({
    for (final option in all) option.key: ?prefs.get(option.key),
  });

  static const blur = LyricsOption('lyrics_blur', 1.0);
  static const offset = LyricsOption('lyrics_timing_all_ms', 0);
  static const playerLine = LyricsOption('player_lyric_line', true);
  static const playerLineTranslation = LyricsOption(
    'player_lyric_line_translation',
    false,
  );
  static const romanize = LyricsOption('lyrics_romanize', false);
  static const romanizedMainLine = LyricsOption(
    'lyrics_romanized_main_line',
    false,
  );
  static const showRomanization = LyricsOption(
    'lyrics_show_romanization',
    true,
  );
  static const showTranslation = LyricsOption('lyrics_show_translation', true);
  static const lockScreen = LyricsOption('lock_screen_lyrics', false);
  static const lockScreenVersion = LyricsOption(
    'lock_screen_lyrics_version',
    'original',
  );
  static const lockScreenKeepTitle = LyricsOption(
    'lock_screen_lyrics_keep_title',
    false,
  );
  static const lockScreenNotification = LyricsOption(
    'lock_screen_lyrics_notification',
    false,
  );
  static const lockScreenWidget = LyricsOption(
    'lock_screen_lyrics_widget',
    false,
  );
  static const aiProvider = LyricsOption('lyrics_ai_provider', 'openai');
  static const aiBaseUrl = LyricsOption('lyrics_ai_base_url', '');
  static const aiModel = LyricsOption('lyrics_ai_model', '');
  static const aiInstruction = LyricsOption('lyrics_ai_instruction', '');
  static const aiRomanize = LyricsOption('lyrics_ai_romanize', false);
  static const aiWordSync = LyricsOption('lyrics_ai_word_sync', false);
  static const translationLanguage = LyricsOption(
    'lyrics_translation_language',
    '',
  );
  static const secondLanguage = LyricsOption(
    'lyrics_translation_second_language',
    '',
  );
  static const autoTranslate = LyricsOption('lyrics_auto_translate', false);
  static const saveWithDownloads = LyricsOption('lyrics_save_downloads', true);
  static const saveMode = LyricsOption('lyrics_save_mode', 'both');
  static const providers = LyricsOption('lyrics_providers', '');
  static const bestTiming = LyricsOption('lyrics_best_timing', false);

  static const all = <LyricsOption>[
    blur,
    offset,
    playerLine,
    playerLineTranslation,
    romanize,
    romanizedMainLine,
    showRomanization,
    showTranslation,
    lockScreen,
    lockScreenVersion,
    lockScreenKeepTitle,
    lockScreenNotification,
    lockScreenWidget,
    aiProvider,
    aiBaseUrl,
    aiModel,
    aiInstruction,
    aiRomanize,
    aiWordSync,
    translationLanguage,
    secondLanguage,
    autoTranslate,
    saveWithDownloads,
    saveMode,
    providers,
    bestTiming,
  ];

  static final keys = [for (final option in all) option.key];

  static const maxBlur = 1.5;

  /// The furthest lyrics can be moved for every song, either way.
  static const maxOffsetMs = 2000;

  /// What was chosen, by [LyricsOption.key].
  final Map<String, Object> _chosen;

  T of<T extends Object>(LyricsOption<T> option) =>
      switch (_chosen[option.key]) {
        final T value => value,
        _ => option.initial,
      };

  LyricsSettings having<T extends Object>(LyricsOption<T> option, T value) =>
      LyricsSettings({..._chosen, option.key: value});

  /// How far out of focus the lines not being sung are; 1 is the usual, 0
  /// leaves them sharp.
  double get lyricsBlur => of(blur).clamp(0, maxBlur).toDouble();

  /// How much later lyrics follow the music, for sound that reaches the ears
  /// late, such as over Bluetooth. Below zero they come earlier.
  int get lyricsOffsetMs => of(offset).clamp(-maxOffsetMs, maxOffsetMs);

  /// Whether the player shows the line being sung under the artist.
  bool get playerShowLyricSnippet => of(playerLine);
  bool get playerLyricSnippetTranslation => of(playerLineTranslation);

  /// Whether lines in other alphabets also stand in Latin letters.
  bool get lyricsRomanize => of(romanize);
  bool get lyricsRomanizedMainLine => of(romanizedMainLine);

  /// Whether the player shows what it has under each line: the other of the
  /// line and its romanization, and the translation.
  bool get playerShowPronunciation => of(showRomanization);
  bool get playerShowTranslation => of(showTranslation);

  bool get lockScreenLyrics => of(lockScreen);
  LockScreenLyricsPreference get lockScreenLyricsPreference =>
      LockScreenLyricsPreference.values.asNameMap()[of(lockScreenVersion)] ??
      LockScreenLyricsPreference.original;
  bool get lockScreenLyricsKeepTitle => of(lockScreenKeepTitle);
  bool get lockScreenLyricsInNotification => of(lockScreenNotification);
  bool get lockScreenLyricsInWidget => of(lockScreenWidget);

  /// The service that translates, with a key of the listener's own. The key
  /// is in secure storage, never here.
  String get lyricsAiProvider => of(aiProvider);
  String get lyricsAiBaseUrl => of(aiBaseUrl);
  String get lyricsAiModel => of(aiModel);
  String get lyricsAiInstruction => of(aiInstruction);
  bool get lyricsAiRomanize => of(aiRomanize);
  bool get lyricsAiWordSync => of(aiWordSync);

  /// Empty for the language of the app.
  String get lyricsTranslationLanguage => of(translationLanguage);

  /// For songs already in [lyricsTranslationLanguage]; empty for none.
  String get lyricsTranslationSecondLanguage => of(secondLanguage);
  bool get lyricsAutoTranslate => of(autoTranslate);

  /// Whether downloads keep the lyrics found for them, and where: `embed`
  /// inside the song, `external` in a file beside it, or `both`.
  bool get embedLyrics => of(saveWithDownloads);

  ///
  /// These, [providers] and [bestTiming] are read by the Android side too,
  /// where lyrics are fetched and saved: see `LyricsChoices` there.
  String get lyricsMode => of(saveMode);

  /// Whether every provider is asked for lyrics timed as closely as can be,
  /// rather than the first that has any.
  bool get lyricsPreferBestTiming => of(bestTiming);
}

class LyricsSettingsController extends Notifier<LyricsSettings> {
  @override
  LyricsSettings build() =>
      LyricsSettings.load(ref.watch(sharedPreferencesProvider));

  /// Changes one choice, and keeps it for the next launch.
  void set<T extends Object>(LyricsOption<T> option, T value) {
    state = state.having(option, value);
    keepOption(ref.read(sharedPreferencesProvider), option.key, value);
  }
}

final lyricsSettingsProvider =
    NotifierProvider<LyricsSettingsController, LyricsSettings>(
      LyricsSettingsController.new,
    );
