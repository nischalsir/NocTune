import 'dart:io';
import 'dart:math';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/data/models/track.dart';
import 'package:noctune/data/repositories/library_repository.dart';
import 'package:noctune/features/playback/autoplay.dart';
import 'package:noctune/features/playback/noc_audio_handler.dart';
import 'package:noctune/features/playback/playback_mapping.dart';
import 'package:noctune/features/playback/playback_options.dart';
import 'package:noctune/third_party/mornye/automix_options.dart';
import 'package:noctune/features/playback/queue_shuffle_order.dart';
import 'package:noctune/features/playback/sleep_timer.dart';
import 'package:noctune/features/playback/volume_leveller.dart';
import 'package:shared_preferences/shared_preferences.dart';

Track _track(int id, {String? artist, DateTime? played}) => Track(
  id: id,
  uri: '/music/$id.flac',
  fileName: '$id.flac',
  folder: '/music',
  title: 'Song $id',
  artist: artist ?? 'Artist $id',
  lastPlayedAt: played,
  dateAdded: DateTime(2026),
  dateModified: DateTime(2026),
);

class _Repository extends Fake implements LibraryRepository {
  _Repository(this.library);

  final List<Track> library;

  @override
  Future<List<Track>> tracks({
    TrackSort sort = TrackSort.title,
    bool ascending = true,
  }) async => library;
}

/// A player that holds a queue and plays nothing.
class _Handler extends BaseAudioHandler implements NocAudioHandler {
  @override
  final ValueNotifier<PlaybackOptions> options = ValueNotifier(
    const PlaybackOptions(autoplay: true),
  );

  @override
  final dismissedAutoplay = <String>{};

  final added = <List<int>>[];

  @override
  List<int> get playOrder => [for (var i = 0; i < queue.value.length; i++) i];

  void playing(
    List<MediaItem> items, {
    int index = 0,
    AudioServiceRepeatMode repeat = AudioServiceRepeatMode.none,
  }) {
    queue.add(items);
    mediaItem.add(items[index]);
    playbackState.add(
      PlaybackState(playing: true, queueIndex: index, repeatMode: repeat),
    );
  }

  @override
  Future<void> addAutoplay(List<Track> tracks) async {
    added.add([for (final track in tracks) track.id]);
    queue.add([
      ...queue.value,
      for (final track in tracks) markAutoplay(mediaItemFromTrack(track)),
    ]);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

void main() {
  group('shuffled, a song added later', () {
    QueueShuffleOrder shuffled() => QueueShuffleOrder(random: Random(1))
      ..insert(0, 5)
      ..shuffle(initialIndex: 2);

    test('at the end plays last', () {
      final order = shuffled();
      final before = [...order.indices];
      order.insert(5, 2);
      expect(order.indices, [...before, 5, 6]);
    });

    test('to play next follows the song that is on', () {
      final order = shuffled()..follow = 2;
      final before = [
        for (final index in order.indices) index > 2 ? index + 1 : index,
      ];
      order.insert(3, 1);
      expect(order.indices, [2, 3, ...before.skip(1)]);
    });

    test('in front of another plays right before it', () {
      final order = shuffled()..insert(4, 1);
      final at = order.indices.indexOf(4);
      expect(order.indices[at + 1], 5);
      expect(order.indices.toSet(), {0, 1, 2, 3, 4, 5});
    });
  });

  group('the sleep timer', () {
    late List<double> gains;
    late List<bool> atEnd;
    late int paused;
    late SleepTimer timer;
    setUp(() {
      gains = [];
      atEnd = [];
      paused = 0;
      timer = SleepTimer(
        pause: () async => paused++,
        setGain: gains.add,
        setPauseAtEnd: atEnd.add,
      );
    });

    testWidgets('falls silent over its last minute, then pauses', (
      tester,
    ) async {
      timer.start(const Duration(minutes: 15));
      await tester.pump(const Duration(minutes: 14));
      expect(gains, isEmpty);
      await tester.pump(const Duration(seconds: 30));
      expect(gains.last, closeTo(0.25, 0.01));
      expect(paused, 0);
      await tester.pump(const Duration(seconds: 30));
      expect(paused, 1);
      expect(timer.state.value.active, isFalse);
      // Whatever is played next is as loud as ever.
      expect(gains.last, 1);
    });

    testWidgets('turned off while fading, the music comes back', (
      tester,
    ) async {
      timer.start(const Duration(minutes: 1));
      await tester.pump(const Duration(seconds: 30));
      timer.cancel();
      await tester.pump(const Duration(seconds: 3));
      expect(gains.last, 1);
      await tester.pump(const Duration(minutes: 5));
      expect(paused, 0);
    });

    test('can wait for the end of the song', () {
      timer.startEndOfSong();
      expect(atEnd, [true]);
      expect(timer.state.value.endOfSong, isTrue);
      timer.songEnded();
      expect(atEnd, [true, false]);
      expect(timer.state.value.active, isFalse);
    });
  });

  group('volume levelling', () {
    late Directory folder;
    late File store;
    setUp(() {
      folder = Directory.systemTemp.createTempSync('noctune_level');
      store = File('${folder.path}/loudness.tsv');
    });
    tearDown(() => folder.deleteSync(recursive: true));

    final measured = <String>[];
    VolumeLeveller leveller({
      Map<String, Object?> tags = const {},
      double? lufs = -8,
    }) {
      measured.clear();
      return VolumeLeveller(
        store: store,
        readTags: (_) async => tags,
        measure: (uri) async {
          measured.add(uri);
          return lufs;
        },
      );
    }

    double gain(
      VolumeLeveller leveller,
      String uri, {
      bool byAlbum = false,
      double preamp = 0,
      bool boost = false,
    }) =>
        leveller.gainFor(uri, byAlbum: byAlbum, preampDb: preamp, boost: boost);

    test('follows the tags of the file', () async {
      final it = leveller(
        tags: {
          'replaygain_track_gain': '-6.50 dB',
          'replaygain_album_gain': '-4 dB',
        },
      );
      expect(gain(it, 'file:///a'), 0);
      await it.look('file:///a');
      await it.measureIfNeeded('file:///a', wanted: () => true);
      expect(measured, isEmpty);
      expect(gain(it, 'file:///a'), -6.5);
      expect(gain(it, 'file:///a', byAlbum: true), -4);
      expect(gain(it, 'file:///a', preamp: -3), -9.5);
    });

    test('turns quiet songs up only when asked, and not without end', () async {
      final it = leveller(tags: {'replaygain_track_gain': '+20 dB'});
      await it.look('file:///a');
      expect(gain(it, 'file:///a'), 0);
      expect(gain(it, 'file:///a', boost: true), VolumeLeveller.maxBoostDb);
    });

    test('measures a song without tags once and keeps it', () async {
      final it = leveller();
      await it.look('file:///a');
      await it.measureIfNeeded('file:///a', wanted: () => true);
      await it.measureIfNeeded('file:///a', wanted: () => true);
      expect(measured, ['file:///a']);
      expect(gain(it, 'file:///a'), -10);

      final next = leveller();
      await next.look('file:///a');
      await next.measureIfNeeded('file:///a', wanted: () => true);
      expect(measured, isEmpty);
      expect(gain(next, 'file:///a'), -10);
    });

    test('leaves songs from the internet, and skipped ones, alone', () async {
      final it = leveller();
      await it.look('https://example.com/a');
      await it.measureIfNeeded('https://example.com/a', wanted: () => true);
      await it.measureIfNeeded('file:///b', wanted: () => false);
      expect(measured, isEmpty);
      // It is measured when it does get played.
      await it.measureIfNeeded('file:///b', wanted: () => true);
      expect(measured, ['file:///b']);
    });
  });

  group('autoplay', () {
    late _Handler handler;
    setUp(() => handler = _Handler());

    Future<void> run(List<Track> library) async {
      Autoplay(
        repository: _Repository(library),
        handler: handler,
        random: Random(1),
        now: () => DateTime(2026, 6, 1, 12),
      );
      await pumpEventQueue();
    }

    final library = [for (var id = 1; id <= 20; id++) _track(id)];

    test('adds other songs behind the last one', () async {
      handler.playing([mediaItemFromTrack(library.first)]);
      await run(library);
      final added = handler.added.single;
      expect(added, hasLength(6));
      expect(added.toSet(), hasLength(6));
      expect(added, isNot(contains(1)));
      expect(handler.queue.value.skip(1).every(isAutoplay), isTrue);
    });

    test('adds nothing while enough is to come', () async {
      handler.playing(library.take(5).map(mediaItemFromTrack).toList());
      await run(library);
      expect(handler.added, isEmpty);
      handler.playing(handler.queue.value, index: 2);
      await pumpEventQueue();
      expect(handler.added, hasLength(1));
    });

    test('stays out of a repeating queue, and when it is off', () async {
      final queue = [mediaItemFromTrack(library.first)];
      handler.playing(queue, repeat: AudioServiceRepeatMode.all);
      await run(library);
      expect(handler.added, isEmpty);
      handler.options.value = const PlaybackOptions();
      handler.playing(queue);
      await pumpEventQueue();
      expect(handler.added, isEmpty);
    });

    test('leaves the queue of a song from the internet alone', () async {
      handler.playing([
        const MediaItem(id: 'https://example.com/a', title: 'Online'),
      ]);
      await run(library);
      expect(handler.added, isEmpty);
    });

    test('lets songs rest, and never offers those taken out', () async {
      handler.dismissedAutoplay.add(mediaItemFromTrack(library[2]).id);
      handler.playing([mediaItemFromTrack(library.first)]);
      await run([
        library[0],
        _track(2, played: DateTime(2026, 6, 1, 11)),
        library[2],
        library[3],
      ]);
      // The one just played only comes back once nothing else is left.
      expect(handler.added, [
        [4],
        [2],
      ]);
    });
  });

  test('what is chosen is kept for the next launch', () async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    const PlaybackOptions(
      autoplay: true,
      levelVolume: true,
      levelByAlbum: true,
      levelPreampDb: -4,
      levelBoost: true,
      tempo: PlaybackTempo(speed: 1.25, keepPitch: false, pitch: -2),
    ).save(preferences);
    final loaded = PlaybackOptions.load(preferences);
    expect(loaded.autoplay, isTrue);
    expect(loaded.levelVolume, isTrue);
    expect(loaded.levelByAlbum, isTrue);
    expect(loaded.levelPreampDb, -4);
    expect(loaded.levelBoost, isTrue);
    expect(
      loaded.tempo,
      const PlaybackTempo(speed: 1.25, keepPitch: false, pitch: -2),
    );
    expect(preferences.getKeys(), PlaybackOptions.keys.toSet());
  });

  test('the pitch is on top of the speed only when it follows it', () {
    expect(const PlaybackTempo(speed: 2).pitchFactor, 1);
    expect(const PlaybackTempo(speed: 2, keepPitch: false).pitchFactor, 2);
    expect(const PlaybackTempo(pitch: 12).pitchFactor, 2);
  });

  test('the gain and the queue switches are kept', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    const PlaybackOptions(
      gainDb: 3,
      noDuplicates: true,
      queueLocked: true,
      autoMix: true,
      albumsStraight: false,
      mix: AutoMixOptions(
        durationSeconds: 12,
        effect: AutoMixEffect.echo,
        matching: AutoMixMatching.more,
      ),
    ).save(prefs);

    final read = PlaybackOptions.load(prefs);
    expect(read.gainDb, 3);
    expect(read.noDuplicates, isTrue);
    expect(read.queueLocked, isTrue);
    expect(read.autoMix, isTrue);
    expect(read.albumsStraight, isFalse);
    expect(read.mix.durationSeconds, 12);
    expect(read.mix.effect, AutoMixEffect.echo);
    expect(read.mix.matching, AutoMixMatching.more);

    await prefs.setString('song_gains', '{"a":40,"b":-2.0}');
    expect(SongGains.load(prefs), {'a': 12, 'b': -2});
  });
}
