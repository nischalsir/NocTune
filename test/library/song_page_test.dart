import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/app/providers.dart';
import 'package:noctune/core/tags/tag_editor.dart';
import 'package:noctune/data/models/track.dart';
import 'package:noctune/features/extensions/extension_channel.dart';
import 'package:noctune/features/extensions/extension_controller.dart';
import 'package:noctune/features/library/song_page/song_page.dart';
import 'package:noctune/features/library/song_page/song_words.dart';
import 'package:noctune/features/library/track_menu.dart';
import 'package:noctune/features/playback/analysis/audio_analysis.dart';
import 'package:path/path.dart' as p;

import '../core/tags/tag_fixtures.dart';
import '../playback/fake_analysis.dart';
import '../settings/harness.dart';

const _lyrics = '[00:10.00]First line\n[00:20.00]Second line';

class _Repository extends FakeRepository {
  List<Track> songs = [];
  final imported = <int, String?>{};

  @override
  Stream<void> get changes => const Stream.empty();

  @override
  Future<List<Track>> tracksByIds(List<int> ids) async => [
    for (final song in songs)
      if (ids.contains(song.id)) song,
  ];

  @override
  Future<String?> importedLyrics(int trackId) async => imported[trackId];

  @override
  Future<void> setImportedLyrics(int trackId, String? raw) async =>
      imported[trackId] = raw;
}

class _Handler extends FakeHandler {
  @override
  // ignore: overridden_fields
  final playbackState = BaseAudioHandler().playbackState;
  final sought = <Duration>[];

  @override
  Future<void> seek(Duration position) async => sought.add(position);
}

class _Channel extends ExtensionChannel {
  const _Channel(this.words);

  final String? words;

  @override
  bool get isSupported => true;

  @override
  Future<String?> fetchLyrics({
    required String title,
    required String artist,
    required String album,
    required Duration duration,
  }) async => words;
}

class _Harness extends SettingsHarness {
  _Harness({super.kept = const {'theme_style': 'material'}});

  @override
  // ignore: overridden_fields
  final _Repository repository = _Repository();
  @override
  // ignore: overridden_fields
  final _Handler handler = _Handler();
}

void main() {
  late Directory folder;
  final copied = <String>[];

  setUp(() {
    folder = Directory.systemTemp.createTempSync('song_page');
    copied.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            copied.add((call.arguments as Map)['text'] as String);
          }
          return null;
        });
  });
  tearDown(() => folder.deleteSync(recursive: true));

  /// A song with a real file, which says [tags].
  Track song(int id, String title, [Map<TagField, String> tags = const {}]) {
    final plain = File(p.join(folder.path, 'plain.flac'))
      ..writeAsBytesSync(flacFile());
    final path = p.join(folder.path, '$title.flac');
    writeTagsTo(plain.path, path, TagEdit(fields: tags));
    return Track(
      id: id,
      uri: path,
      fileName: '$title.flac',
      folder: folder.path,
      title: title,
      artist: 'Ada',
      album: 'Album',
      trackNumber: id,
      duration: const Duration(minutes: 3),
      sampleRate: 44100,
      bitDepth: 16,
      codec: 'flac',
      sizeBytes: 3500000,
      dateAdded: DateTime(2026),
      dateModified: DateTime(2026),
    );
  }

  /// Lets files be read, which takes real time, and what moves come to rest.
  Future<void> rest(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 60)),
      );
      await tester.pump(const Duration(milliseconds: 150));
    }
  }

  Future<_Harness> open(
    WidgetTester tester,
    List<Track> songs, {
    int index = 0,
    String? online,
    AudioAnalysisService? analysis,
  }) async {
    final harness = _Harness()..repository.songs = songs;
    await harness.pump(
      tester,
      SongPage(songs: songs, index: index),
      settle: false,
      overrides: [
        audioAnalysisServiceProvider.overrideWithValue(
          analysis ?? FakeAnalysisService(),
        ),
        extensionChannelProvider.overrideWithValue(_Channel(online)),
        currentTrackIdProvider.overrideWith((ref) => null),
        playbackStateProvider.overrideWith(
          (ref) => Stream.value(PlaybackState()),
        ),
      ],
    );
    await rest(tester);
    return harness;
  }

  Future<void> show(WidgetTester tester, Finder what) async {
    await tester.dragUntilVisible(
      what,
      find.byType(CustomScrollView),
      const Offset(0, -120),
    );
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 250));
    await rest(tester);
  }

  testWidgets('shows what the file says about the song', (tester) async {
    await open(tester, [
      song(1, 'One', {
        TagField.trackNumber: '1',
        TagField.year: '2024-03-15',
        TagField.mood: 'Dreamy',
        TagField.bpm: '96',
        TagField.label: 'Northern Records',
        TagField.lyrics: _lyrics,
      }),
    ]);

    expect(find.text('16-bit, 44.1 kHz'), findsOneWidget);
    expect(find.text('Song 1 of 12'), findsOneWidget);
    expect(find.text('March 15, 2024'), findsOneWidget);
    expect(find.text('Dreamy'), findsOneWidget);
    expect(find.text('96 BPM'), findsOneWidget);
    expect(find.text('Northern Records'), findsOneWidget);
    expect(find.text('First line'), findsOneWidget);
    expect(find.text('In the file'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a swipe turns to the next song', (tester) async {
    await open(tester, [song(1, 'One'), song(2, 'Two')]);
    expect(find.text('One.flac'), findsOneWidget);

    await tester.fling(
      find.byType(CustomScrollView),
      const Offset(-250, 0),
      1200,
    );
    await rest(tester);
    expect(find.text('Two.flac'), findsOneWidget);
    expect(find.text('One.flac'), findsNothing);
  });

  testWidgets('says so when the file is gone, and does not play', (
    tester,
  ) async {
    final track = song(1, 'One');
    File(track.uri).deleteSync();
    final harness = await open(tester, [track]);

    expect(find.text('The file is no longer here'), findsOneWidget);
    expect(find.byTooltip('Edit song info'), findsNothing);
    await tester.tap(find.byTooltip('Play').first, warnIfMissed: false);
    await tester.pump();
    expect(harness.handler.played, isNull);
  });

  testWidgets('plays the songs it can turn to', (tester) async {
    final songs = [song(1, 'One'), song(2, 'Two')];
    final harness = await open(tester, songs, index: 1);
    await tester.tap(find.byTooltip('Play').first);
    await tester.pump();
    expect(harness.handler.played, songs);
    expect(harness.handler.playedIndex, 1);
  });

  testWidgets('looks for the words online and keeps them', (tester) async {
    final harness = await open(tester, [song(1, 'One')], online: _lyrics);
    await show(tester, find.text('Look online'));
    await tester.tap(find.text('Look online'));
    await rest(tester);

    expect(harness.repository.imported[1], _lyrics);
    expect(find.text('First line'), findsOneWidget);
  });

  testWidgets('says when there are no words online either', (tester) async {
    final harness = await open(tester, [song(1, 'One')]);
    await show(tester, find.text('Look online'));
    await tester.tap(find.text('Look online'));
    await rest(tester);

    expect(harness.repository.imported, isEmpty);
    expect(
      find.text('Nothing was found online for this song.'),
      findsOneWidget,
    );
    expect(find.text('Retry'), findsOneWidget);
  });

  testWidgets('a line of the words plays the song from there', (tester) async {
    final harness = await open(tester, [
      song(1, 'One', {TagField.lyrics: _lyrics}),
    ]);
    await show(tester, find.text('First line'));
    await tester.tap(find.text('First line'));
    await rest(tester);
    expect(find.byType(SongWordsSheet), findsOneWidget);

    await tester.tap(
      find.descendant(
        of: find.byType(SongWordsSheet),
        matching: find.text('Second line'),
      ),
    );
    await rest(tester);
    expect(harness.handler.playedIndex, 0);
    expect(harness.handler.sought, [const Duration(seconds: 20)]);
  });

  testWidgets('a held fact can be copied with its name', (tester) async {
    await open(tester, [
      song(1, 'One', {TagField.mood: 'Dreamy'}),
    ]);
    await show(tester, find.text('Dreamy'));
    await tester.longPress(find.text('Dreamy'));
    await rest(tester);
    await tester.tap(find.text('Copy field and value'));
    await rest(tester);
    expect(copied, ['Mood: Dreamy']);
  });

  testWidgets('checks the sound of the whole file', (tester) async {
    final analysis = FakeAnalysisService();
    await open(tester, [song(1, 'One')], analysis: analysis);
    await tester.tap(find.text('Check'));
    await tester.pump();
    expect(analysis.measuring, hasLength(1));

    analysis.measuring.single.complete(analysisOf());
    await rest(tester);
    analysis.inspecting.single.completeError(Exception('no report'));
    await rest(tester);
    expect(find.text('−7.1 LUFS'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final (look, isPage) in [('material', true), ('glass', false)]) {
    testWidgets('Details opens the page of the $look look', (tester) async {
      final track = song(1, 'One');
      final harness = _Harness(kept: {'theme_style': look})
        ..repository.songs = [track];
      await harness.pump(
        tester,
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showTrackDetails(context, track),
            child: const Text('Open'),
          ),
        ),
        settle: false,
        overrides: [
          audioAnalysisServiceProvider.overrideWithValue(FakeAnalysisService()),
          currentTrackIdProvider.overrideWith((ref) => null),
        ],
      );
      await tester.tap(find.text('Open'));
      await rest(tester);
      expect(find.byType(SongPage), isPage ? findsOneWidget : findsNothing);
      expect(find.byType(Dialog), isPage ? findsNothing : findsOneWidget);
    });
  }
}
