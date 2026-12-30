import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/data/models/track.dart';
import 'package:noctune/data/repositories/library_repository.dart';
import 'package:noctune/features/playback/noc_audio_handler.dart';
import 'package:noctune/features/playback/playback_mapping.dart';
import 'package:noctune/features/playback/player_widget.dart';
import 'package:rxdart/rxdart.dart';

MediaItem _song(int id) => MediaItem(
  id: 'file:///music/$id.flac',
  title: 'Song $id',
  artist: 'Asha',
  duration: const Duration(minutes: 3),
  extras: {kTrackIdExtra: id},
);

class _Handler extends Fake implements NocAudioHandler {
  final done = <String>[];
  @override
  final mediaItem = BehaviorSubject<MediaItem?>.seeded(_song(1));
  @override
  final queue = BehaviorSubject<List<MediaItem>>.seeded([
    for (var id = 1; id <= 8; id++) _song(id),
  ]);
  @override
  final playbackState = BehaviorSubject<PlaybackState>.seeded(
    _state(playing: true),
  );
  // Shuffled: the song after the first is the sixth.
  @override
  List<int> playOrder = [0, 5, 2, 7, 1, 3, 4, 6];

  @override
  Future<void> pause() async => done.add('pause');
  @override
  Future<void> play() async => done.add('play');
  @override
  Future<void> skipToNext() async => done.add('next');
}

PlaybackState _state({required bool playing}) => PlaybackState(
  playing: playing,
  processingState: AudioProcessingState.ready,
  queueIndex: 0,
);

class _Library extends Fake implements LibraryRepository {
  bool loved = false;
  final _changes = PublishSubject<void>();

  @override
  Stream<void> get changes => _changes.stream;

  @override
  Future<Track?> trackById(int id) async => Track(
    id: id,
    uri: '/music/$id.flac',
    fileName: '$id.flac',
    folder: '/music',
    title: 'Song $id',
    duration: const Duration(minutes: 3),
    dateAdded: DateTime(2026),
    dateModified: DateTime(2026),
    isFavorite: loved,
  );

  @override
  Future<void> setFavorite(int id, {required bool favorite}) async {
    loved = favorite;
    _changes.add(null);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('noctune/player_widget');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final updates = <Map<Object?, Object?>>[];
  late _Handler handler;
  late _Library library;
  late StreamController<bool> screenOn;

  Future<void> ask(String command) => messenger.handlePlatformMessage(
    channel.name,
    channel.codec.encodeMethodCall(MethodCall('command', command)),
    (_) {},
  );

  setUp(() async {
    updates.clear();
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'update') updates.add(call.arguments as Map);
      return null;
    });
    handler = _Handler();
    library = _Library();
    screenOn = StreamController<bool>();
    addTearDown(screenOn.close);
    widgetLyrics.value = null;
    await PlayerWidget(
      handler: handler,
      repository: library,
      screenOn: screenOn.stream,
    ).start();
    await pumpEventQueue();
  });

  test('shows the song and what really comes next', () {
    expect(updates.last['title'], 'Song 1');
    expect(updates.last['playing'], isTrue);
    expect(
      [
        for (final next in updates.last['next']! as List)
          (next as Map)['title'],
      ],
      ['Song 6', 'Song 3', 'Song 8', 'Song 2'],
    );
  });

  test('time passing is not sent, a seek is', () async {
    updates.clear();
    final state = handler.playbackState.value;
    handler.playbackState.add(
      state.copyWith(updatePosition: const Duration(milliseconds: 20)),
    );
    await pumpEventQueue();
    expect(updates, isEmpty);
    handler.playbackState.add(
      state.copyWith(updatePosition: const Duration(minutes: 1)),
    );
    await pumpEventQueue();
    expect(updates.single['position'], 60000);
  });

  group('lyrics', () {
    void at(Duration position) => handler.playbackState.add(
      PlaybackState(
        playing: true,
        processingState: AudioProcessingState.ready,
        queueIndex: 0,
        updatePosition: position,
      ),
    );
    const lines = [
      (time: Duration(seconds: 10), text: 'One'),
      (time: Duration(seconds: 20), text: ''),
      (time: Duration(seconds: 40), text: 'Two'),
      (time: Duration(milliseconds: 40300), text: 'Three'),
    ];
    (Object?, Object?, Object?) shown() => (
      updates.last['lyrics'],
      updates.last['lyricNow'],
      updates.last['lyricNext'],
    );

    test('the line being sung and those after it', () async {
      expect(shown(), (false, '', ''));
      widgetLyrics.value = (id: _song(1).id, lines: lines);
      await pumpEventQueue();
      expect(shown(), (true, '♪', 'One\nTwo\nThree'));
      at(const Duration(seconds: 12));
      await pumpEventQueue();
      expect(shown(), (true, 'One', 'Two\nThree'));
      // A break.
      at(const Duration(seconds: 25));
      await pumpEventQueue();
      expect(shown(), (true, '♪', 'Two\nThree'));
    });

    test('the next line comes by itself, but not on a dark screen', () async {
      widgetLyrics.value = (id: _song(1).id, lines: lines);
      at(const Duration(seconds: 40));
      await pumpEventQueue();
      expect(shown(), (true, 'Two', 'Three'));
      await Future<void>.delayed(const Duration(milliseconds: 600));
      expect(shown(), (true, 'Three', ''));

      at(const Duration(seconds: 12));
      await pumpEventQueue();
      at(const Duration(seconds: 40));
      screenOn.add(false);
      await pumpEventQueue();
      await Future<void>.delayed(const Duration(milliseconds: 600));
      expect(shown(), (true, 'Two', 'Three'));
      screenOn.add(true);
      await pumpEventQueue();
      expect(shown(), (true, 'Three', ''));
    });

    test('of another song are not shown', () async {
      widgetLyrics.value = (id: _song(2).id, lines: lines);
      await pumpEventQueue();
      expect(shown(), (false, '', ''));
    });

    test('are asked for by a widget with room for them', () async {
      Future<void> tell(bool wanted) => messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(MethodCall('lyricsWanted', wanted)),
        (_) {},
      );
      await tell(true);
      expect(widgetWantsLyrics.value, isTrue);
      await tell(false);
      expect(widgetWantsLyrics.value, isFalse);
    });
  });

  test('its buttons play, pause, skip and love', () async {
    await ask('toggle');
    handler.playbackState.add(_state(playing: false));
    await ask('toggle');
    await ask('next');
    expect(handler.done, ['pause', 'play', 'next']);
    await ask('favorite');
    await pumpEventQueue();
    expect(library.loved, isTrue);
    expect(updates.last['loved'], isTrue);
  });
}
