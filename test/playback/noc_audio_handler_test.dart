import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/data/models/track.dart';
import 'package:noctune/features/playback/noc_audio_handler.dart';

import 'fake_player.dart';

Track _song(String name, {String at = '/music'}) => Track(
  id: name.hashCode,
  uri: '$at/$name.mp3',
  fileName: '$name.mp3',
  folder: at,
  title: name,
  duration: const Duration(minutes: 3),
  dateAdded: DateTime(2026),
  dateModified: DateTime(2026),
);

Future<void> _settle() async {
  for (var i = 0; i < 60; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 2));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakePlayerPlatform platform;
  late NocAudioHandler handler;
  late List<String> said;

  setUp(() {
    platform = FakePlayerPlatform.install();
    handler = NocAudioHandler();
    said = [];
    handler.errors.listen(said.add);
  });

  test(
    'a song that cannot be played is passed over, and music plays',
    () async {
      unawaited(
        handler.playTracks([_song('bad'), _song('bad2'), _song('good')]),
      );
      await _settle();

      expect(handler.mediaItem.value?.title, 'good');
      expect(handler.playbackState.value.playing, isTrue);
      expect(platform.active?.playing, isTrue);
      expect(said, hasLength(2));
      expect(said.first, contains('corrupt'));
    },
  );

  test('starting songs does not wait for the music to end', () async {
    await handler
        .playTracks([_song('one'), _song('two')])
        .timeout(const Duration(seconds: 2));
    await _settle();

    expect(platform.active?.playing, isTrue);
  });

  test('a saved queue whose song is broken still loads', () async {
    await handler.loadTracks([_song('bad'), _song('good')]);
    await _settle();

    expect(handler.playbackState.value.playing, isFalse);
    expect(handler.queue.value, hasLength(2));
  });

  group('the queue as it plays', () {
    List<String> order() => [
      for (final at in handler.playOrder) handler.queue.value[at].title,
    ];

    setUp(() async {
      await handler.loadTracks([
        for (final name in ['one', 'two', 'three', 'four']) _song(name),
      ]);
      await _settle();
    });

    for (final shuffled in [false, true]) {
      final name = shuffled ? 'shuffled' : 'in order';
      test('a song moves to where it is dropped, $name', () async {
        if (shuffled) {
          await handler.setShuffleMode(AudioServiceShuffleMode.all);
        }
        final before = order();
        await handler.moveInPlayOrder(3, 1);
        await _settle();
        expect(order(), [before[0], before[3], before[1], before[2]]);
        await handler.moveInPlayOrder(1, 3);
        await _settle();
        expect(order(), before);
      });

      test('a song taken out comes back where it was, $name', () async {
        if (shuffled) {
          await handler.setShuffleMode(AudioServiceShuffleMode.all);
        }
        final before = order();
        final putBack = handler.takeOutOfPlayOrder(2);
        await _settle();
        expect(order(), [before[0], before[1], before[3]]);
        await putBack();
        await _settle();
        expect(order(), before);
      });
    }
  });

  test('nothing but broken songs ends in a pause, also on repeat', () async {
    await handler.setRepeatMode(AudioServiceRepeatMode.all);
    unawaited(handler.playTracks([for (var i = 0; i < 4; i++) _song('bad$i')]));
    await _settle();

    expect(handler.playbackState.value.playing, isFalse);
    expect(platform.opened, hasLength(4));
  });

  test('without a connection it gives up after a few online songs', () async {
    unawaited(
      handler.playTracks([
        for (var i = 0; i < 30; i++) _song('bad$i', at: 'http://127.0.0.1'),
      ]),
    );
    await _settle();

    expect(handler.playbackState.value.playing, isFalse);
    expect(platform.opened.length, lessThan(6));
    expect(said.first, contains('connection'));
    expect(said.first, isNot(contains('corrupt')));
  });

  test('of two songs asked for at once the later one plays', () async {
    final slow = platform.loading = Completer<void>();
    unawaited(handler.playTracks([_song('one')]));
    await Future<void>.delayed(const Duration(milliseconds: 5));
    unawaited(handler.playTracks([_song('two')]));
    await Future<void>.delayed(const Duration(milliseconds: 5));
    slow.complete();
    await _settle();

    expect(handler.mediaItem.value?.title, 'two');
    expect(handler.playbackState.value.playing, isTrue);
    expect(platform.opened.last, contains('two'));
  });

  test('a song picked while the player starts up still plays', () async {
    final start = platform.starting = Completer<void>();
    unawaited(handler.playTracks([_song('one')]));
    await Future<void>.delayed(const Duration(milliseconds: 5));
    unawaited(handler.playTracks([_song('two')]));
    await Future<void>.delayed(const Duration(milliseconds: 5));
    unawaited(handler.playTracks([_song('three')]));
    await Future<void>.delayed(const Duration(milliseconds: 5));
    start.complete();
    await _settle();

    expect(handler.mediaItem.value?.title, 'three');
    expect(platform.active?.songs.single, contains('three'));
    expect(platform.active?.playing, isTrue);

    // And so does one picked later on.
    unawaited(handler.playTracks([_song('four')]));
    await _settle();
    expect(platform.opened.last, contains('four'));
    expect(platform.active?.playing, isTrue);
  });

  test('Next works while the first song is still loading', () async {
    final slow = platform.loading = Completer<void>();
    unawaited(handler.playTracks([_song('one'), _song('two')]));
    await Future<void>.delayed(const Duration(milliseconds: 5));
    unawaited(handler.skipToNext());
    await Future<void>.delayed(const Duration(milliseconds: 5));
    slow.complete();
    platform.loading = null;
    await _settle();

    expect(handler.mediaItem.value?.title, 'two');
    expect(platform.opened.last, contains('two'));
  });

  for (final (name, go) in [
    ('Next', (NocAudioHandler h) => h.skipToNext()),
    ('Previous', (NocAudioHandler h) => h.skipToPrevious()),
    ('a song of the queue', (NocAudioHandler h) => h.skipToQueueItem(1)),
    ('another list', (NocAudioHandler h) => h.playTracks([_song('three')])),
  ]) {
    test('Pause holds while $name is still loading', () async {
      final slow = platform.loading = Completer<void>();
      unawaited(handler.playTracks([_song('one'), _song('two')]));
      await Future<void>.delayed(const Duration(milliseconds: 5));
      unawaited(go(handler));
      await Future<void>.delayed(const Duration(milliseconds: 5));
      unawaited(handler.pause());
      slow.complete();
      platform.loading = null;
      await _settle();
      expect(handler.playbackState.value.playing, isFalse);

      unawaited(handler.play());
      await _settle();
      expect(handler.playbackState.value.playing, isTrue);
    });
  }
}
