import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/app/providers.dart';
import 'package:noctune/core/tags/tag_editor.dart';
import 'package:noctune/features/extensions/download_options.dart';
import 'package:noctune/features/extensions/extension_channel.dart';
import 'package:noctune/features/extensions/extension_controller.dart';
import 'package:noctune/features/extensions/extension_models.dart';
import 'package:noctune/features/playback/analysis/audio_analysis.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import '../core/tags/tag_fixtures.dart';

/// Puts a small FLAC file and what comes with it where a download goes.
class _Channel extends ExtensionChannel {
  final asked = <String?>[];
  final indexed = <String>[];
  final failing = <String?>{};
  final holds = <bool>[];
  bool wifi = true;

  /// Downloads wait for these where there are any.
  Completer<void>? gate;
  var running = 0, most = 0;

  @override
  bool get isSupported => true;

  @override
  Future<List<InstalledExtension>> init({required String musicDir}) async => [
    for (final id in ['a', 'b', 'c'])
      InstalledExtension.fromMap({
        'id': id,
        'name': id,
        'enabled': true,
        'hasDownloadProvider': true,
      }),
  ];

  @override
  Future<bool> onWifi() async => wifi;

  @override
  Future<void> index(List<String> paths) async => indexed.addAll(paths);

  @override
  Future<void> holdDownloads(bool hold) async => holds.add(hold);

  @override
  Future<String?> download(
    ExtensionTrackResult track, {
    required String musicDir,
    String? providerId,
    String? quality,
  }) async {
    asked.add(providerId);
    running++;
    if (running > most) most = running;
    await gate?.future;
    running--;
    if (failing.contains(providerId)) throw Exception('$providerId is down');
    final stem = p.join(
      musicDir,
      'Extensions',
      '${track.artist} - ${track.title}',
    );
    await Directory(p.dirname(stem)).create(recursive: true);
    await File('$stem.flac').writeAsBytes(flacFile());
    await File('$stem.lrc').writeAsString('[00:01.00]La');
    await File('$stem.cover.jpg').writeAsBytes([0xff, 0xd8, 1, 2, 3]);
    await File('$stem.meta.json').writeAsString(
      jsonEncode({
        'title': track.title,
        'artist': track.artist,
        'album': 'Album',
        'album_artist': 'Ann',
        'release_date': '2024-05-06',
        'track_number': 2,
        'total_tracks': 9,
        'label': 'Label',
        'genre': 'Pop, Rock',
      }),
    );
    return '$stem.flac';
  }
}

ExtensionTrackResult _song(String title) => ExtensionTrackResult(
  id: title,
  title: title,
  artist: 'Ann, Bob',
  providerId: 'p',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory temp;
  late AppPaths paths;
  late _Channel channel;
  late ProviderContainer app;

  Future<ExtensionController> open([Map<String, Object> options = const {}]) {
    SharedPreferences.setMockInitialValues(options);
    return SharedPreferences.getInstance().then((prefs) async {
      app = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          appPathsProvider.overrideWithValue(paths),
          extensionChannelProvider.overrideWithValue(channel),
          audioAnalysisServiceProvider.overrideWithValue(
            AudioAnalysisService(p.join(temp.path, 'analysis')),
          ),
        ],
      );
      addTearDown(app.dispose);
      app.listen(extensionControllerProvider, (_, _) {});
      await pumpEventQueue();
      return app.read(extensionControllerProvider.notifier);
    });
  }

  setUp(() {
    temp = Directory.systemTemp.createTempSync('noctune_download');
    paths = (
      artworkDir: p.join(temp.path, 'artwork'),
      musicDir: p.join(temp.path, 'own'),
      coverDir: p.join(temp.path, 'support', 'covers'),
    );
    channel = _Channel();
  });
  tearDown(() async {
    // Windows lets go of the files a moment later.
    for (var i = 0; temp.existsSync() && i < 20; i++) {
      try {
        temp.deleteSync(recursive: true);
      } on FileSystemException {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    }
  });

  List<String> files(String folder) => [
    if (Directory(folder).existsSync())
      for (final file in Directory(folder).listSync(recursive: true))
        if (file is File)
          p.url.joinAll(p.split(p.relative(file.path, from: folder))),
  ]..sort();

  test('without any choices a song goes where it always went', () async {
    final downloads = await open();
    final path = await downloads.downloadTrack(_song('One'));
    expect(path, p.join(paths.musicDir, 'Extensions', 'Ann, Bob - One.flac'));
    expect(files(paths.musicDir), [
      'Extensions/Ann, Bob - One.cover.jpg',
      'Extensions/Ann, Bob - One.flac',
      'Extensions/Ann, Bob - One.lrc',
      'Extensions/Ann, Bob - One.meta.json',
    ]);
    // Nothing half-made is left behind.
    expect(files(p.join(temp.path, 'support', 'downloading')), isEmpty);
    expect(channel.holds, [true, false]);
  });

  test('names, folders and tags follow the settings', () async {
    final chosen = p.join(temp.path, 'shared');
    final downloads = await open({
      DownloadOptions.folder.key: chosen,
      DownloadOptions.fileName.key: '{track} {title}',
      DownloadOptions.folders.key: 'artist_album',
      DownloadOptions.folderCover.key: true,
      DownloadOptions.genreSeparator.key: ' / ',
      DownloadOptions.leftOutTags.key: 'label',
      DownloadOptions.artistTags.key: 'primary',
    });
    final path = await downloads.downloadTrack(_song('One'));
    expect(path, p.join(chosen, 'Ann', 'Album', '02 One.flac'));
    expect(files(chosen), [
      'Ann/Album/02 One.flac',
      'Ann/Album/02 One.lrc',
      'Ann/Album/folder.jpg',
    ]);
    expect(channel.indexed, [path]);
    final tags = readTagFields(path!);
    expect(tags[TagField.title], 'One');
    expect(tags[TagField.artist], 'Ann');
    expect(tags[TagField.genre], 'Pop / Rock');
    // The number of songs on the album stays.
    expect(tags[TagField.trackNumber], '2/12');
    expect(tags[TagField.label] ?? '', isEmpty);
  });

  test('a folder that cannot be written to loses no song', () async {
    final blocked = File(p.join(temp.path, 'file'))..writeAsStringSync('x');
    final downloads = await open({DownloadOptions.folder.key: blocked.path});
    final path = await downloads.downloadTrack(_song('One'));
    expect(p.isWithin(paths.musicDir, path!), isTrue);
    expect(File(path).existsSync(), isTrue);
  });

  test('another song with the same name is not written over', () async {
    final downloads = await open({DownloadOptions.fileName.key: 'Song'});
    final one = await downloads.downloadTrack(_song('One'));
    final two = await downloads.downloadTrack(_song('Two'));
    expect(p.basename(one!), 'Song.flac');
    expect(p.basename(two!), 'Song (2).flac');
    expect(readTagFields(one)[TagField.title], 'One');
    // The same one again takes its own place.
    expect(await downloads.downloadTrack(_song('One')), one);
    expect(
      files(p.join(paths.musicDir, 'Extensions'))
          .where((name) => name.endsWith('.flac')),
      hasLength(2),
    );
  });

  test('songs wait for their turn, and a removed one never starts', () async {
    channel.gate = Completer();
    final downloads = await open({DownloadOptions.atOnce.key: 1});
    final one = downloads.downloadTrack(_song('One'));
    final two = downloads.downloadTrack(_song('Two'));
    final three = downloads.downloadTrack(_song('Three'));
    await pumpEventQueue();
    ExtensionDownloadStatus of(String title) => app
        .read(extensionControllerProvider)
        .downloadQueue
        .firstWhere((item) => item.track.title == title)
        .status;
    expect(of('Two'), ExtensionDownloadStatus.queued);
    downloads.removeDownloadItem(_song('Two').uniqueKey);
    expect(await two, isNull);
    channel.gate!.complete();
    expect(await one, isNotNull);
    expect(await three, isNotNull);
    expect(channel.most, 1);
    expect(channel.asked, hasLength(2));
  });

  test('downloads wait for Wi-Fi', () async {
    channel.wifi = false;
    final downloads = await open({DownloadOptions.wifiOnly.key: true});
    final done = downloads.downloadTrack(_song('One'));
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(channel.asked, isEmpty);
    expect(
      app.read(extensionControllerProvider).downloadQueue.single.status,
      ExtensionDownloadStatus.queued,
    );
    channel.wifi = true;
    expect(await done, isNotNull);
  });

  test('other services are only asked where the settings say so', () async {
    channel.failing.add('a');
    var downloads = await open();
    await expectLater(
      downloads.downloadTrack(_song('One'), providerId: 'a'),
      throwsException,
    );
    expect(channel.asked, ['a']);

    channel.asked.clear();
    downloads = await open({
      DownloadOptions.fallback.key: true,
      DownloadOptions.noFallback.key: 'b',
    });
    expect(
      await downloads.downloadTrack(_song('One'), providerId: 'a'),
      isNotNull,
    );
    expect(channel.asked, ['a', 'c']);
  });

  test('a known song is skipped, unless in another quality', () async {
    final downloads = await open({
      DownloadOptions.skipKnown.key: true,
      DownloadOptions.keepQualities.key: true,
    });
    final first = await downloads.downloadTrack(_song('One'), quality: 'hi');
    await downloads.downloadTrack(_song('One'), quality: 'hi');
    expect(channel.asked, hasLength(1));
    final other = await downloads.downloadTrack(_song('One'), quality: 'lo');
    expect(channel.asked, hasLength(2));
    expect(other, isNot(first));
    expect(File(first!).existsSync(), isTrue);
    expect(p.basename(other!), startsWith('Ann, Bob - One ['));
  });

  test('failed downloads go on a list', () async {
    channel.failing.add('a');
    final folder = p.join(temp.path, 'shared');
    final downloads = await open({
      DownloadOptions.exportFailed.key: true,
      DownloadOptions.folder.key: folder,
    });
    await expectLater(
      downloads.downloadTrack(_song('One'), providerId: 'a'),
      throwsException,
    );
    await Future<void>.delayed(const Duration(milliseconds: 100));
    final list = files(folder).single;
    expect(list, startsWith('failed_downloads_'));
    expect(
      File(p.join(folder, list)).readAsStringSync(),
      contains('One - Ann, Bob'),
    );
  });

  test('every choice has a name of its own', () {
    final names = {for (final option in DownloadOptions.all) option.key};
    expect(names, hasLength(DownloadOptions.all.length));
  });
}
