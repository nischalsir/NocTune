import 'package:audio_service/audio_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/data/db/app_database.dart';
import 'package:noctune/data/models/track.dart';
import 'package:noctune/data/repositories/library_repository.dart';
import 'package:noctune/features/playback/noc_audio_handler.dart';
import 'package:noctune/features/playback/playback_session.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'fake_player.dart';

Track _song(String name) => Track(
  uri: '/music/$name.mp3',
  fileName: '$name.mp3',
  folder: '/music',
  title: name,
  duration: const Duration(minutes: 3),
  dateAdded: DateTime(2026),
  dateModified: DateTime(2026),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(sqfliteFfiInit);

  late LibraryRepository repository;
  late SharedPreferences preferences;
  late Map<String, int> ids;

  setUp(() async {
    FakePlayerPlatform.install();
    final db = await AppDatabase.open(
      path: inMemoryDatabasePath,
      factory: databaseFactoryFfi,
    );
    addTearDown(db.close);
    repository = LibraryRepository(db);
    await repository.upsertTracks([_song('a'), _song('b'), _song('c')]);
    ids = {for (final t in await repository.tracks()) t.title: t.id};
    SharedPreferences.setMockInitialValues({
      'session_queue': ['${ids['a']}', '${ids['b']}', '9999'],
      'session_track': ids['b']!,
      'session_position_ms': 42000,
      'session_repeat': 'all',
    });
    preferences = await SharedPreferences.getInstance();
  });

  PlaybackSession session(NocAudioHandler handler) => PlaybackSession(
    preferences: preferences,
    repository: repository,
    handler: handler,
  );

  test('brings back the last queue, paused, without what is gone', () async {
    final handler = NocAudioHandler();

    await session(handler).restoreAndTrack();

    expect(handler.queue.value.map((item) => item.title), ['a', 'b']);
    expect(handler.mediaItem.value?.title, 'b');
    expect(handler.playbackState.value.playing, isFalse);
    expect(handler.playbackState.value.repeatMode, AudioServiceRepeatMode.all);
  });

  test('leaves a song picked before it was done alone', () async {
    final handler = NocAudioHandler();
    final picked = (await repository.trackById(ids['c']!))!;
    await handler.loadTracks([picked]);

    await session(handler).restoreAndTrack();
    await Future<void>.delayed(const Duration(milliseconds: 20));

    expect(handler.mediaItem.value?.title, 'c');
    expect(preferences.getInt('session_track'), ids['c']);
  });
}
