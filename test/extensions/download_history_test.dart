import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/app/providers.dart';
import 'package:noctune/data/models/track.dart';
import 'package:noctune/data/repositories/library_repository.dart';
import 'package:noctune/features/extensions/download_history.dart';
import 'package:noctune/features/extensions/extension_auto_update.dart';
import 'package:noctune/features/extensions/extension_channel.dart';
import 'package:noctune/features/extensions/extension_controller.dart';
import 'package:noctune/features/extensions/extension_models.dart';
import 'package:noctune/features/extensions/extension_repositories.dart';
import 'package:noctune/features/settings/settings_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Channel extends ExtensionChannel {
  String path = '';
  final updated = <String>[];

  @override
  bool get isSupported => true;

  @override
  Future<List<InstalledExtension>> init({required String musicDir}) async =>
      const [];

  @override
  Future<String?> download(
    ExtensionTrackResult track, {
    required String musicDir,
    String? providerId,
    String? quality,
  }) async => path;

  List<InstalledExtension> get _list => [
    for (final (id, enabled, latest) in [
      ('new', true, '1.1.0'),
      ('same', true, '1.0.0'),
      ('off', false, '1.1.0'),
    ])
      InstalledExtension.fromMap({
        'id': id,
        'name': id,
        'version': updated.contains(id) ? latest : '1.0.0',
        'latestVersion': latest,
        'enabled': enabled,
      }),
  ];

  @override
  Future<List<InstalledExtension>> checkUpdates() async => _list;

  @override
  Future<List<InstalledExtension>> updateFromRegistry({String? id}) async {
    updated.add(id!);
    return _list;
  }
}

class _Library extends Fake implements LibraryRepository {
  List<Track> songs = const [];

  @override
  Future<List<Track>> tracks({
    TrackSort sort = TrackSort.title,
    bool ascending = true,
  }) async => songs;
}

class _Repositories extends ExtensionRepositories {
  @override
  Future<void> refresh() async {}
}

const _track = ExtensionTrackResult(
  id: '7',
  title: 'Song',
  artist: 'Artist',
  providerId: 'p',
);

void main() {
  late SharedPreferences prefs;
  late _Channel channel;
  late Directory music;
  late _Library library;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    channel = _Channel();
    library = _Library();
    music = await Directory.systemTemp.createTemp('noctune_history');
    addTearDown(() => music.delete(recursive: true));
    channel.path = '${music.path}/song.mp3';
    await File(channel.path).writeAsString('song');
  });

  /// The app as it starts.
  ProviderContainer open() {
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        extensionChannelProvider.overrideWithValue(channel),
        libraryRepositoryProvider.overrideWithValue(library),
        extensionRepositoriesProvider.overrideWith(_Repositories.new),
      ],
    );
    addTearDown(container.dispose);
    container.listen(extensionControllerProvider, (_, _) {});
    return container;
  }

  test('finished downloads are there after a restart, and play', () async {
    await open()
        .read(extensionControllerProvider.notifier)
        .downloadTrack(_track);
    final again = open();
    final item = again.read(extensionControllerProvider).downloadQueue.single;
    expect(item.track.title, 'Song');
    expect(item.status, ExtensionDownloadStatus.completed);
    expect(
      await Future.delayed(
        const Duration(milliseconds: 50),
        () => again
            .read(extensionControllerProvider)
            .downloadedPaths[_track.uniqueKey],
      ),
      channel.path,
    );
  });

  test('a download that was moved is found again in the library', () async {
    final app = open();
    final controller = app.read(extensionControllerProvider.notifier);
    await controller.downloadTrack(_track);
    final moved = '${music.path}/Albums/01 song.mp3';
    library.songs = [
      Track(
        uri: moved,
        fileName: '01 song.mp3',
        folder: '${music.path}/Albums',
        title: 'Song',
        artist: 'Artist',
        duration: Duration.zero,
        dateAdded: DateTime(2026),
        dateModified: DateTime(2026),
      ),
    ];
    expect(await controller.relinkDownloads(), (relinked: 0, missing: 0));
    await File(channel.path).delete();
    expect(await controller.relinkDownloads(), (relinked: 1, missing: 0));
    final state = app.read(extensionControllerProvider);
    expect(state.downloadQueue.single.filePath, moved);
    expect(state.downloadedPaths[_track.uniqueKey], moved);
  });

  test('only downloads whose files are gone are cleaned up', () async {
    final app = open();
    final controller = app.read(extensionControllerProvider.notifier);
    await controller.downloadTrack(_track);
    expect(await controller.cleanUpDownloads(), 0);
    await File(channel.path).delete();
    expect(await controller.cleanUpDownloads(), 1);
    expect(app.read(extensionControllerProvider).downloadQueue, isEmpty);
    expect(app.read(extensionControllerProvider).downloadedPaths, isEmpty);
    expect(DownloadHistory(prefs).read(), isEmpty);
  });

  test('a song that was deleted can be downloaded again', () async {
    final app = open();
    final controller = app.read(extensionControllerProvider.notifier);
    await controller.downloadTrack(_track);
    controller.forgetDownload('/another/song.flac');
    expect(app.read(extensionControllerProvider).downloadedPaths, hasLength(1));
    controller.forgetDownload(channel.path);
    expect(app.read(extensionControllerProvider).downloadedPaths, isEmpty);
    expect(DownloadHistory(prefs).read(), isEmpty);
  });

  test('a card that is out takes nothing off the history', () async {
    expect(storageRootOf('/storage/12-AB/Music/a.mp3'), '/storage/12-AB');
    expect(await isFileGone('/storage/12-AB/Music/a.mp3'), isFalse);
    expect(await isFileGone('content://media/7'), isFalse);
  });

  test('nothing is kept while saving is off', () async {
    final app = open();
    await app.read(extensionControllerProvider.notifier).downloadTrack(_track);
    app.read(settingsProvider.notifier).setSaveDownloadHistory(false);
    await Future<void>.delayed(Duration.zero);
    expect(DownloadHistory(prefs).read(), isEmpty);
    await app.read(extensionControllerProvider.notifier).downloadTrack(_track);
    expect(DownloadHistory(prefs).read(), isEmpty);
  });

  test('enabled extensions update by themselves, once', () async {
    final app = open();
    final updater = app.read(extensionAutoUpdateProvider.notifier);
    await updater.check();
    expect(channel.updated, ['new']);
    expect(app.read(extensionAutoUpdateProvider), 1);
    await updater.check();
    expect(channel.updated, ['new']);
  });

  test('extensions stay as they are while the setting is off', () async {
    final app = open();
    app.read(settingsProvider.notifier).setAutoUpdateExtensions(false);
    await app.read(extensionAutoUpdateProvider.notifier).check();
    expect(channel.updated, isEmpty);
  });
}
