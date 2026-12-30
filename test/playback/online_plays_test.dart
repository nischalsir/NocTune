import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/data/models/track.dart';
import 'package:noctune/data/repositories/library_repository.dart';
import 'package:noctune/features/playback/online_plays.dart';
import 'package:noctune/features/playback/play_history_recorder.dart';
import 'package:noctune/features/playback/playback_mapping.dart';
import 'package:shared_preferences/shared_preferences.dart';

MediaItem _online(String id, {String title = 'Song'}) => MediaItem(
  id: 'http://127.0.0.1:4000/$id',
  title: '$title $id',
  artist: 'Someone',
  album: 'Source',
  duration: const Duration(minutes: 3),
  artUri: Uri.parse('https://example.com/cover.jpg'),
  extras: {kFolderExtra: 'source|$id'},
);

class _NoLibrary extends Fake implements LibraryRepository {
  @override
  Future<void> recordOnlinePlay(
    Track song,
    DateTime at, {
    Duration listened = Duration.zero,
  }) async {}

  @override
  Future<void> addOnlineListenedTime(String song, Duration listened) async {}
}

void main() {
  late SharedPreferences preferences;
  late OnlinePlays plays;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    preferences = await SharedPreferences.getInstance();
    plays = OnlinePlays(preferences);
  });

  List<String> ids() => [
    for (final track in plays.value) onlineSongOf(track).id,
  ];

  group('the recorder', () {
    late StreamController<MediaItem?> items;
    late StreamController<bool> playing;
    var recording = true;

    setUp(() {
      recording = true;
      items = StreamController();
      playing = StreamController();
      final recorder = PlayHistoryRecorder(
        repository: _NoLibrary(),
        mediaItems: items.stream,
        playing: playing.stream,
        recording: () => recording,
        onOnlinePlay: plays.add,
      );
      addTearDown(recorder.dispose);
    });

    test('notes each online song once it is heard', () async {
      items.add(_online('a'));
      await pumpEventQueue();
      expect(plays.value, isEmpty);

      playing.add(true);
      await pumpEventQueue();
      expect(ids(), ['a']);

      items.add(_online('b'));
      await pumpEventQueue();
      items.add(_online('a'));
      await pumpEventQueue();
      expect(ids(), ['a', 'b']);
    });

    test('does not count a pause as another play', () async {
      items.add(_online('a'));
      playing.add(true);
      await pumpEventQueue();
      plays.clear();
      playing
        ..add(false)
        ..add(true);
      items.add(_online('a'));
      await pumpEventQueue();
      expect(plays.value, isEmpty);
    });

    test('notes nothing while history is off', () async {
      recording = false;
      items.add(_online('a'));
      playing.add(true);
      await pumpEventQueue();
      expect(plays.value, isEmpty);
    });
  });

  test('a file opened from elsewhere is not an online song', () {
    plays.add(const MediaItem(id: 'file:///a.mp3', title: 'a'), DateTime(2026));
    expect(plays.value, isEmpty);
  });

  test('are kept, with all it takes to play them again', () {
    plays.add(_online('a|1'), DateTime(2026, 12, 29));

    final [track] = OnlinePlays(preferences).value;
    final song = onlineSongOf(track);
    expect(song.uniqueKey, 'source:track:a|1');
    expect(song.title, 'Song a|1');
    expect(song.artist, 'Someone');
    expect(song.coverUrl, 'https://example.com/cover.jpg');
    expect(song.duration, const Duration(minutes: 3));
    expect(track.lastPlayedAt, DateTime(2026, 12, 29));
  });

  test('stop at the limit', () {
    for (var i = 0; i < OnlinePlays.limit + 5; i++) {
      plays.add(_online('$i'), DateTime(2026));
    }
    expect(plays.value, hasLength(OnlinePlays.limit));
    expect(ids().first, '${OnlinePlays.limit + 4}');
  });

  test('take their place among the library plays by time', () {
    Track own(int id, String title, int day) => Track(
      id: id,
      uri: '/$id',
      fileName: '$id',
      folder: '/',
      title: title,
      artist: 'Someone',
      dateAdded: DateTime(2026),
      dateModified: DateTime(2026),
      lastPlayedAt: DateTime(2026, 12, day),
    );
    plays
      ..add(_online('a'), DateTime(2026, 12, 2))
      // In the library by now, so shown once.
      ..add(_online('b'), DateTime(2026, 12, 9));

    final merged = mergePlays([
      own(1, 'New', 3),
      own(2, 'Song b', 2),
      own(3, 'Old', 1),
    ], plays.value);
    expect([
      for (final track in merged) track.title,
    ], unorderedEquals(['New', 'Song b', 'Song a', 'Old']));
    expect(merged.first.title, 'New');
    expect(merged.last.title, 'Old');
  });
}
