import 'package:flutter/cupertino.dart' show CupertinoTextField;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/features/extensions/extension_controller.dart';
import 'package:noctune/features/extensions/extension_models.dart';
import 'package:noctune/features/lyrics/lyrics_providers.dart';
import 'package:noctune/features/lyrics/lyrics_settings.dart';
import 'package:noctune/features/settings/pages/lyrics_ai_page.dart';
import 'package:noctune/features/settings/pages/lyrics_page.dart';
import 'package:noctune/features/settings/pages/lyrics_providers_page.dart';
import 'package:noctune/third_party/mornye/lyrics/lyrics_output.dart';
import 'package:noctune/third_party/mornye/lyrics/lyrics_output_offset_provider.dart';
import 'package:noctune/third_party/mornye/lyrics/lyrics_translation.dart';
import 'package:noctune/third_party/mornye/lyrics/lyrics_translation_provider.dart';
import 'package:noctune/third_party/mornye/switch.dart';

import 'harness.dart';

class _Keys implements LyricsAiKeyStore {
  final kept = <String, String>{};
  @override
  Future<String?> read(String provider) async => kept[provider];
  @override
  Future<void> write(String provider, String key) async => kept[provider] = key;
  @override
  Future<void> delete(String provider) async => kept.remove(provider);
}

class _Cache extends Fake implements LyricsTranslationCache {
  int songs = 2;
  @override
  Future<int> count() async => songs;
  @override
  Future<void> clear() async => songs = 0;
}

class _Extensions extends ExtensionController {
  @override
  ExtensionState build() => const ExtensionState(
    extensions: [
      InstalledExtension(
        id: 'words',
        name: 'words',
        displayName: 'Words',
        version: '1',
        hasLyricsProvider: true,
      ),
      InstalledExtension(
        id: 'songs',
        name: 'songs',
        displayName: 'Songs',
        version: '1',
      ),
    ],
  );
}

void main() {
  late SettingsHarness app;
  late _Keys keys;
  late _Cache cache;
  setUp(() {
    app = SettingsHarness();
    keys = _Keys();
    cache = _Cache();
  });

  Future<void> open(
    WidgetTester tester,
    Widget page, {
    LyricsOutput? output,
    Size? size,
    double textScale = 1,
  }) async {
    final source = ValueNotifier(output);
    addTearDown(source.dispose);
    await app.pump(
      tester,
      size == null
          ? page
          : MediaQuery(
              data: MediaQueryData(
                size: size,
                textScaler: TextScaler.linear(textScale),
              ),
              child: Align(
                alignment: Alignment.topLeft,
                child: SizedBox.fromSize(size: size, child: page),
              ),
            ),
      overrides: [
        lyricsAiKeyStoreProvider.overrideWithValue(keys),
        lyricsTranslationCacheProvider.overrideWithValue(cache),
        lyricsOutputSourceProvider.overrideWithValue(source),
        extensionControllerProvider.overrideWith(_Extensions.new),
      ],
    );
  }

  LyricsSettings settings() => app.container.read(lyricsSettingsProvider);

  testWidgets('what the lock screen shows waits for its switch', (
    tester,
  ) async {
    await open(tester, const LyricsPage());
    await reveal(tester, find.text('Keep the song title'));
    MornyeSwitch keepTitle() => tester.widget(switchOf('Keep the song title'));
    expect(keepTitle().onChanged, isNull);

    await tapText(tester, 'Lyrics on lock screen');
    expect(settings().lockScreenLyrics, isTrue);
    await tapText(tester, 'Keep the song title');
    expect(settings().lockScreenLyricsKeepTitle, isTrue);

    await tapText(tester, 'Preferred lyrics');
    await tapText(tester, 'Romanization');
    expect(
      settings().lockScreenLyricsPreference,
      LockScreenLyricsPreference.romanization,
    );
  });

  testWidgets('where downloads keep lyrics goes with keeping them', (
    tester,
  ) async {
    await open(tester, const LyricsPage());
    await tapText(tester, 'Lyrics Mode');
    await tapText(tester, 'External .lrc file');
    expect(app.preferences.getString('lyrics_save_mode'), 'external');
    await tapText(tester, 'Embed Lyrics');
    expect(app.preferences.getBool('lyrics_save_downloads'), isFalse);
    expect(find.text('Lyrics Mode'), findsNothing);
  });

  testWidgets('an output keeps a timing of its own', (tester) async {
    await open(
      tester,
      const LyricsPage(),
      output: const LyricsOutput('car', 'My car'),
    );
    expect(find.textContaining('earlier on My car'), findsOneWidget);
    app.container
        .read(lyricsOutputOffsetsProvider.notifier)
        .setOffsetMs(const LyricsOutput('car', 'My car'), 500);
    await tester.pumpAndSettle();
    expect(find.text('0.5 s later'), findsNWidgets(2));
    await reveal(tester, find.byTooltip('Remove'));
    await tester.tap(find.byTooltip('Remove'));
    await tester.pumpAndSettle();
    expect(find.text('Lyrics timing per output'), findsNothing);
    expect(find.text('In sync'), findsOneWidget);
  });

  testWidgets('providers are turned off and saved in their order', (
    tester,
  ) async {
    await open(tester, const LyricsProvidersPage());
    expect(find.text('Enabled (2)'), findsOneWidget);
    expect(find.text('Songs'), findsNothing);
    final switches = find.byType(MornyeSwitch);
    await tester.tap(switches.first);
    await tester.pumpAndSettle();
    expect(find.text('Disabled (1)'), findsOneWidget);
    // The last one stays on.
    await tester.tap(switches.first);
    await tester.pumpAndSettle();
    expect(find.text('Enabled (1)'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Save'));
    await tester.pumpAndSettle();
    expect(app.preferences.getString('lyrics_providers'), 'lrclib,-words');
    expect(
      [
        for (final provider in app.container.read(
          lyricsProvidersInOrderProvider,
        ))
          (provider.id, provider.enabled),
      ],
      [('lrclib', true), ('words', false)],
    );
  });

  testWidgets('AI translation is set up with a key of its own', (tester) async {
    await open(tester, const LyricsAiPage());
    expect(find.textContaining('Add an API key first.'), findsOneWidget);

    await tapText(tester, 'API Key');
    await tester.enterText(find.byType(CupertinoTextField), ' secret-1234 ');
    await tapText(tester, 'Save');
    expect(keys.kept, {'openai': 'secret-1234'});
    expect(find.text('Saved, ends in 1234'), findsOneWidget);
    expect(find.textContaining('Add an API key first.'), findsNothing);
    expect(
      app.preferences.getKeys().any(
        (key) => '${app.preferences.get(key)}'.contains('secret'),
      ),
      isFalse,
    );

    await tapText(tester, 'Translation Mode');
    await tapText(tester, 'Synced');
    expect(settings().lyricsAiWordSync, isTrue);

    await tapText(tester, 'Clear Saved Translations');
    await tapText(tester, 'Clear');
    expect(find.text('No saved translations'), findsOneWidget);
  });

  testWidgets('a server of its own needs a good address', (tester) async {
    await open(tester, const LyricsAiPage());
    await tapText(tester, 'OpenAI');
    await tapText(tester, 'Custom Server');
    expect(settings().lyricsAiProvider, 'custom');

    await tapText(tester, 'Server URL');
    await tester.enterText(find.byType(CupertinoTextField), 'nonsense');
    await tapText(tester, 'Save');
    expect(
      find.text('Enter a URL that starts with http:// or https://'),
      findsOneWidget,
    );
    await tester.enterText(
      find.byType(CupertinoTextField),
      'http://localhost:11434/v1',
    );
    await tapText(tester, 'Save');
    expect(settings().lyricsAiBaseUrl, 'http://localhost:11434/v1');
  });

  for (final (name, page) in [
    ('Lyrics', const LyricsPage()),
    ('AI Translation', const LyricsAiPage()),
    ('Lyrics Provider Priority', const LyricsProvidersPage()),
  ]) {
    testWidgets('$name fits a small phone with large text', (tester) async {
      await open(tester, page, size: const Size(320, 568), textScale: 2);
      expect(tester.takeException(), isNull);
    });
  }
}
