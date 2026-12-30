import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/app/providers.dart';
import 'package:noctune/data/models/track.dart';
import 'package:noctune/features/library/wishlist.dart';
import 'package:noctune/features/recognition/song_recognition_controller.dart';
import 'package:noctune/features/recognition/song_recognition_page.dart';
import 'package:noctune/third_party/mornye/song_recognition.dart';
import 'package:permission_handler/permission_handler.dart';

import '../settings/harness.dart';

class _Microphone extends SongMicrophone {
  _Microphone();

  PermissionStatus access = PermissionStatus.granted;
  StreamController<Uint8List>? sound;
  int settingsOpened = 0;

  bool get open => sound?.hasListener ?? false;

  @override
  Future<PermissionStatus> request() async => access;

  @override
  Future<void> openSettings() async => settingsOpened++;

  @override
  Stream<Uint8List> listen() => (sound = StreamController(sync: true)).stream;

  void hear(int seconds) =>
      sound!.add(Uint8List(seconds * recognitionBytesPerSecond));
}

final _song = RecognizedSong(
  key: '1',
  title: 'Moon (feat. Sol)',
  artist: 'Aurora & Sol',
  album: 'Night Sky',
  webUrl: 'https://www.shazam.com/track/1',
  recognizedAt: DateTime(2026),
);

Track _track(String title) => Track(
  id: 1,
  uri: '/music/$title.flac',
  fileName: '$title.flac',
  folder: '/music',
  title: title,
  artist: 'Aurora',
  duration: const Duration(minutes: 3),
  dateAdded: DateTime(2026),
  dateModified: DateTime(2026),
);

void main() {
  final app = SettingsHarness();
  late _Microphone microphone;
  late List<int> asked;
  late List<RecognitionAnswer> answers;

  setUp(() {
    microphone = _Microphone();
    asked = [];
    answers = [];
  });

  Future<void> pump(
    WidgetTester tester, {
    List<Track> library = const [],
    Widget page = const SongRecognitionPage(),
  }) async {
    await app.pump(
      tester,
      page,
      tracks: library,
      overrides: [
        songMicrophoneProvider.overrideWithValue(microphone),
        songRecognizerProvider.overrideWithValue((pcm) async {
          asked.add(pcm.length ~/ recognitionBytesPerSecond);
          return answers.removeAt(0);
        }),
        currentMediaItemProvider.overrideWith((ref) => Stream.value(null)),
        playbackStateProvider.overrideWith((ref) => const Stream.empty()),
      ],
    );
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> hear(WidgetTester tester, int seconds) async {
    microphone.hear(seconds);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  testWidgets('asks after four, eight and twelve seconds until it is known, '
      'then turns the microphone off', (tester) async {
    answers = [const SongUnknown(), SongFound(_song)];
    await pump(tester);
    expect(find.text('Listening…'), findsOneWidget);
    expect(microphone.open, isTrue);

    await hear(tester, 3);
    expect(asked, isEmpty);
    await hear(tester, 1);
    expect(asked, [4]);
    expect(microphone.open, isTrue);

    await hear(tester, 4);
    expect(asked, [4, 8]);
    expect(microphone.open, isFalse);
    expect(find.text('Moon (feat. Sol)'), findsWidgets);
    expect(app.container.read(recognizedSongsProvider), [_song]);
  });

  testWidgets('says so when nothing knew it', (tester) async {
    answers = List.filled(3, const SongUnknown(), growable: true);
    await pump(tester);
    await hear(tester, 4);
    await hear(tester, 4);
    await hear(tester, 5);

    expect(asked, [4, 8, 12]);
    expect(microphone.open, isFalse);
    expect(find.text('No match found'), findsOneWidget);

    answers = [const RecognitionFailed(RecognitionFailure.rateLimited)];
    await tester.tap(find.text('Try Again'));
    await tester.pump(const Duration(milliseconds: 300));
    await hear(tester, 4);
    expect(find.text('Too many tries'), findsOneWidget);
  });

  testWidgets('a microphone that says nothing is given up on', (tester) async {
    await pump(tester);
    await tester.pump(const Duration(seconds: 15));
    await tester.pump(const Duration(milliseconds: 300));

    expect(microphone.open, isFalse);
    expect(asked, isEmpty);
    expect(find.text('Microphone unavailable'), findsOneWidget);
  });

  testWidgets('cancelling and leaving turn the microphone off', (tester) async {
    await pump(tester);
    await tester.tap(find.text('Cancel'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(microphone.open, isFalse);
    expect(find.text("What's playing?"), findsOneWidget);

    await tester.tap(find.byTooltip('Start listening'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(microphone.open, isTrue);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    expect(microphone.open, isFalse);
  });

  testWidgets('without access it asks again, or leads to the settings', (
    tester,
  ) async {
    microphone.access = PermissionStatus.denied;
    await pump(tester);
    expect(find.text('Microphone access is off'), findsOneWidget);
    expect(microphone.sound, isNull);

    microphone.access = PermissionStatus.permanentlyDenied;
    await tester.tap(find.text('Allow Microphone'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('Open Settings'));
    expect(microphone.settingsOpened, 1);
  });

  testWidgets("plays the library's copy, whatever guests it names", (
    tester,
  ) async {
    answers = [SongFound(_song)];
    await pump(tester, library: [_track('Moon')]);
    await hear(tester, 4);

    expect(find.text('Search in NocTune'), findsNothing);
    await tester.tap(find.text('Play from your library'));
    expect(app.handler.played?.single.title, 'Moon');
  });

  testWidgets('a song the library lacks can be wished for and searched', (
    tester,
  ) async {
    answers = [SongFound(_song)];
    String? search;
    await pump(
      tester,
      page: Builder(
        builder: (context) => TextButton(
          onPressed: () async => search = await openSongRecognition(context),
          child: const Text('Open'),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    // The page's entrance leaves out its first frames, however long.
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 17));
    }
    await tester.pump(const Duration(seconds: 1));
    await hear(tester, 4);

    await tester.tap(find.text('Add to wishlist'));
    await tester.pump();
    expect(find.text('On your wishlist'), findsOneWidget);
    expect(app.container.read(wishlistProvider).single.title, _song.title);

    await tester.tap(find.text('Search in NocTune'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(search, 'Moon (feat. Sol) Aurora & Sol');
  });

  test('reads what the service answers', () {
    List<int> body(Object? json) => utf8.encode(jsonEncode(json));
    final found = parseRecognition(
      200,
      body({
        'track': {
          'key': '9',
          'title': ' Moon ',
          'subtitle': 'Aurora',
          'isrc': 'abc123',
          'images': {'coverart': 'https://a/b.jpg', 'coverarthq': 'file:///x'},
          'genres': {'primary': 'Pop'},
          'url': 'javascript:alert(1)',
          'share': {'href': 'https://www.shazam.com/track/9'},
          'sections': [
            {'type': 'LYRICS'},
            {
              'type': 'SONG',
              'metadata': [
                {'title': 'Album', 'text': 'Night Sky'},
                {'title': 'Released', 'text': '2020'},
              ],
            },
          ],
        },
      }),
    );
    final song = (found as SongFound).song;
    expect(
      (song.title, song.album, song.release, song.isrc, song.genre),
      ('Moon', 'Night Sky', '2020', 'ABC123', 'Pop'),
    );
    expect(song.coverUrl, 'https://a/b.jpg');
    expect(song.webUrl, 'https://www.shazam.com/track/9');
    expect(
      RecognizedSong.fromJson(jsonDecode(jsonEncode(song)))!.toJson(),
      song.toJson(),
    );

    expect(parseRecognition(200, body({'matches': []})), isA<SongUnknown>());
    expect(parseRecognition(404, const []), isA<SongUnknown>());
    RecognitionFailure failure(int status, List<int> body) =>
        (parseRecognition(status, body) as RecognitionFailed).failure;
    expect(failure(429, const []), RecognitionFailure.rateLimited);
    expect(failure(500, const []), RecognitionFailure.unavailable);
    expect(failure(200, utf8.encode('<html>')), RecognitionFailure.unavailable);
  });

  test('silence and too little sound are not asked about', () async {
    expect(
      await recognizeSong(Uint8List(5 * recognitionBytesPerSecond)),
      isA<SongInaudible>(),
    );
    expect(await recognizeSong(Uint8List(100)), isA<SongInaudible>());
    expect(pcmLevel(Uint8List(100)), 0);
  });
}
