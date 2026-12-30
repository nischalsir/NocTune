import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/app/providers.dart';
import 'package:noctune/data/db/app_database.dart';
import 'package:noctune/data/models/track.dart';
import 'package:noctune/data/repositories/library_repository.dart';
import 'package:noctune/features/equalizer/equalizer_controller.dart';
import 'package:noctune/features/extensions/extension_controller.dart';
import 'package:noctune/features/extensions/extension_models.dart';
import 'package:noctune/features/home/home_pins.dart';
import 'package:noctune/features/library/covers.dart';
import 'package:noctune/features/library/smart_playlists.dart';
import 'package:noctune/features/lyrics/lyrics_settings.dart';
import 'package:noctune/features/playback/playback_options.dart';
import 'package:noctune/features/profile/user_profile.dart';
import 'package:noctune/features/search/search_history.dart';
import 'package:noctune/features/settings/backup.dart';
import 'package:noctune/features/settings/settings_controller.dart';
import 'package:noctune/features/settings/storage.dart';
import 'package:noctune/third_party/mornye/smart_playlist.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'harness.dart' show FakeHandler;

Track _track(String name, {String folder = '/music', String? art}) => Track(
  uri: '$folder/$name.flac',
  fileName: '$name.flac',
  folder: folder,
  title: name,
  artist: 'Asha',
  duration: const Duration(minutes: 3),
  artPath: art,
  sizeBytes: 1000,
  codec: 'flac',
  dateAdded: DateTime(2026),
  dateModified: DateTime(2026),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  late Directory folder;
  var phones = 0;
  setUp(() => folder = Directory.systemTemp.createTempSync('noctune_backup'));
  tearDown(() => folder.deleteSync(recursive: true));

  /// A phone with [songs] in its library and [stored] preferences.
  Future<
    ({ProviderContainer app, LibraryRepository library, FakeHandler player})
  >
  phone(List<Track> songs, [Map<String, Object> stored = const {}]) async {
    final db = await AppDatabase.open(
      path: p.join(folder.path, '${phones++}.db'),
      factory: databaseFactoryFfi,
    );
    addTearDown(db.close);
    final library = LibraryRepository(db);
    await library.upsertTracks(songs);
    SharedPreferences.setMockInitialValues(stored);
    final preferences = await SharedPreferences.getInstance();
    final player = FakeHandler();
    final app = ProviderContainer.test(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(preferences),
        libraryRepositoryProvider.overrideWithValue(library),
        audioHandlerProvider.overrideWithValue(player),
        appPathsProvider.overrideWithValue((
          artworkDir: p.join(folder.path, 'cache', 'artwork'),
          musicDir: p.join(folder.path, 'music'),
          coverDir: p.join(folder.path, 'covers'),
        )),
      ],
    );
    return (app: app, library: library, player: player);
  }

  test('takes everything to another phone', () async {
    final old = await phone(
      [_track('One'), _track('Two'), _track('Gone')],
      {
        'theme_mode': 'light',
        'wave_seek_bar': true,
        'lyrics_scale': 1.25,
        'equalizer_enabled': true,
        'autoplay': true,
        'playback_speed': 1.25,
        'search_history': ['rain'],
        'some_token': 'secret',
      },
    );
    final ids = {
      for (final track in await old.library.tracks()) track.title: track.id,
    };
    await old.library.setFavorite(ids['One']!, favorite: true);
    final list = await old.library.createPlaylist('Evening');
    await old.library.addTracksToPlaylist(list, [ids['Two']!, ids['Gone']!]);
    await old.library.recordPlay(ids['Two']!, at: DateTime(2026, 5, 1, 8));
    await old.app.read(userProfileProvider.notifier).save(name: 'Asha');

    old.app
        .read(smartPlaylistsProvider.notifier)
        .save(
          const SmartPlaylist(
            name: 'Rock lately',
            rules: SmartPlaylistRules(
              match: SmartRuleMatch.any,
              rules: [
                SmartRule(field: 'genre', operator: 'is', values: ['Rock']),
              ],
            ),
          ),
        );

    old.app.read(homePinsProvider.notifier)
      ..add(HomePin.playlist(list, 'Evening'))
      ..add(const HomePin.playlist(99, 'Deleted since'))
      ..add(HomePin.favourites);

    final bytes = await old.app
        .read(backupServiceProvider)
        .write(BackupPart.values.toSet());
    expect(utf8.decode(bytes), isNot(contains('secret')));

    // The songs are elsewhere there, and one is missing.
    final next = await phone([
      _track('One', folder: '/sdcard/Songs'),
      _track('Two', folder: '/sdcard/Songs'),
    ]);
    final (:data, :parts) = BackupService.read(bytes);
    expect(parts, BackupPart.values.toSet());
    final service = next.app.read(backupServiceProvider);
    expect((await service.restore(data)).missingSongs, 1);

    final settings = next.app.read(settingsProvider);
    expect(settings.themeMode.name, 'light');
    expect(settings.waveSeekBar, isTrue);
    expect(settings.lyricsScale, 1.25);
    expect(next.app.read(equalizerProvider).enabled, isTrue);
    expect(next.player.equalizers.single.enabled, isTrue);
    expect(next.player.applied!.autoplay, isTrue);
    expect(next.app.read(playbackOptionsProvider).tempo.speed, 1.25);
    expect(next.app.read(searchHistoryProvider), ['rain']);
    expect(next.app.read(userProfileProvider).name, 'Asha');
    expect((await next.library.favorites()).single.title, 'One');
    final restored = (await next.library.playlists()).single;
    expect(next.app.read(homePinsProvider), [
      HomePin.playlist(restored.id, 'Evening'),
      HomePin.favourites,
    ]);
    expect(restored.name, 'Evening');
    expect(
      (await next.library.playlistTracks(restored.id)).map((t) => t.title),
      ['Two'],
    );
    expect(await next.library.firstPlay(), DateTime(2026, 5, 1, 8));

    // A second time adds nothing twice.
    await service.restore(data);
    expect(await next.library.playlists(), hasLength(1));
    final smart = next.app.read(smartPlaylistsProvider).single;
    expect(smart.name, 'Rock lately');
    expect(smart.rules, old.app.read(smartPlaylistsProvider).single.rules);
    expect(
      await next.library.playTimes(DateTime(2026), DateTime(2027)),
      hasLength(1),
    );
  });

  test('no switch or slider is lost in a backup', () async {
    // Reading a preference as the wrong type throws, so what the app reads
    // without an error is what the key holds.
    var found = 0;
    for (final key in [...SettingsController.keys, ...PlaybackOptions.keys]) {
      for (final value in <Object>['x', false, 1.0, 60]) {
        final (:app, library: _, player: _) = await phone([], {key: value});
        try {
          app
            ..read(settingsProvider)
            ..read(playbackOptionsProvider);
        } on Object {
          continue;
        }
        if (value is String) break;
        found++;
        await app.read(sharedPreferencesProvider).remove(key);
        await app.read(backupServiceProvider).restore({
          'settings': {key: value},
        });
        expect(
          app.read(sharedPreferencesProvider).get(key),
          value,
          reason: key,
        );
      }
    }
    expect(found, greaterThan(30));
  });

  test('a backup takes every choice about lyrics along', () async {
    final (:app, library: _, player: _) = await phone([]);
    final chosen = {
      for (final option in LyricsSettings.all)
        option.key: switch (option.initial) {
          final bool value => !value,
          int() => 700,
          double() => 0.5,
          _ => 'x',
        },
    };
    await app.read(backupServiceProvider).restore({'settings': chosen});
    final kept = app.read(lyricsSettingsProvider);
    for (final option in LyricsSettings.all) {
      expect(kept.of<Object>(option), chosen[option.key], reason: option.key);
    }
  });

  test('takes the downloads and the covers of playlists along', () async {
    final old = await phone([]);
    final downloads = old.app.read(extensionControllerProvider.notifier);
    ExtensionDownloadItem download(String id) => ExtensionDownloadItem(
      track: ExtensionTrackResult(
        id: id,
        title: id,
        artist: 'Asha',
        providerId: 'a',
      ),
      status: ExtensionDownloadStatus.completed,
      updatedAt: DateTime(2026),
      filePath: '/music/$id.flac',
    );
    downloads.restoreHistory([download('one')]);
    final id = await old.library.createPlaylist('Evening');
    await old.library.setPlaylistCover(
      id,
      await old.app.read(coverStoreProvider).keep(Uint8List.fromList([1, 2])),
    );
    final bytes = await old.app.read(backupServiceProvider).write({
      BackupPart.downloads,
      BackupPart.collections,
    });

    for (final replace in [false, true]) {
      final next = await phone([]);
      next.app.read(extensionControllerProvider.notifier).restoreHistory([
        download('two'),
      ]);
      await next.app
          .read(backupServiceProvider)
          .restore(BackupService.read(bytes).data, replaceDownloads: replace);
      expect(
        next.app
            .read(extensionControllerProvider)
            .downloadQueue
            .map((item) => item.track.id),
        replace ? ['one'] : ['one', 'two'],
      );
      final cover = (await next.library.playlists()).single.coverPath;
      expect(File(cover!).readAsBytesSync(), [1, 2]);
    }
  });

  test('holds only the parts asked for', () async {
    final app = (await phone([_track('One')])).app;
    final bytes = await app.read(backupServiceProvider).write({
      BackupPart.history,
    });
    expect(BackupService.read(bytes).parts, {BackupPart.history});
  });

  test('refuses other files, and backups of a newer app', () {
    for (final text in [
      'not json',
      '[]',
      '{"type": "else", "version": 1}',
      '{"type": "noctune-backup", "version": 99}',
    ]) {
      expect(
        () => BackupService.read(utf8.encode(text)),
        throwsA(isA<NotABackupException>()),
        reason: text,
      );
    }
  });

  test('a damaged value is left out rather than breaking the app', () async {
    final (:app, :library, :player) = await phone([]);
    await app.read(backupServiceProvider).restore({
      'settings': {
        'theme_mode': 'purple',
        'wave_seek_bar': 'yes',
        'lyrics_scale': 'big',
        'home_layout': '{broken',
        'equalizer_curve': 'nonsense',
        'startup_tab': 'nowhere',
      },
    });
    final settings = app.read(settingsProvider);
    expect(settings.waveSeekBar, isFalse);
    expect(settings.lyricsScale, 1);
    expect(settings.startupTab, StartupTab.home);
    app.read(equalizerProvider);
  });

  test('the cache is measured, emptied and swept', () async {
    File file(String path, int size) => File(p.join(folder.path, path))
      ..createSync(recursive: true)
      ..writeAsBytesSync(List.filled(size, 0));
    final used = file('cache/artwork/used.jpg', 100);
    final unused = file('cache/artwork/unused.jpg', 50);
    final left = file('cache/file_picker/song.flac', 30);
    final other = file('cache/elsewhere/keep.bin', 10);
    final fetched = file('cache/lock_screen_covers/1.jpg', 20);
    final song = file('music/song.flac', 500);
    final (:app, :library, :player) = await phone([
      _track('One', art: used.path),
    ]);
    final storage = app.read(storageServiceProvider);

    expect(await storage.removeUnused(), 1);
    expect(unused.existsSync(), isFalse);
    expect(used.existsSync(), isTrue);

    await storage.clear(CacheKind.temporary);
    expect(left.existsSync(), isFalse);
    await storage.clear(CacheKind.covers);
    expect(used.existsSync(), isFalse);
    await storage.clear(CacheKind.pictures);
    expect(fetched.existsSync(), isFalse);
    // Each kind clears nothing but its own.
    expect(other.existsSync(), isTrue);
    expect((await storage.measure())[CacheKind.app], (files: 1, bytes: 10));
    await storage.clear(CacheKind.app);
    expect(other.existsSync(), isFalse);
    expect(song.existsSync(), isTrue);
  });

  test('sizes read well', () {
    expect(formatBytes(0), '0 B');
    expect(formatBytes(812400), '812 KB');
    expect(formatBytes(14200000), '14.2 MB');
    expect(formatBytes(1250000000), '1.25 GB');
  });
}
