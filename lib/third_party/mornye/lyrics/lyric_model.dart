// From Mornye (lib/utils/lyrics_parser.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder. Changed for NocTune:
// only what a song's lyrics are made of; NocTune reads the files itself.

class LyricWord {
  final Duration time;
  final Duration? end;
  final String text;

  const LyricWord({required this.time, this.end, required this.text});
}

class LyricVoice {
  final String id;
  final int index;
  final bool isGroup;

  const LyricVoice({
    required this.id,
    required this.index,
    this.isGroup = false,
  });
}

class LyricLine {
  final Duration time;
  final Duration? end;
  final String text;
  final List<LyricWord> words;
  final String? romanization;
  final List<LyricWord> romanizationWords;
  final String? translation;
  final List<LyricWord> translationWords;
  final LyricVoice? voice;
  final bool isBackground;

  /// Links backing vocals to their lead even when another singer overlaps.
  final int? vocalGroup;

  const LyricLine({
    required this.time,
    this.end,
    required this.text,
    this.words = const [],
    this.romanization,
    this.romanizationWords = const [],
    this.translation,
    this.translationWords = const [],
    this.voice,
    this.isBackground = false,
    this.vocalGroup,
  });

  bool get hasWordTiming => words.isNotEmpty;

  /// This line showing [translation] instead of its own, and [romanization]
  /// when one is given.
  LyricLine withTranslation(
    String? translation, {
    String? romanization,
    List<LyricWord>? romanizationWords,
    List<LyricWord>? translationWords,
  }) => LyricLine(
    time: time,
    end: end,
    text: text,
    words: words,
    romanization: romanization ?? this.romanization,
    romanizationWords:
        romanizationWords ??
        (romanization == null || romanization == this.romanization
            ? this.romanizationWords
            : const []),
    translation: translation,
    translationWords:
        translationWords ??
        (translation == this.translation ? this.translationWords : const []),
    voice: voice,
    isBackground: isBackground,
    vocalGroup: vocalGroup,
  );
}

class ParsedLyrics {
  final bool synced;
  final bool wordSynced;
  final List<LyricLine> lines;
  final String plainText;
  final String? writers;
  final String? provider;

  const ParsedLyrics({
    required this.synced,
    required this.wordSynced,
    required this.lines,
    required this.plainText,
    this.writers,
    this.provider,
  });

  bool get isEmpty => lines.isEmpty && plainText.trim().isEmpty;

  static const ParsedLyrics empty = ParsedLyrics(
    synced: false,
    wordSynced: false,
    lines: [],
    plainText: '',
  );
}
