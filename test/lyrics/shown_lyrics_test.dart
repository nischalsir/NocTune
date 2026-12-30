import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/app/providers.dart';
import 'package:noctune/data/models/track.dart';
import 'package:noctune/features/lyrics/lyrics.dart';
import 'package:noctune/features/lyrics/lyrics_offset.dart';
import 'package:noctune/features/lyrics/lyrics_settings.dart';
import 'package:noctune/features/lyrics/lyrics_source.dart';
import 'package:noctune/features/lyrics/shown_lyrics.dart';
import 'package:noctune/third_party/mornye/lyrics/lyrics_ai_client.dart';
import 'package:noctune/third_party/mornye/lyrics/lyrics_output.dart';
import 'package:noctune/third_party/mornye/lyrics/lyrics_output_offset_provider.dart';
import 'package:noctune/third_party/mornye/lyrics/lyrics_translation_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/foundation.dart';

class _NoKeys implements LyricsAiKeyStore {
  @override
  Future<String?> read(String provider) async => null;
  @override
  Future<void> write(String provider, String key) async {}
  @override
  Future<void> delete(String provider) async {}
}

void main() {
  const LyricsKey key = (trackId: 7, uri: '');

  test('the player and the library mean the same lyrics by a song', () {
    Track song(int id, String uri) => Track(
      id: id,
      uri: uri,
      fileName: 'a.mp3',
      folder: '/music',
      title: 'a',
      duration: Duration.zero,
      dateAdded: DateTime(2026),
      dateModified: DateTime(2026),
    );
    expect(
      lyricsKeyOf(song(7, '/music/a.mp3')),
      lyricsKeyOf(song(7, 'file:///music/a.mp3')),
    );
    expect(
      lyricsKeyOf(song(0, 'https://a')),
      isNot(lyricsKeyOf(song(0, 'https://b'))),
    );
  });

  Future<ProviderContainer> open(
    String text, {
    Map<String, Object> saved = const {},
    ValueListenable<LyricsOutput?>? output,
  }) async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues(saved);
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(
          await SharedPreferences.getInstance(),
        ),
        lyricsAiKeyStoreProvider.overrideWithValue(_NoKeys()),
        lyricsOutputSourceProvider.overrideWithValue(
          output ?? ValueNotifier(null),
        ),
        lyricsProvider.overrideWith(
          (ref, key) => LoadedLyrics(parseLyrics(text)!, LyricsOrigin.sidecar),
        ),
      ],
    );
    addTearDown(container.dispose);
    container.listen(shownLyricsProvider(key), (_, _) {});
    await container.read(lyricsProvider(key).future);
    return container;
  }

  Lyrics shown(ProviderContainer container) =>
      container.read(shownLyricsProvider(key)).value!.lyrics;

  test('lyrics in Latin letters are shown as they are', () async {
    final container = await open('[00:01.00]Hello\n[00:02.00]World');
    expect(
      shown(container),
      same(container.read(lyricsProvider(key)).value!.lyrics),
    );
  });

  test('Cyrillic lines are romanized, swapped and hidden', () async {
    final container = await open('[00:01.00]Привет\n[00:02.00]World');
    final settings = container.read(lyricsSettingsProvider.notifier);
    // Only when asked for.
    expect(shown(container).lines.first.supplements, isEmpty);

    settings.set(LyricsSettings.romanize, true);
    final line = shown(container).lines.first;
    expect(line.text, 'Привет');
    expect(line.supplements.single.isTranslation, isFalse);
    final romanized = line.supplements.single.text;
    expect(romanized, matches(RegExp(r'^[ -~]+$')));
    expect(shown(container).lines.last.supplements, isEmpty);

    settings.set(LyricsSettings.romanizedMainLine, true);
    expect(shown(container).lines.first.text, romanized);
    expect(shown(container).lines.first.supplements.single.text, 'Привет');

    settings.set(LyricsSettings.showRomanization, false);
    expect(shown(container).lines.first.text, romanized);
    expect(shown(container).lines.first.supplements, isEmpty);

    settings.set(LyricsSettings.romanize, false);
    expect(shown(container).lines.first.text, 'Привет');
  });

  test("a file's own translation stands under its line", () async {
    final container = await open(
      '[00:01.00]Hola\n[00:01.00]Hello\n[00:02.00]Fin',
    );
    final line = shown(container).lines.first;
    expect(line.text, 'Hola');
    expect(line.supplements.single.text, 'Hello');
    expect(line.supplements.single.isTranslation, isTrue);

    container
        .read(lyricsSettingsProvider.notifier)
        .set(LyricsSettings.showTranslation, false);
    expect(shown(container).lines.first.text, 'Hola');
    expect(shown(container).lines.first.supplements, isEmpty);
  });

  test('the timing adds up the song, all songs and the output', () async {
    final output = ValueNotifier<LyricsOutput?>(null);
    addTearDown(output.dispose);
    final container = await open('[00:01.00]Hello', output: output);
    int timing() => container.read(lyricsTimingProvider(7));
    expect(timing(), 0);

    // A song's own correction brings lyrics forward, the others hold back.
    container.read(lyricsOffsetProvider.notifier).set(7, 300);
    container
        .read(lyricsSettingsProvider.notifier)
        .set(LyricsSettings.offset, 200);
    expect(timing(), 100);

    const car = LyricsOutput('car', 'My car');
    container.read(lyricsOutputOffsetsProvider.notifier).setOffsetMs(car, 1000);
    expect(timing(), 100);
    output.value = car;
    expect(timing(), -700);
    container.read(lyricsOutputOffsetsProvider.notifier).forget(car.key);
    expect(timing(), 100);
  });

  test(
    'the lock screen gets the version asked for, where there is one',
    () async {
      final container = await open(
        '[00:01.00]Привет\n[00:02.00]World',
        saved: {LyricsSettings.lockScreenVersion.key: 'romanization'},
      );
      final lyrics = await container.read(
        lockScreenVersionProvider(key).future,
      );
      expect(lyrics!.lines.first.text, matches(RegExp(r'^[ -~]+$')));
      expect(lyrics.lines.last.text, 'World');
      expect(lyrics.lines.first.supplements, isEmpty);
    },
  );

  test('every choice survives a restart', () async {
    final container = await open('[00:01.00]Hello');
    final settings = container.read(lyricsSettingsProvider.notifier);
    for (final option in LyricsSettings.all) {
      settings.set<Object>(option, switch (option.initial) {
        final bool value => !value,
        int() => 700,
        double() => 0.5,
        _ => 'x',
      });
    }
    final again = LyricsSettings.load(await SharedPreferences.getInstance());
    for (final option in LyricsSettings.all) {
      expect(
        again.of<Object>(option),
        isNot(option.initial),
        reason: option.key,
      );
    }
    expect(again.lyricsBlur, 0.5);
    expect(LyricsAiProvider.fromId('x'), LyricsAiProvider.openAi);
  });
}
