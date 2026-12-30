import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../third_party/mornye/lyrics/lyric_model.dart' as song;
import '../../third_party/mornye/lyrics/lyrics_output_offset_provider.dart';
import '../../third_party/mornye/lyrics/lyrics_romanization.dart';
import '../../third_party/mornye/lyrics/lyrics_translation_provider.dart';
import 'lyrics.dart';
import 'lyrics_offset.dart';
import 'lyrics_settings.dart';
import 'lyrics_source.dart';

/// A song's lyrics as they are shown: with the line in Latin letters and the
/// translation under each line, as the settings have it. Without either they
/// are the very lyrics [lyricsProvider] found.
final shownLyricsProvider =
    Provider.family<AsyncValue<LoadedLyrics?>, LyricsKey>((ref, key) {
      final loaded = ref.watch(lyricsProvider(key));
      final found = loaded.value;
      if (found == null) return loaded;
      // Both the words and what stands beside them follow these.
      ref.watch(lyricsTranslationProvider.select((state) => state.results));
      final settings = ref.watch(lyricsSettingsProvider);
      final shown = _without(
        lyricsAsShown(
          found.lyrics,
          ref.read(lyricsTranslationProvider.notifier).shown,
        ),
        romanization: !settings.playerShowPronunciation,
        translation: !settings.playerShowTranslation,
      );
      return identical(shown, found.lyrics)
          ? loaded
          : loaded.whenData((_) => LoadedLyrics(shown, found.origin));
    });

/// How far ahead of the player the lyrics of a track are, in milliseconds:
/// its own correction, less the delay set for every song or for the output
/// music plays on.
final lyricsTimingProvider = Provider.family<int, int>(
  (ref, trackId) =>
      ref.watch(lyricsOffsetOfProvider(trackId)) -
      ref.watch(lyricsOutputOffsetMsProvider),
);

/// The lyrics the lock screen shows, one text a line: the version asked for
/// where a line has it, and the line as it is sung otherwise. No translation
/// is started for them.
final lockScreenVersionProvider = FutureProvider.family<Lyrics?, LyricsKey>((
  ref,
  key,
) async {
  final version = ref.watch(
    lyricsSettingsProvider.select((s) => s.lockScreenLyricsPreference),
  );
  final found = await ref.watch(lyricsProvider(key).future);
  final lyrics = found?.lyrics;
  if (lyrics == null ||
      !lyrics.synced ||
      version == LockScreenLyricsPreference.original) {
    return lyrics;
  }
  ref.watch(lyricsTranslationProvider.select((state) => state.results));
  var shown = await ref
      .read(lyricsTranslationProvider.notifier)
      .saved(songLyricsOf(lyrics));
  final translation = version == LockScreenLyricsPreference.translation;
  if (!translation) {
    final readers = lyricsReaderScriptsFor();
    shown = lyricsWithOfflineRomanization(
      shown,
      pinyin: lyricsNeedPinyin(shown, readerScripts: readers)
          ? await PinyinDataLoader.shared.load()
          : null,
      readerScripts: readers,
    );
  }
  return Lyrics([
    for (final line in lyricsAsShown(lyrics, (_) => shown).lines)
      switch (line.supplements
          .where((beside) => beside.isTranslation == translation)
          .firstOrNull) {
        final beside? => LyricLine(
          beside.text,
          line.time,
          beside.words,
          line.end,
        ),
        _ => LyricLine(line.text, line.time, line.words, line.end),
      },
  ], synced: true);
});

final _songs = Expando<song.ParsedLyrics>();
final _shown = Expando<Lyrics>();

/// [lyrics] in the form the romanizers and the translator work on. The same
/// lyrics always give the same object, which is what those remember their
/// work by.
song.ParsedLyrics songLyricsOf(Lyrics lyrics) => _songs[lyrics] ??= () {
  final lines = [
    for (final line in lyrics.lines)
      // Unsynced lyrics keep a blank row between verses, which is no line.
      if (lyrics.synced || line.text.isNotEmpty) _songLineOf(line),
  ];
  return song.ParsedLyrics(
    synced: lyrics.synced,
    wordSynced: lyrics.wordSynced,
    lines: lines,
    plainText: lyrics.lines.map((line) => line.text).join('\n'),
  );
}();

bool _hasTwoTexts(LyricLine line) => line.text.contains('\n');

song.LyricLine _songLineOf(LyricLine line) {
  // A file with two texts for one moment gives the line and its translation.
  final [text, ...rest] = line.text.split('\n');
  return song.LyricLine(
    time: line.time ?? Duration.zero,
    end: line.end,
    text: text,
    words: [
      for (final word in line.words)
        song.LyricWord(time: word.time, text: word.text),
    ],
    translation: rest.isEmpty ? null : rest.join('\n'),
  );
}

/// [lyrics] after [change], which gives each line the versions to show.
Lyrics lyricsAsShown(
  Lyrics lyrics,
  song.ParsedLyrics Function(song.ParsedLyrics lyrics) change,
) {
  final before = songLyricsOf(lyrics);
  final after = change(before);
  if (identical(before, after) && !lyrics.lines.any(_hasTwoTexts)) {
    return lyrics;
  }
  return _shown[after] ??= () {
    var at = 0;
    return Lyrics([
      for (final line in lyrics.lines)
        if (!lyrics.synced && line.text.isEmpty)
          line
        else
          _lineOf(line, before.lines[at], after.lines[at++]),
    ], synced: lyrics.synced);
  }();
}

final _parts = Expando<Map<(bool, bool), Lyrics>>();

/// [lyrics] less what is hidden under its lines.
Lyrics _without(
  Lyrics lyrics, {
  required bool romanization,
  required bool translation,
}) {
  bool hides(LyricSupplement beside) =>
      beside.isTranslation ? translation : romanization;
  if (!lyrics.lines.any((line) => line.supplements.any(hides))) return lyrics;
  return (_parts[lyrics] ??= {})[(romanization, translation)] ??= Lyrics([
    for (final line in lyrics.lines)
      LyricLine(line.text, line.time, line.words, line.end, [
        for (final beside in line.supplements)
          if (!hides(beside)) beside,
      ]),
  ], synced: lyrics.synced);
}

LyricLine _lineOf(LyricLine line, song.LyricLine before, song.LyricLine after) {
  if (identical(before, after) && !_hasTwoTexts(line)) return line;
  List<LyricWord> words(List<song.LyricWord> words) => [
    for (final word in words) LyricWord(word.text, word.time),
  ];
  return LyricLine(after.text, line.time, words(after.words), line.end, [
    if (after.romanization case final text? when text.trim().isNotEmpty)
      LyricSupplement(text, words: words(after.romanizationWords)),
    if (after.translation case final text? when text.trim().isNotEmpty)
      LyricSupplement(
        text,
        words: words(after.translationWords),
        isTranslation: true,
      ),
  ]);
}
