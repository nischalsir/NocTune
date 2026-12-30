// Renders the main screens to PNG files so their layout can be reviewed
// without a device. Uses fixed sample data, never the real library.
//
//     flutter test tool/preview_screens.dart --dart-define=OUT=<folder>
// ignore_for_file: invalid_use_of_visible_for_testing_member

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/app/app.dart';
import 'package:noctune/app/providers.dart';
import 'package:noctune/core/app_log.dart';
import 'package:noctune/core/theme/noc_palette.dart';
import 'package:noctune/core/theme/noc_theme.dart';
import 'package:noctune/data/models/playlist.dart';
import 'package:noctune/data/models/track.dart';
import 'package:noctune/data/repositories/library_repository.dart';
import 'package:noctune/features/equalizer/equalizer_controller.dart';
import 'package:noctune/third_party/mornye/rewind/rewind_card.dart';
import 'package:noctune/features/equalizer/equalizer_settings.dart';
import 'package:noctune/features/audio_output/audio_output_settings.dart';
import 'package:noctune/features/extensions/extension_channel.dart';
import 'package:noctune/features/extensions/extension_controller.dart';
import 'package:noctune/features/extensions/extension_detail_page.dart';
import 'package:noctune/features/extensions/extension_health.dart';
import 'package:noctune/features/extensions/extension_models.dart';
import 'package:noctune/features/extensions/extension_repo_screen.dart';
import 'package:noctune/features/extensions/extension_repositories.dart';
import 'package:noctune/features/extensions/extension_repositories_page.dart';
import 'package:noctune/features/extensions/extensions_screen.dart';
import 'package:noctune/features/recognition/song_recognition_controller.dart';
import 'package:noctune/features/recognition/song_recognition_page.dart';
import 'package:noctune/third_party/mornye/song_recognition.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:noctune/features/home/home_mixes.dart';
import 'package:noctune/features/home/home_picks.dart';
import 'package:noctune/features/home/top_picks_shelf.dart';
import 'package:noctune/features/library/covers.dart';
import 'package:noctune/features/library/scan/scan_controller.dart';
import 'package:noctune/features/library/song_files.dart';
import 'package:noctune/features/library/song_info_sheet.dart';
import 'package:noctune/features/library/wishlist.dart';
import 'package:noctune/core/tags/tag_editor.dart';
import 'package:noctune/features/lyrics/lyrics.dart';
import 'package:noctune/features/lyrics/lyrics_source.dart';
import 'package:noctune/features/playback/analysis/audio_analysis.dart';
import 'package:noctune/features/playback/analysis/hires_report.dart';
import 'package:noctune/features/playback/analysis/spectrogram_colors.dart';
import 'package:noctune/features/playback/audio_capabilities.dart';
import 'package:noctune/core/kept_options.dart';
import 'package:noctune/features/playback/noc_audio_handler.dart';
import 'package:noctune/features/playback/now_playing_route.dart';
import 'package:noctune/features/playback/now_playing_screen.dart';
import 'package:noctune/features/playback/playback_mapping.dart';
import 'package:noctune/features/playback/playback_options.dart';
import 'package:noctune/features/playback/sleep_timer.dart';
import 'package:noctune/features/playback/system_volume.dart';
import 'package:noctune/features/settings/listening.dart';
import 'package:noctune/features/settings/pages/app_page.dart';
import 'package:noctune/features/settings/pages/appearance_page.dart';
import 'package:noctune/features/settings/pages/backup_page.dart';
import 'package:noctune/features/settings/pages/notifications_page.dart';
import 'package:noctune/features/settings/pages/playback_page.dart';
import 'package:noctune/features/settings/places/settings_profile_card.dart';
import 'package:noctune/third_party/mornye/profile/profile_overview.dart';
import 'package:noctune/third_party/mornye/autoplay_taste.dart' show AutoplayTastePlay;
import 'package:noctune/third_party/mornye/autoplay_personalization.dart' show AutoplayFeedbackKind;
import 'package:noctune/features/profile/profile_overview_provider.dart';
import 'package:noctune/features/settings/places/place_tile.dart';
import 'package:noctune/features/equalizer/equalizer_screen.dart';
import 'package:noctune/third_party/mornye/profile/profile_page.dart';
import 'package:noctune/features/settings/pages/logs_page.dart';
import 'package:noctune/features/settings/pages/lyrics_providers_page.dart';
import 'package:noctune/features/settings/pages/statistics_page.dart';
import 'package:noctune/features/settings/pages/storage_page.dart';
import 'package:noctune/features/settings/settings_page_frame.dart';
import 'package:noctune/features/settings/storage.dart';
import 'package:noctune/third_party/mornye/material/settings_place.dart';
import 'package:noctune/features/startup/startup_prompts.dart';
import 'package:noctune/features/startup/update_dialog.dart';
import 'package:noctune/features/startup/update_service.dart';
import 'package:noctune/third_party/mornye/update_download.dart';
import 'package:noctune/third_party/mornye/library_mixes.dart';
import 'package:noctune/third_party/mornye/material/home_stage.dart';
import 'package:noctune/third_party/mornye/switch.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'preview_feed.dart';

const _out = String.fromEnvironment('OUT');
const _material = String.fromEnvironment('LOOK') == 'material';
// The fonts Flutter ships for Material apps; `flutter test` sets FLUTTER_ROOT.
final _fonts =
    '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';

// The playlist page asks for the repository; the previews never write to it.
class _NoRepository extends Fake implements LibraryRepository {
  @override
  Future<String?> importedLyrics(int trackId) async => null;

  static List<Track> songs = const [];

  @override
  Stream<void> get changes => const Stream.empty();

  @override
  Future<List<Track>> tracksByIds(List<int> ids) async => [
    for (final song in songs)
      if (ids.contains(song.id)) song,
  ];

  @override
  Future<List<TrackGroupSummary>> groups(
    TrackGroup group, {
    ArtistGrouping artists = ArtistGrouping.track,
  }) async => const [];
}

/// A year of listening to [library], more in the evenings of some months.
class _YearOfPlays extends _NoRepository {
  _YearOfPlays(this.library);

  final List<Track> library;

  @override
  Future<List<Track>> tracks({
    TrackSort sort = TrackSort.title,
    bool ascending = true,
  }) async => library;

  @override
  Future<Map<int, Duration>> listenedPerPlay() async => const {};

  @override
  Future<List<OnlinePlay>> onlinePlays() async => const [];

  @override
  Future<List<({int trackId, DateTime at})>> playTimes(
    DateTime start,
    DateTime end,
  ) async {
    final now = DateTime.now();
    return [
      for (var day = 0; day < 340; day++)
        for (var i = 0; i < (day * 7 + day ~/ 30) % 9; i++)
          (
            trackId: 1 + (i * i + day ~/ 40) % library.length,
            at: DateTime(now.year, now.month, now.day - day, 20, i),
          ),
    ];
  }
}

class _NeverPlayed extends _YearOfPlays {
  _NeverPlayed(super.library);

  @override
  Future<List<({int trackId, DateTime at})>> playTimes(
    DateTime start,
    DateTime end,
  ) async => const [];
}

/// An analysis of a song that never was: beats over a falling spectrum.
class _Analysis extends AudioAnalysisService {
  _Analysis() : super('nowhere');

  static const _rows = 512;
  static const _columns = 700;

  @override
  Future<AudioAnalysis?> cached(Track track) async {
    final random = math.Random(3);
    final plane = Uint8List.fromList([
      for (var y = 0; y < _rows; y++)
        for (var x = 0; x < _columns; x++)
          (y > 430
                  ? random.nextInt(12)
                  : 215 -
                        y * 0.32 -
                        (x % 14) * (1 + y / 120) -
                        random.nextInt(24) -
                        (x < 60 ? 70 : 0))
              .clamp(0, 255)
              .round(),
    ]);
    return AudioAnalysis(
      mime: 'audio/flac',
      sampleRate: 96000,
      bitDepth: 24,
      frames: 96000 * 214,
      peakDb: -0.19,
      rmsDb: -9.3,
      lufs: -7.1,
      truePeakDb: 2.33,
      channels: const [
        (peakDb: -0.19, rmsDb: -9.33, peakCount: 1483),
        (peakDb: -0.05, rmsDb: -9.28, peakCount: 1879),
      ],
      rows: _rows,
      columns: _columns,
      planes: [plane, plane, plane],
      cutoffHz: 40300,
    );
  }

  @override
  Future<ui.Image> picture(AudioAnalysis analysis, int plane) {
    final colors = spectrogramPalette();
    final levels = analysis.planes[plane];
    final done = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      Uint32List.fromList([
        for (var y = _rows - 1; y >= 0; y--)
          for (var x = 0; x < _columns; x++) colors[levels[y * _columns + x]],
      ]).buffer.asUint8List(),
      _columns,
      _rows,
      ui.PixelFormat.rgba8888,
      done.complete,
    );
    return done.future;
  }

  @override
  Future<Map<String, Object?>> gainTags(Track track) async => const {
    'replaygain_track_gain': '-6.52 dB',
    'replaygain_track_peak': '0.988831',
  };

  @override
  AnalysisRequest<HiResCheckResult> inspect(Track track) => AnalysisRequest(
    Future.value(
      HiResCheckResult.fromJson({
        'verdict': 'genuine_hires',
        'declared_sample_rate': 96000,
        'declared_bit_depth': 24,
        'effective_bit_depth': 24,
        'total_duration_s': 214.0,
        'cutoff_frequency_hz': 40300.0,
        'report': {
          'grade': 'clean',
          'integrity': {
            'status': 'verified',
            'computed_md5': '6f447fd5ea38bcdca176db6ec5a1b160',
          },
          'bit_depth': {'status': 'full', 'resolution_bits': 24.0},
          'bandwidth': {'lowpass_class': 'none'},
          'lossy': {'status': 'not_checked'},
          'spectrum': {
            'step_hz': 300.0,
            'db': [
              for (var i = 0; i < 160; i++)
                -12 - i * 0.55 - 6 * math.sin(i / 5).abs(),
            ],
          },
        },
      }),
    ),
    () {},
  );
}

class _Storage extends Fake implements StorageService {
  @override
  bool get downloading => false;

  @override
  Future<StorageUse> measure() async => const {
    CacheKind.covers: (files: 312, bytes: 48300000),
    CacheKind.analyses: (files: 9, bytes: 2100000),
    CacheKind.temporary: (files: 0, bytes: 0),
    CacheKind.pictures: (files: 87, bytes: 31000000),
  };
}

/// Takes the equaliser's settings and does nothing with them.
class _SilentHandler extends Fake implements NocAudioHandler {
  @override
  int queueGeneration = 0;

  @override
  bool resumesSession = true;

  @override
  Duration get position => const Duration(seconds: 63);

  @override
  // ignore: overridden_fields
  final playbackState = BaseAudioHandler().playbackState;

  @override
  Future<void> applyEqualizer(EqualizerSettings settings) async {}

  @override
  Future<void> applyAudioOutput(
    AudioOutputSettings settings, {
    bool reload = true,
  }) async {}
}

/// One that also keeps what the playback settings and sheets change.
class _OptionsHandler extends _SilentHandler {
  @override
  Future<void> applyOptions(PlaybackOptions options) async {}

  @override
  Future<void> applySongTempos(Map<String, PlaybackTempo> tempos) async {}

  @override
  Future<void> applySongGains(Map<String, double> gains) async {}

  @override
  // ignore: overridden_fields
  late final sleepTimer = SleepTimer(
    pause: () async {},
    setGain: (_) {},
    setPauseAtEnd: (_) {},
  );
}

/// An online source with a fixed feed.
/// With a few extensions installed.
class _Shelf extends _Online {
  const _Shelf();

  static final _list = [
    for (final map in const [
      {
        'id': 'deezer',
        'displayName': 'Deezer',
        'version': '1.3.11',
        'latestVersion': '1.3.12',
        'description':
            'Deezer metadata and lossless Hi-Res downloads, with audio '
            'quality measured from each downloaded file and complete release '
            'metadata. It also finds songs, albums, artists and playlists, '
            'and fills in what your own files leave out.',
        'hasMetadataProvider': true,
        'hasDownloadProvider': true,
        'hasCustomSearch': true,
        'permissions': ['network:api.deezer.com', 'storage', 'file'],
        'urlPatterns': ['deezer.com'],
        'qualityOptions': [
          {'id': 'flac', 'label': 'Lossless', 'description': 'FLAC'},
          {'id': 'mp3', 'label': 'High', 'description': 'MP3 320'},
        ],
        'settings': [
          {'key': 'lyrics', 'label': 'Keep lyrics', 'type': 'boolean'},
        ],
      },
      {
        'id': 'spotify-web',
        'displayName': 'Spotify Web',
        'version': '2.0.0',
        'description': 'Finds songs and names.',
        'hasMetadataProvider': true,
        'enabled': false,
      },
      {
        'id': 'gamma',
        'displayName': 'Gamma',
        'version': '3.0.0',
        'description': 'Words for your songs.',
        'hasLyricsProvider': true,
        'status': 'error',
        'errorMessage': 'index.js is missing',
      },
    ])
      InstalledExtension.fromMap(map),
  ];

  @override
  Future<List<InstalledExtension>> init({required String musicDir}) async =>
      _list;

  @override
  Future<List<InstalledExtension>> list() async => _list;

  @override
  Future<List<InstalledExtension>> checkUpdates() async => _list;
}

/// An online source with a fixed feed.
class _Online extends ExtensionChannel {
  const _Online();

  @override
  bool get isSupported => true;

  @override
  Future<List<InstalledExtension>> init({required String musicDir}) async =>
      const [];

  @override
  Future<List<InstalledExtension>> list() async => const [];

  @override
  Future<ExtensionHomeFeed> getHomeFeed({
    List<String> seedArtists = const [],
    List<String> seedTracks = const [],
    String? providerId,
    String? chipParams,
  }) async {
    ExtensionTrackResult song(String title, String artist) =>
        ExtensionTrackResult(id: title, title: title, artist: artist);
    return ExtensionHomeFeed(
      becauseArtist: 'Aurora Vale',
      forYou: [
        song('Northern Lights', 'Aurora Vale'),
        song('Winter Harbour', 'Ellis Grey'),
        song('A Long Way Round to the Other Side of the Bay', 'Marlowe'),
        song('Copper Wire', 'Aurora Vale'),
        song('Halfway Home', 'The Quiet Hours'),
        song('Second Sunrise', 'Marlowe'),
        song('Salt', 'Ellis Grey'),
      ],
      trending: [
        song('Neon Weather', 'Kite Season'),
        song('Call It Off', 'June Harper'),
        song('Slow Motion', 'Kite Season'),
        song('Parallel', 'Odd Numbers'),
      ],
    );
  }
}

/// An online source with an artist, an album and songs, all with covers.
class _Searching extends _Installed {
  const _Searching(this.covers);

  final List<String> covers;

  ExtensionTrackResult _result(String title, String artist, [String? type]) =>
      ExtensionTrackResult(
        id: title,
        title: title,
        artist: artist,
        album: 'Harbour Songs',
        coverUrl: covers[title.length % covers.length],
        duration: const Duration(minutes: 3, seconds: 24),
        providerId: 'alpha',
        providerName: 'Open Catalogue',
        itemType: type ?? 'track',
        raw: const {'album_id': 'a', 'artist_id': 'b'},
      );

  List<ExtensionTrackResult> get _songs => [
    _result('Northern Lights', 'Aurora Vale'),
    _result('Winter Harbour', 'Ellis Grey'),
    _result('A Long Way Round to the Other Side of the Bay', 'Marlowe'),
    _result('Copper Wire', 'Aurora Vale'),
    _result('Halfway Home', 'The Quiet Hours'),
    _result('Salt', 'Ellis Grey'),
  ];

  @override
  Future<List<ExtensionTrackResult>> search(
    String query, {
    int limit = 20,
    String? filter,
    String? providerId,
  }) async => switch (query) {
    'wait' => await Completer<List<ExtensionTrackResult>>().future,
    'fail' => throw StateError('The catalogue could not be reached.'),
    'zzzz' => const [],
    _ => [
      _result('Aurora Vale', '', 'artist'),
      _result('Harbour Songs', 'Aurora Vale', 'album'),
      ..._songs,
    ],
  };

  @override
  Future<List<InstalledExtension>> checkUpdates() => list();

  @override
  Future<List<InstalledExtension>> setRepositoryExtensions(
    List<Map<String, String>> extensions,
  ) => list();

  @override
  Future<OpenedLink?> openLink(String url) async =>
      OpenedLink(name: 'Evening by the harbour', tracks: _songs);

  @override
  Future<ExtensionAlbumDetails?> getAlbum({
    required String providerId,
    required String albumId,
  }) async => ExtensionAlbumDetails(
    id: albumId,
    name: 'Harbour Songs',
    artist: 'Aurora Vale',
    coverUrl: covers.first,
    tracks: _songs,
  );

  @override
  Future<ExtensionArtistDetails?> getArtist({
    required String providerId,
    required String artistId,
  }) async => ExtensionArtistDetails(
    id: artistId,
    name: 'Aurora Vale',
    coverUrl: covers.last,
    topTracks: _songs,
    albums: [_result('Harbour Songs', 'Aurora Vale', 'album')],
  );
}

/// Reaches the internet, or here only this machine: tests are kept from it.
class _RealHttp extends HttpOverrides {}

/// A source with a front page, whose covers are served from [host].
class _Fed extends _Searching {
  const _Fed(super.covers);

  @override
  Future<List<ExtensionFeedSection>> browseFeed(String providerId) async => [
    (
      title: 'For you',
      items: [
        for (final title in const [
          'Holiday Classical',
          'Evening by the Harbour',
          'Acoustic Morning',
          'Rainy Day Jazz',
          'Focus',
        ])
          _result(title, 'Open Catalogue', 'playlist'),
        for (final title in const ['Harbour Songs', 'Neon Weather', 'Salt'])
          _result(title, 'Aurora Vale', 'album'),
      ],
    ),
  ];

  @override
  Future<ExtensionAlbumDetails?> getPlaylist({
    required String providerId,
    required String playlistId,
  }) async => ExtensionAlbumDetails(
    id: playlistId,
    name: playlistId,
    artist: '',
    tracks: [..._songs, ..._songs],
  );

  @override
  Future<List<ExtensionTrackResult>> relatedTracks(
    String providerId,
    List<Map<String, Object?>> seeds, {
    int limit = 25,
  }) async => _songs;
}

/// Three extensions: one with everything, one with an update, one that failed.
class _Installed extends _Online {
  const _Installed();

  @override
  Future<List<InstalledExtension>> init({required String musicDir}) => list();

  @override
  Future<List<InstalledExtension>> list() async => [
    for (final map in const [
      {
        'id': 'alpha',
        'displayName': 'Open Catalogue',
        'version': '1.0.0',
        'description': 'Finds songs, albums and artists in an open catalogue.',
        'hasMetadataProvider': true,
        'hasCustomSearch': true,
        'hasHomeFeed': true,
        'hasRelatedTracks': true,
        'hasUrlHandler': true,
        'urlPatterns': ['catalogue.example'],
        'permissions': ['network:catalogue.example', 'storage'],
        'serviceHealth': [
          {
            'label': 'Catalogue search',
            'url': 'https://catalogue.example/health',
            'required': true,
          },
          {'label': 'Covers', 'url': 'https://catalogue.example/covers'},
        ],
        'searchPlaceholder': 'Search the catalogue',
        'hasDownloadProvider': true,
        'qualityOptions': [
          {'id': 'best', 'label': 'Best'},
          {'id': 'small', 'label': 'Small', 'description': 'Smaller files'},
        ],
        'settings': [
          {
            'key': 'safe',
            'type': 'boolean',
            'label': 'Safe search',
            'value': true,
          },
          {
            'key': 'region',
            'type': 'select',
            'label': 'Region',
            'value': 'NP',
            'options': ['US', 'NP'],
          },
          {'key': 'limit', 'type': 'number', 'label': 'Results', 'value': 20},
        ],
      },
      {
        'id': 'beta',
        'displayName': 'Lyric Finder',
        'version': '2.0.0',
        'latestVersion': '2.1.0',
        'description': 'Brings timed lyrics.',
        'hasLyricsProvider': true,
      },
      {
        'id': 'gamma',
        'displayName': 'Broken One',
        'version': '3.0.0',
        'status': 'error',
        'errorMessage': 'index.js is missing',
      },
    ])
      InstalledExtension.fromMap(map),
  ];
}

class _PreviewMicrophone extends SongMicrophone {
  _PreviewMicrophone({required this.allowed});

  final bool allowed;
  final sound = StreamController<Uint8List>.broadcast();

  @override
  Future<PermissionStatus> request() async =>
      allowed ? PermissionStatus.granted : PermissionStatus.denied;

  @override
  Stream<Uint8List> listen() => sound.stream;
}

class _IdleScan extends ScanController {
  @override
  ScanState build() => const ScanIdle();

  @override
  Future<void> refreshIfPermitted() async {}
}

Future<void> _loadFonts() async {
  final roboto = FontLoader('Roboto');
  for (final name in ['Regular', 'Medium', 'Bold', 'Black']) {
    roboto.addFont(
      File('$_fonts/Roboto-$name.ttf').readAsBytes().then(ByteData.sublistView),
    );
  }
  await roboto.load();
  final icons = FontLoader('MaterialIcons')
    ..addFont(
      File('$_fonts/MaterialIcons-Regular.otf')
          .readAsBytes()
          .then(ByteData.sublistView),
    );
  await icons.load();
  // The app's own typefaces and the icon font of the navigation bar, read
  // from the asset bundle the test runner builds.
  for (final (family, asset) in const [
    ('Inter', 'assets/fonts/InterVariable.ttf'),
    ('Google Sans Flex', 'assets/fonts/GoogleSansFlex.ttf'),
    ('Material Symbols Rounded', 'assets/fonts/MaterialSymbolsRounded.ttf'),
    (
      'packages/cupertino_icons/CupertinoIcons',
      'packages/cupertino_icons/assets/CupertinoIcons.ttf',
    ),
  ]) {
    await (FontLoader(family)..addFont(rootBundle.load(asset))).load();
  }
}

Future<String> _cover(String name, Color a, Color b) async {
  final recorder = ui.PictureRecorder();
  const rect = Rect.fromLTWH(0, 0, 400, 400);
  Canvas(recorder)
    ..drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [a, b],
        ).createShader(rect),
    )
    ..drawCircle(const Offset(280, 140), 70, Paint()..color = Colors.white24);
  final image = await recorder.endRecording().toImage(400, 400);
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  final file = File('$_out/cover_$name.png')
    ..writeAsBytesSync(png!.buffer.asUint8List());
  return file.path;
}

class _NoFiles extends Fake implements SongFiles {}

void main() {
  testWidgets('render previews', (tester) async {
    Directory(_out).createSync(recursive: true);
    await tester.runAsync(_loadFonts);
    final covers = (await tester.runAsync(
      () async => [
        await _cover('a', const Color(0xFF3A6EA5), const Color(0xFF101C33)),
        await _cover('b', const Color(0xFFB8442F), const Color(0xFF2A0F14)),
        await _cover('c', const Color(0xFF5E8C61), const Color(0xFF142018)),
      ],
    ))!;

    Track track(int id, String title, String artist, String codec, int plays) =>
        Track(
          id: id,
          // One song may be a real file, for the page that reads its tags.
          uri: id == 1 && const bool.hasEnvironment('SONG')
              ? const String.fromEnvironment('SONG')
              : '/music/$title.flac',
          fileName: '$title.flac',
          folder: '/music',
          title: title,
          artist: artist,
          album: 'Midnight Sessions',
          duration: const Duration(minutes: 4, seconds: 12),
          codec: codec,
          sampleRate: 96000,
          bitDepth: 24,
          artPath: covers[id % covers.length],
          albumArtist: 'Aurora Vale',
          trackNumber: (id - 1) % 4 + 1,
          discNumber: (id - 1) ~/ 4 + 1,
          year: 2024,
          playCount: plays,
          dateAdded: DateTime(2026),
          dateModified: DateTime(2026),
        );
    final tracks = [
      track(1, 'Northern Lights', 'Aurora Vale', 'flac', 12),
      track(2, 'Paper Lanterns', 'The Quiet Hours', 'aac', 9),
      track(3, 'Low Tide', 'Marlowe', 'flac', 7),
      track(4, 'Glass Garden', 'Aurora Vale', 'eac3-joc', 5),
      track(5, 'Slow Train Home', 'Marlowe', 'flac', 3),
      track(6, 'After the Rain', 'The Quiet Hours', 'flac', 2),
      track(7, 'Harbour Lights', 'Marlowe', 'flac', 1),
    ];
    _NoRepository.songs = tracks;

    SharedPreferences.setMockInitialValues({
      'welcome_seen': true,
      'last_version_run': '1.0.0+1',
      'search_history': ['aurora vale', 'winter harbour', 'rain sounds'],
      // --dart-define=THEME=light renders the light theme instead.
      'theme_mode': const String.fromEnvironment('THEME', defaultValue: 'dark'),
      // --dart-define=LOOK=material renders the Material look instead.
      'theme_style': const String.fromEnvironment('LOOK', defaultValue: 'glass'),
      // --dart-define=SLEEVES=true shows the Material search as covers.
      'cover_search': const bool.fromEnvironment('SLEEVES'),
      'search_history_covers': jsonEncode({'aurora vale': covers[0], 'rain sounds': covers[2]}),
    });
    final preferences = await SharedPreferences.getInstance();
    const installed = AppVersion(1, 0, 0, 1);

    Future<void> shoot(
      String name, {
      required Widget child,
      required Track playing,
      bool atmos = false,
      // The lyrics' clock, for a shot that moves it by hand.
      Stream<Duration>? lyricsPosition,
      Future<void> Function()? act,
      LibraryRepository? repository,
      ExtensionChannel channel = const _Online(),
      List<Override> overrides = const [],
      // False to capture the frame [act] leaves, e.g. part-way through an
      // animation, instead of letting things come to rest first.
      bool settleAfterAct = true,
    }) async {
      // --dart-define=ONLY=7_ renders only the shots with that in their name.
      if (!name.contains(const String.fromEnvironment('ONLY'))) return;
      // Each shot starts with the songs as covers.
      await preferences.remove('library_songs_as_covers');
      tester.view.physicalSize = const Size(780, 1688);
      tester.view.devicePixelRatio = 2;
      final key = GlobalKey();
      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: [
            sharedPreferencesProvider.overrideWithValue(preferences),
            libraryRepositoryProvider.overrideWithValue(
              repository ?? _NoRepository(),
            ),
            audioHandlerProvider.overrideWithValue(_OptionsHandler()),
            coverStoreProvider.overrideWithValue(const CoverStore('nowhere')),
            extensionChannelProvider.overrideWithValue(channel),
            ...overrides,
            audioAnalysisServiceProvider.overrideWithValue(_Analysis()),
            equalizerBandsProvider.overrideWith(
              (ref) => (
                minDb: -15.0,
                maxDb: 15.0,
                centers: [60.0, 230.0, 910.0, 3600.0, 14000.0],
              ),
            ),
            storageServiceProvider.overrideWithValue(_Storage()),
            notificationAccessProvider.overrideWith((ref) => true),
            listeningSummaryProvider.overrideWith((ref, window) {
              final edges = listeningEdges(window, DateTime(2026, 3, 8));
              return ListeningSummary.of(
                edges: edges,
                log: [
                  for (var day = 0; day < edges.length - 1; day++)
                    for (var i = 0; i < (day * 5 + 3) % 11; i++)
                      (trackId: 1 + (i * i + day) % 7, at: edges[day]),
                ],
                library: {for (final track in tracks) track.id: track},
                hasEarlier: true,
              );
            }),
            playlistsProvider.overrideWith(
              (ref) => [
                Playlist(
                  id: 1,
                  name: 'Night drive',
                  createdAt: DateTime(2026),
                  trackCount: tracks.length,
                  artPath: covers[1],
                ),
                Playlist(
                  id: 2,
                  name: 'Sunday morning',
                  createdAt: DateTime(2026, 2),
                  trackCount: 24,
                  artPath: covers[2 % covers.length],
                ),
                Playlist(
                  id: 3,
                  name: 'To sort',
                  createdAt: DateTime(2026, 3),
                  trackCount: 0,
                ),
              ],
            ),
            trackGroupsProvider.overrideWith(
              (ref, group) => [
                for (final (index, name) in (switch (group) {
                  TrackGroup.album => const [
                    'Midnight Sessions',
                    'Tidewater',
                    'Paper Lanterns',
                    'Glasshouse',
                    'Low Season',
                    'A Rather Long Name for an Album',
                  ],
                  TrackGroup.artist => const [
                    'Aurora Vale',
                    'Harlan Fox',
                    'Marlowe',
                    'The Quiet Hours',
                  ],
                  TrackGroup.genre => const ['Ambient', 'Folk', 'Rock'],
                  TrackGroup.folder => const [
                    '/storage/emulated/0/Music/Albums',
                    '/storage/emulated/0/Download',
                  ],
                }).indexed)
                  TrackGroupSummary(
                    name: name,
                    trackCount: 9 + index,
                    artPath: covers[index % covers.length],
                    artist: tracks[index % tracks.length].artist,
                    addedAt: DateTime(2026, 3, 20 - index),
                    year: 2020 + index,
                  ),
              ],
            ),
            groupTracksProvider.overrideWith((ref, group) => tracks),
            playlistTracksProvider.overrideWith((ref, id) => tracks),
            searchResultsProvider.overrideWith(
              (ref, query) => [
                for (final track in tracks)
                  if (track.title.toLowerCase().contains(query.toLowerCase()))
                    track,
              ],
            ),
            allTracksProvider.overrideWith((ref) => tracks),
            recentlyAddedProvider.overrideWith((ref) => tracks),
            recentlyPlayedProvider.overrideWith((ref) => tracks),
            mostPlayedProvider.overrideWith((ref) => tracks),
            playedLatelyProvider.overrideWith((ref) => tracks),
            homeQuickPicksProvider.overrideWith(
              (ref) => [
                ...tracks,
                track(8, 'Copper Wire', 'Aurora Vale', 'flac', 0),
                track(9, 'Second Sunrise', 'Marlowe', 'flac', 0),
              ],
            ),
            libraryMixesProvider.overrideWith(
              (ref) => [
                for (final (kind, label) in const [
                  (LibraryMixKind.favorites, ''),
                  (LibraryMixKind.artistRadio, 'Aurora Vale'),
                  (LibraryMixKind.genre, 'Rock'),
                  (LibraryMixKind.discover, ''),
                ])
                  (
                    mix: LibraryMix(
                      kind: kind,
                      key: label.toLowerCase(),
                      label: label,
                      artists: const [
                        'Aurora Vale',
                        'The Quiet Hours',
                        'Marlowe',
                      ],
                      songIds: [for (final track in tracks) '${track.id}'],
                    ),
                    tracks: tracks,
                  ),
              ],
            ),
            topGroupsProvider.overrideWith((ref, group) => const []),
            favoritesProvider.overrideWith(
              (ref) => [tracks[2], tracks[0], tracks[4], tracks[5]],
            ),
            homeDayAlbumsProvider.overrideWith(
              (ref) => [
                for (final (index, name) in const [
                  'Midnight Sessions',
                  'Tidewater',
                  'Paper Lanterns',
                  'Glasshouse',
                ].indexed)
                  TrackGroupSummary(
                    name: name,
                    trackCount: 9,
                    artPath: covers[index % covers.length],
                    artist: tracks[index].artist,
                  ),
              ],
            ),
            libraryStatsProvider.overrideWith(
              (ref) => const LibraryStats(
                trackCount: 319,
                albumCount: 96,
                artistCount: 142,
                totalDuration: Duration(hours: 21, minutes: 14),
                playCount: 1284,
                listenedDuration: Duration(hours: 86, minutes: 21),
              ),
            ),
            currentTrackProvider.overrideWith((ref) => playing),
            deviceDecodesAtmosProvider.overrideWith((ref) => atmos),
            lyricsProvider.overrideWith(
              (ref, key) => LoadedLyrics(
                parseLyrics(
                  '[00:05.00]The harbour sleeps beneath the rain\n'
                  '[00:20.00]And every window holds a flame\n'
                  '[00:40.00]I count the lights along the shore\n'
                  '[01:00.00]And wonder who they\'re burning for\n'
                  '[01:20.00]\n'
                  '[01:30.00]Northern lights, carry me home\n'
                  '[01:50.00]Over the water, over the stone\n',
                )!,
                LyricsOrigin.embedded,
              ),
            ),
            playbackStateProvider.overrideWith(
              (ref) =>
                  Stream.value(PlaybackState(playing: true, queueIndex: 0)),
            ),
            currentMediaItemProvider.overrideWith(
              (ref) => Stream.value(mediaItemFromTrack(playing)),
            ),
            playbackPositionProvider.overrideWith(
              (ref) => Stream.value(const Duration(seconds: 63)),
            ),
            lyricsPositionProvider.overrideWith(
              (ref) =>
                  lyricsPosition ?? Stream.value(const Duration(seconds: 63)),
            ),
            playbackErrorProvider.overrideWith((ref) => const Stream.empty()),
            systemVolumeProvider.overrideWith((ref) => Stream.value(0.6)),
            queueProvider.overrideWith(
              (ref) => Stream.value([
                mediaItemFromTrack(playing),
                for (final track in tracks)
                  if (track.id != playing.id) mediaItemFromTrack(track),
              ]),
            ),
            scanControllerProvider.overrideWith(_IdleScan.new),
            installedVersionProvider.overrideWith((ref) => installed),
            updateServiceProvider.overrideWith(
              (ref) => UpdateService(
                manifestUrl: '',
                installed: installed,
                preferences: preferences,
                isIos: false,
              ),
            ),
          ],
          child: RepaintBoundary(key: key, child: child),
        ),
      );
      // Let file images load and decode, which needs real time.
      for (var i = 0; i < 14; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 120)),
        );
        await tester.pump(const Duration(milliseconds: 300));
      }
      if (act != null) {
        await act();
        for (var i = 0; settleAfterAct && i < 4; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 40)),
          );
          await tester.pump(const Duration(milliseconds: 300));
        }
      }
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final bytes = await tester.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: 2);
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        return data!.buffer.asUint8List();
      });
      File('$_out/$name.png').writeAsBytesSync(bytes!);
    }

    Widget player() => MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildNocTheme(Brightness.dark, NocAccent.red),
      home: const Scaffold(body: NowPlayingScreen()),
    );

    await shoot('1_home', child: const NocTuneApp(), playing: tracks[0]);
    await shoot(
      '2_home_scrolled',
      child: const NocTuneApp(),
      playing: tracks[0],
      act: () => tester.dragFrom(const Offset(195, 560), const Offset(0, -470)),
    );
    // Scrolled to the end, with the bar folded away.
    await shoot(
      '2b_home_end',
      child: const NocTuneApp(),
      playing: tracks[0],
      act: () =>
          tester.dragFrom(const Offset(195, 560), const Offset(0, -2400)),
    );
    // The bar part-way through folding, to check the shape it takes.
    for (final (name, elapsed) in const [
      ('8_fold_early', 170),
      ('9_fold_late', 330),
    ]) {
      await shoot(
        name,
        child: const NocTuneApp(),
        playing: tracks[0],
        settleAfterAct: false,
        act: () async {
          await tester.dragFrom(const Offset(195, 560), const Offset(0, -470));
          await tester.pump();
          await tester.pump(Duration(milliseconds: elapsed));
        },
      );
    }
    // The bar with a finger held on a tab: the glass selector is up and the
    // flat pill has made way for it. Only a renderer with shader filters
    // draws the glass, so run with --enable-impeller to see it.
    TestGesture? finger;
    await shoot(
      '10_bar_pressed',
      child: const NocTuneApp(),
      playing: tracks[0],
      settleAfterAct: false,
      act: () async {
        finger = await tester.startGesture(
          tester.getCenter(find.byTooltip('Library').last),
        );
        await tester.pump();
        // The lens moves on a ticker, so it needs its frames one by one.
        for (var i = 0; i < 16; i++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
      },
    );
    await finger?.up();
    await tester.pump();
    for (final (name, link) in const [
      ('22_recommended', 'Recommended for You'),
      ('23_edit_home', 'Edit Home'),
    ]) {
      await shoot(
        name,
        child: const NocTuneApp(),
        playing: tracks[0],
        act: () async {
          await tester.dragFrom(const Offset(195, 560), const Offset(0, -2400));
          for (var i = 0; i < 4; i++) {
            await tester.pump(const Duration(milliseconds: 300));
          }
          await tester.tap(find.text(link).last);
          for (var i = 0; i < 40; i++) {
            await tester.pump(const Duration(milliseconds: 17));
          }
        },
      );
    }
    // The Material player, opened from the mini-player as on the phone.
    Future<void> playerFrames(int count) async {
      for (var i = 0; i < count; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 40)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> materialPlayer(
      String name, {
      Map<String, Object> prefs = const {},
      Track? song,
      bool atmos = false,
      double pull = 0,
      Future<void> Function()? act,
    }) async {
      if (!name.contains(const String.fromEnvironment('ONLY'))) return;
      for (final MapEntry(:key, :value) in prefs.entries) {
        keepOption(preferences, key, value);
      }
      await tester.pumpWidget(const SizedBox());
      TestGesture? finger;
      await shoot(
        name,
        child: const NocTuneApp(),
        playing: song ?? tracks[0],
        atmos: atmos,
        settleAfterAct: false,
        act: () async {
          final bar = find.byKey(miniPlayerSurfaceKey);
          if (pull > 0) {
            finger = await tester.startGesture(tester.getCenter(bar));
            for (var i = 0; i < 20; i++) {
              await finger!.moveBy(Offset(0, -pull / 20));
              await tester.pump(const Duration(milliseconds: 16));
            }
            return;
          }
          await tester.tap(bar);
          await playerFrames(14);
          await act?.call();
        },
      );
      await finger?.up();
      await tester.pump();
      for (final key in prefs.keys) {
        await preferences.remove(key);
      }
    }

    if (_material) {
      await materialPlayer('mp_card');
      await materialPlayer(
        'mp_full',
        prefs: const {'full_screen_cover': true, 'player_cover_whole': false},
        song: tracks[1],
      );
      await materialPlayer(
        'mp_moving',
        prefs: const {'player_moving_background': true, 'player_shows_volume': true},
        song: tracks[2],
      );
      await materialPlayer('mp_pull1', pull: 120);
      await materialPlayer('mp_pull2', pull: 330);
      await materialPlayer(
        'mp_lyrics',
        act: () async {
          await tester.tap(find.byTooltip('Show lyrics'));
          await playerFrames(12);
        },
      );
      await materialPlayer(
        'mp_lyrics_menu',
        act: () async {
          await tester.tap(find.byTooltip('Show lyrics'));
          await playerFrames(10);
          await tester.tap(find.byTooltip('Lyrics options'));
          await playerFrames(8);
        },
      );
      await materialPlayer(
        'mp_menu',
        act: () async {
          await tester.tap(find.byTooltip('More for this track'));
          await playerFrames(10);
        },
      );
      for (final (name, slim) in const [
        ('mp_reading', false),
        ('mp_reading_slim', true),
      ]) {
        await materialPlayer(
          name,
          prefs: {'compact_player': slim},
          act: () async {
            await tester.tap(find.byTooltip('Show lyrics'));
            await playerFrames(8);
            await tester.tap(find.byTooltip('Lyrics options'));
            await playerFrames(8);
            await tester.tap(find.text('Full screen'));
            await playerFrames(16);
          },
        );
      }
      await materialPlayer(
        'mp_sleep',
        act: () async {
          await tester.tap(find.byTooltip('More for this track'));
          await playerFrames(8);
          await tester.dragFrom(const Offset(195, 600), const Offset(0, -300));
          await playerFrames(4);
          await tester.tap(find.text('Sleep timer'));
          await playerFrames(14);
        },
      );
      await materialPlayer(
        'mp_queue_half',
        act: () async {
          final finger = await tester.startGesture(const Offset(195, 640));
          for (var i = 0; i < 16; i++) {
            await finger.moveBy(const Offset(0, -14));
            await tester.pump(const Duration(milliseconds: 16));
          }
        },
      );
      await materialPlayer(
        'mp_queue_open',
        act: () async {
          await tester.flingFrom(
            const Offset(195, 640),
            const Offset(0, -260),
            1500,
          );
          await playerFrames(20);
        },
      );
    }
    await shoot('3_player_lossless', child: player(), playing: tracks[0]);
    await shoot(
      '4_player_atmos',
      child: player(),
      playing: tracks[3],
      atmos: true,
    );
    await shoot(
      '5_player_lyrics',
      child: player(),
      playing: tracks[0],
      act: () => tester.tap(find.byTooltip('Show lyrics')),
    );
    await shoot(
      '24_audio_info',
      child: player(),
      playing: tracks[0],
      act: () => tester.tap(find.text('Hi-Res Lossless')),
    );
    for (final (name, down) in const [
      ('24b_audio_info_output', 1000.0),
      ('24c_audio_analysis', 1750.0),
      ('24d_hires_check', 9999.0),
    ]) {
      await shoot(
        name,
        child: player(),
        playing: tracks[0],
        act: () async {
          await tester.tap(find.text('Hi-Res Lossless'));
          for (var i = 0; i < 4; i++) {
            await tester.pump(const Duration(milliseconds: 300));
          }
          final position = tester
              .state<ScrollableState>(find.byType(Scrollable).last)
              .position;
          void go(double to) =>
              position.jumpTo(math.min(to, position.maxScrollExtent));
          go(down);
          await tester.pump();
          if (name.startsWith('24d')) {
            await tester.tap(find.text('Check'));
            await tester.pump();
            for (var i = 0; i < 4; i++) {
              await tester.pump(const Duration(milliseconds: 500));
            }
            go(position.maxScrollExtent - 420);
          }
        },
      );
    }
    await shoot(
      '5f_lyrics_menu',
      child: player(),
      playing: tracks[0],
      act: () async {
        await tester.tap(find.byTooltip('Show lyrics'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
        await tester.tap(find.byTooltip('Lyrics options'));
      },
    );
    // Left alone, the lyrics have the screen; here in a break.
    await shoot(
      '5g_lyrics_alone',
      child: player(),
      playing: tracks[0],
      lyricsPosition: Stream.value(const Duration(seconds: 86)),
      act: () async {
        await tester.tap(find.byTooltip('Show lyrics'));
        await tester.pump();
        await tester.pump(const Duration(seconds: 6));
      },
    );
    await shoot(
      '5b_player_queue',
      child: player(),
      playing: tracks[0],
      act: () async {
        await tester.tap(find.byTooltip('Queue'));
        // Its covers load, which needs real time.
        for (var i = 0; i < 8; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 120)),
          );
          await tester.pump(const Duration(milliseconds: 300));
        }
      },
    );
    await shoot(
      '5c_player_menu',
      child: player(),
      playing: tracks[0],
      act: () => tester.tap(find.byTooltip('More for this track')),
    );
    await shoot(
      '5d_mini_player_menu',
      child: const NocTuneApp(),
      playing: tracks[0],
      act: () => tester.longPress(find.byKey(miniPlayerSurfaceKey)),
    );
    TestGesture? pull;
    await shoot(
      '5e_player_pulled_up',
      child: const NocTuneApp(),
      playing: tracks[0],
      settleAfterAct: false,
      act: () async {
        pull = await tester.startGesture(
          tester.getCenter(find.byKey(miniPlayerSurfaceKey)),
        );
        for (var i = 0; i < 10; i++) {
          await pull!.moveBy(const Offset(0, -35));
          await tester.pump(const Duration(milliseconds: 16));
        }
      },
    );
    await pull?.up();
    await tester.pump();
    await shoot(
      '21_repo',
      child: const NocTuneApp(),
      playing: tracks[0],
      act: () => tester.tap(find.text('Repo').last, warnIfMissed: false),
    );
    // The lyrics a moment into a line change, to check that the lines
    // changing size are drawn right while they are scaled as pictures.
    final clock = StreamController<Duration>.broadcast();
    await shoot(
      '11_lyrics_changing',
      child: player(),
      playing: tracks[0],
      lyricsPosition: clock.stream,
      settleAfterAct: false,
      act: () async {
        await tester.tap(find.byTooltip('Show lyrics'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
        clock.add(const Duration(seconds: 41));
        await tester.pump();
        await tester.pump(const Duration(seconds: 2));
        clock.add(const Duration(seconds: 61));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 16));
        await tester.pump(const Duration(milliseconds: 150));
      },
    );
    await clock.close();
    await shoot(
      '6_settings',
      child: const NocTuneApp(),
      playing: tracks[0],
      act: () => tester.tap(find.byTooltip('Settings')),
    );
    // The Material look's places of Settings.
    Future<void> frames(int count, [int ms = 60]) async {
      for (var i = 0; i < count; i++) {
        await tester.pump(Duration(milliseconds: ms));
      }
    }

    Future<void> openPlaces({SettingsPlace? place, String? part}) async {
      // The navigator outlives a shot, with the pages the last one opened.
      while (rootNavigatorKey.currentState?.canPop() ?? false) {
        rootNavigatorKey.currentState!.pop();
        await frames(20);
      }
      await tester.tap(find.byTooltip('Settings'));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      await frames(40);
      if (place == null) return;
      final tile = find.byWidgetPredicate(
        (widget) => widget is PlaceTileBox && widget.place == place,
      );
      await tester.ensureVisible(tile);
      await frames(4);
      await tester.tap(tile, warnIfMissed: false);
      await frames(1, 16);
      if (part == null) return;
      await frames(40);
      if (part.isEmpty) return;
      await tester.tap(find.text(part).last, warnIfMissed: false);
      await frames(40);
    }

    if (_material) {
      for (final end in [false, true]) {
        await shoot(
          'sp_root${end ? '_end' : ''}',
          child: const NocTuneApp(),
          playing: tracks[0],
          settleAfterAct: false,
          act: () async {
            await openPlaces();
            if (!end) return;
            await tester.drag(
              find.byType(CustomScrollView).last,
              const Offset(0, -900),
            );
            await frames(20);
          },
        );
      }
      for (final ms in [60, 140, 260]) {
        await shoot(
          'sp_opening_$ms',
          child: const NocTuneApp(),
          playing: tracks[0],
          settleAfterAct: false,
          act: () async {
            await openPlaces(place: SettingsPlace.layout);
            await frames(ms ~/ 10, 10);
          },
        );
      }
      for (final place in SettingsPlace.values) {
        for (final part in place.parts) {
          for (final down in [false, true]) {
            await shoot(
              'sq_${place.name}_${part.name}${down ? '_down' : ''}',
              child: const NocTuneApp(),
              playing: tracks[0],
              settleAfterAct: false,
              act: () async {
                await openPlaces(
                  place: place,
                  part: part == place.parts.first ? '' : part.title,
                );
                if (!down) return;
                await tester.dragFrom(
                  const Offset(200, 700),
                  const Offset(0, -600),
                );
                await frames(20);
              },
            );
          }
        }
      }
      for (final (name, page) in <(String, Widget)>[
        ('logs', const LogsPage()),
        ('providers', const LyricsProvidersPage()),
        ('storage', const StoragePage()),
        ('equalizer', const EqualizerScreen()),
        ('statistics', const StatisticsPage()),
        ('profile', const ProfilePage()),
      ]) {
        for (final down in [false, true]) {
          await shoot(
            'pg_$name${down ? '_down' : ''}',
            child: const NocTuneApp(),
            playing: tracks[0],
            settleAfterAct: false,
            act: () async {
              await openPlaces();
              final context = tester.element(find.byTooltip('Search settings'));
              unawaited(openSettingsPage(context, page));
              await frames(20);
              if (!down) return;
              await tester.dragFrom(
                const Offset(200, 700),
                const Offset(0, -500),
              );
              await frames(20);
            },
          );
        }
      }
      for (final state in ['60', '160', '300', '', 'down', 'end', 'edit']) {
        await shoot(
          'mf_profile${state.isEmpty ? '' : '_$state'}',
          child: const NocTuneApp(),
          playing: tracks[0],
          repository: _YearOfPlays(tracks),
          overrides: [
            profileRhythmProvider.overrideWith(
              (ref) => ProfileRhythm.of([
                for (var i = 0; i < 90; i++)
                  AutoplayTastePlay(
                    song: '',
                    artist: '',
                    at: DateTime(2026, 1, 1, (i * i ~/ 7 + 15) % 24),
                    kind: i % 6 == 0
                        ? AutoplayFeedbackKind.skipped
                        : AutoplayFeedbackKind.listened,
                    reward: 1,
                  ),
              ]),
            ),
          ],
          settleAfterAct: false,
          act: () async {
            await openPlaces();
            await tester.tap(find.byType(SettingsProfileCard));
            await frames(1, 16);
            final ms = int.tryParse(state);
            if (ms != null) return frames(ms ~/ 10, 10);
            await frames(20);
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 300)),
            );
            await frames(40);
            if (state == 'edit') {
              await tester.tap(find.byTooltip('Edit profile').last);
              await frames(30);
            }
            for (
              var i = 0;
              i < (state == 'down' ? 1 : (state == 'end' ? 4 : 0));
              i++
            ) {
              await tester.dragFrom(
                const Offset(200, 700),
                const Offset(0, -480),
              );
              await frames(20);
            }
          },
        );
      }
      for (final state in ['', 'bar', 'year', 'month', 'down', 'end', 'none']) {
        await shoot(
          'mt_statistics${state.isEmpty ? '' : '_$state'}',
          child: const NocTuneApp(),
          playing: tracks[0],
          repository: state == 'none'
              ? _NeverPlayed(tracks)
              : _YearOfPlays(tracks),
          settleAfterAct: false,
          act: () async {
            await openPlaces();
            final context = tester.element(find.byTooltip('Search settings'));
            unawaited(openSettingsPage(context, const StatisticsPage()));
            await frames(20);
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 300)),
            );
            await frames(40);
            switch (state) {
              case 'bar':
                await tester.tapAt(const Offset(150, 480));
              case 'year' || 'month':
                await tester.tap(find.text('${DateTime.now().year}').first);
                await frames(40);
                if (state == 'month') {
                  await tester.tapAt(const Offset(150, 480));
                }
              case 'down':
                await tester.dragFrom(
                  const Offset(200, 700),
                  const Offset(0, -520),
                );
              case 'end':
                await tester.dragFrom(
                  const Offset(200, 700),
                  const Offset(0, -520),
                );
                await frames(20);
                await tester.dragFrom(
                  const Offset(200, 700),
                  const Offset(0, -600),
                );
            }
            await frames(40);
          },
        );
      }
      for (final words in ['', 'cover', 'zzz']) {
        await shoot(
          'sp_search_${words.isEmpty ? 'none' : words}',
          child: const NocTuneApp(),
          playing: tracks[0],
          settleAfterAct: false,
          act: () async {
            await openPlaces();
            await tester.tap(find.byTooltip('Search settings'));
            await frames(20);
            if (words.isNotEmpty) {
              await tester.enterText(find.byType(TextField).last, words);
            }
            await frames(40);
          },
        );
      }
    }
    AppLog.instance
      ..info('Library', 'Scan finished: 319 songs, 4 new')
      ..warning('Lyrics', 'No synced lyrics for Paper Lanterns')
      ..error('Playback', 'Paper Lanterns: the file could not be opened');
    // Every page of Settings, from its top and from its end.
    for (final page in const [
      'Appearance',
      'Playback',
      'Lyrics',
      'Local library',
      'Extensions',
      'App',
      'Notifications',
      'Storage & cache',
      'Backup & restore',
      'Logs',
      'About',
      'Listening statistics',
    ]) {
      for (final end in [false, true]) {
        await shoot(
          '7_${page.split(' ').first.toLowerCase()}${end ? '_end' : ''}',
          child: const NocTuneApp(),
          playing: tracks[0],
          act: () async {
            Future<void> open(String name) async {
              await tester.ensureVisible(find.text(name).last);
              await tester.pump(const Duration(milliseconds: 100));
              await tester.tap(find.text(name).last);
              await tester.pump();
              await tester.pump(const Duration(milliseconds: 600));
              await tester.pump(const Duration(milliseconds: 600));
            }

            await tester.tap(find.byTooltip('Settings'));
            await tester.pump(const Duration(milliseconds: 600));
            await tester.pump(const Duration(milliseconds: 600));
            if (page == 'Listening statistics') await open('Playback');
            await open(page);
            if (end) {
              await tester.drag(
                find.byType(Scrollable).last,
                const Offset(0, -2400),
              );
            }
          },
        );
      }
    }
    await shoot(
      '7_search',
      child: const NocTuneApp(),
      playing: tracks[0],
      act: () async {
        await tester.tap(find.byTooltip('Settings'));
        await tester.pump(const Duration(milliseconds: 600));
        await tester.pump(const Duration(milliseconds: 600));
        await tester.enterText(find.byType(TextField).last, 'lyrics');
      },
    );
    // Search: before typing, looking at recent ones, with results from both
    // the library and an online source, and an album found there.
    Future<void> openSearch() async {
      await tester.tap(find.text('Search').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 600));
    }

    Future<void> typeSearch(String words) async {
      await openSearch();
      await tester.enterText(find.byType(TextField).last, words);
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 300));
      }
    }

    for (final (name, act) in <(String, Future<void> Function())>[
      ('feed', openSearch),
      (
        'recents',
        () async {
          await openSearch();
          await tester.tap(find.byType(TextField).last);
        },
      ),
      ('results', () => typeSearch('aurora')),
      ('none', () => typeSearch('zzzz')),
      ('loading', () => typeSearch('wait')),
      ('failed', () => typeSearch('fail')),
      ('online_only', () => typeSearch('vale')),
      (
        'source_menu',
        () async {
          await openSearch();
          await tester.tap(
            find.byKey(const ValueKey('search-provider-dropdown')),
          );
        },
      ),
      (
        'song_menu',
        () async {
          await typeSearch('vale');
          await tester.tap(find.byKey(const ValueKey('search-category-songs')));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 600));
          await tester.longPress(find.text('Winter Harbour').hitTestable());
        },
      ),
      (
        'sort',
        () async {
          await typeSearch('vale');
          await tester.tap(find.text('Sort'));
        },
      ),
      (
        'album',
        () async {
          await typeSearch('vale');
          await tester.tap(find.text('Harbour Songs').first);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 600));
        },
      ),
      (
        'artist',
        () async {
          await typeSearch('vale');
          await tester.tap(
            find.byKey(const ValueKey('search-category-artists')),
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 600));
          await tester.tap(find.text('Aurora Vale').hitTestable().at(1));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 600));
        },
      ),
      ('b4_link', () => typeSearch('https://catalogue.example/p/1')),
      ('b4_playlists', () => typeSearch('n')),
    ]) {
      await shoot(
        'search_$name',
        child: const NocTuneApp(),
        playing: tracks[0],
        channel: _Searching(covers),
        act: act,
      );
    }
    // The cards of Top Picks and the pages behind them, under a status bar.
    final host = (await tester.runAsync(() async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        final file = covers[int.parse(request.uri.pathSegments.last)];
        request.response.add(File(file).readAsBytesSync());
        await request.response.close();
      });
      return server;
    }))!;
    debugNetworkImageHttpClientProvider = () =>
        HttpOverrides.runWithHttpOverrides(HttpClient.new, _RealHttp())
          ..idleTimeout = Duration.zero;
    Future<void> openPick(String label, {double scroll = 0}) async {
      final card = find.bySemanticsLabel(RegExp(label));
      if (_material) {
        await tester.tap(find.text('Aurora Vale').first);
        return;
      }
      while (card.evaluate().isEmpty || tester.getTopLeft(card).dx > 200) {
        await tester.drag(find.byType(TopPicksShelf), const Offset(-130, 0));
        await tester.pump(const Duration(milliseconds: 600));
      }
      await tester.tap(card);
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 200));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 40)),
        );
      }
      for (var left = scroll; left > 0; left -= 400) {
        await tester.dragFrom(
          const Offset(195, 600),
          Offset(0, -math.min(left, 400.0)),
        );
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 200));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 60)),
          );
        }
      }
    }

    for (final (name, act) in <(String, Future<void> Function())>[
      ('home', () async {}),
      (
        'home_more',
        () async {
          await tester.drag(
            find.byType(_material ? HomeStage : TopPicksShelf),
            const Offset(-520, 0),
          );
        },
      ),
      ('mix', () => openPick('^Favorites Mix')),
      ('mix_scrolled', () => openPick('^Favorites Mix', scroll: 460)),
      ('album', () => openPick('^Album Midnight')),
      ('album_end', () => openPick('^Album Midnight', scroll: 480)),
      ('album_foot', () => openPick('^Album Midnight', scroll: 2400)),
      ('playlist', () => openPick('^Playlist Rainy')),
      ('playlist_scrolled', () => openPick('^Playlist Rainy', scroll: 460)),
      ('online_album', () => openPick('^Album Neon')),
      (
        'all',
        () async {
          await tester.tap(find.text('Top Picks for You'));
        },
      ),
    ]) {
      tester.view.padding = const FakeViewPadding(top: 96, bottom: 48);
      await shoot(
        'picks_$name',
        child: const NocTuneApp(),
        playing: tracks[0],
        channel: _Fed([
          for (var i = 0; i < covers.length; i++)
            'http://127.0.0.1:${host.port}/$i',
        ]),
        overrides: [
          tracksByIdsProvider.overrideWith(
            (ref, ids) => [
              for (final (index, track) in tracks.indexed)
                Track(
                  id: track.id,
                  uri: track.uri,
                  fileName: track.fileName,
                  folder: track.folder,
                  title: track.title,
                  artist: track.artist,
                  album: 'Album ${index % 4}',
                  duration: track.duration,
                  artPath: covers[index % 4 % covers.length],
                  dateAdded: track.dateAdded,
                  dateModified: track.dateModified,
                ),
            ],
          ),
        ],
        act: act,
      );
    }
    tester.view.padding = FakeViewPadding.zero;
    debugNetworkImageHttpClientProvider = null;
    await tester.runAsync(() => host.close(force: true));
    // Glass held, and glass on a page that is moving, under a status bar: it
    // must show what is behind it, where it is.
    for (final moment in const ['held', 'end', 'pushed', 'dragged']) {
      TestGesture? finger;
      tester.view.padding = const FakeViewPadding(top: 96, bottom: 48);
      await shoot(
        '7g_glass_$moment',
        child: const NocTuneApp(),
        playing: tracks[0],
        settleAfterAct: false,
        act: () async {
          Future<void> frames(int count) async {
            for (var i = 0; i < count; i++) {
              await tester.pump(const Duration(milliseconds: 16));
            }
          }

          await tester.tap(find.byTooltip('Settings'));
          await frames(60);
          if (moment == 'dragged') {
            finger = await tester.startGesture(const Offset(195, 300));
            for (var i = 0; i < 8; i++) {
              await finger!.moveBy(const Offset(0, 20));
              await frames(1);
            }
            return;
          }
          await tester.tap(find.text('Playback').last);
          await frames(moment == 'pushed' ? 8 : 60);
          if (moment == 'held') {
            finger = await tester.startGesture(
              tester.getCenter(find.text('System').last),
            );
            await frames(20);
            await finger!.moveBy(const Offset(50, 0));
            await frames(20);
          }
          if (moment == 'end') {
            finger = await tester.startGesture(const Offset(40, 300));
            for (var i = 0; i < 10; i++) {
              await finger!.moveBy(const Offset(0, -120));
              await frames(1);
            }
          }
        },
      );
      await finger?.up();
      tester.view.resetPadding();
    }
    Future<void> settleCovers() async {
      for (var i = 0; i < 8; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 120)),
        );
        await tester.pump(const Duration(milliseconds: 300));
      }
      // Covers on their way take only so much of a long frame.
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
    }

    Finder inLibrary(String text) => find
        .descendant(
          of: find.byKey(const ValueKey('tab-library')),
          matching: find.text(text),
        )
        .last;

    // The library and its pages, each reached the way it is on the phone.
    Future<void> library(
      String name, [
      List<Object> steps = const [],
      double drag = 0,
      String destination = 'Library',
      ExtensionChannel channel = const _Online(),
    ]) async {
      // The shell's keys would carry the last shot's pages over.
      if (name.contains(const String.fromEnvironment('ONLY'))) {
        await tester.pumpWidget(const SizedBox());
      }
      await shoot(
      name,
      child: const NocTuneApp(),
      playing: tracks[0],
      channel: channel,
      act: () async {
        // The Material bar names only the open tab.
        final tab = find.byTooltip(destination);
        await tester.tap(
          tab.evaluate().isEmpty ? find.text(destination).last : tab.last,
          warnIfMissed: false,
        );
        await tester.pump(const Duration(milliseconds: 600));
        // The page's entrance leaves out its first frame, however long.
        for (var i = 0; i < 12; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        for (final step in steps) {
          switch (step) {
            case ('wait', final int seconds):
              for (var i = 0; i < seconds * 30; i++) {
                await tester.pump(const Duration(milliseconds: 34));
              }
            case 'keys':
              FocusManager.instance.primaryFocus?.unfocus();
              for (var i = 0; i < 6; i++) {
                await settleCovers();
                await tester.pump(const Duration(milliseconds: 200));
              }
            case ('to', final String text):
              await settleCovers();
              await tester.pump(const Duration(milliseconds: 600));
              await tester.dragUntilVisible(
                find.text(text),
                find.byType(CustomScrollView).last,
                const Offset(0, -200),
              );
              await tester.drag(
                find.byType(CustomScrollView).last,
                const Offset(0, 250),
              );
            case ('open', final String text):
              await settleCovers();
              await tester.pump(const Duration(milliseconds: 600));
              await tester.tap(find.text(text).last);
              await settleCovers();
            case ('at', final double y):
              await settleCovers();
              await tester.pump(const Duration(seconds: 1));
              await tester.tapAt(Offset(80, y));
              await settleCovers();
            case ('top', final String text):
              await settleCovers();
              await tester.tap(find.text(text).first);
              await settleCovers();
            case ('type', final String text):
              await tester.enterText(find.byType(TextField).last, text);
            case ('tip', final String tip):
              await tester.tap(find.byTooltip(tip).last);
            case ('first', final String tip):
              await tester.tap(find.byTooltip(tip).first);
            case ('pill', final String text):
              final pill = find.text(text);
              if (tester.getCenter(pill).dx > 360) {
                await tester.drag(
                  find.byKey(const ValueKey('library-page-pills')),
                  const Offset(-300, 0),
                );
              }
              await tester.pump(const Duration(milliseconds: 600));
              await tester.tap(find.text(text));
            case ('hold', final String text):
              await tester.longPress(inLibrary(text));
            case ('row', final String text):
              await tester.tap(inLibrary(text));
            case final String text:
              await tester.tap(find.text(text).last, warnIfMissed: false);
          }
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 600));
          await tester.pump(const Duration(milliseconds: 600));
        }
        if (drag != 0) {
          await settleCovers();
          await tester.dragFrom(const Offset(195, 600), Offset(0, -drag));
        }
        await settleCovers();
      },
    );
    }

    // The Material Library's pages, picked by their pills.
    if (const String.fromEnvironment('LOOK') == 'material') {
      await library('ml_songs');
      await library('ml_songs_down', const [], 200);
      await library('ml_songs_list', const [('tip', 'Show as list')]);
      await library('ml_songs_list_down', const [('tip', 'Show as list')], 420);
      await library('ml_songs_select', const [
        ('hold', 'Low Tide'),
        'Select',
      ]);
      await library('ml_sort', const ['Title A–Z']);
      await library('ml_menu', const [('tip', 'Add music')]);
      await library('ml_sections', const [
        ('tip', 'Add music'),
        'Edit sections',
      ]);
      await library('ml_search', const [
        ('first', 'Search'),
        ('type', 'l'),
      ]);
      for (final page in ['Albums', 'Artists', 'Genres', 'Playlists', 'Folders']) {
        await library('ml_${page.toLowerCase()}', [('pill', page)]);
      }
    }

    // The Material pages of an album, an artist, a playlist and others.
    if (const String.fromEnvironment('LOOK') == 'material') {
      const album = [('pill', 'Albums'), ('open', 'Midnight Sessions')];
      const artist = [('pill', 'Artists'), ('at', 300.0)];
      const playlist = [('pill', 'Playlists'), ('open', 'Night drive')];
      for (final (name, steps, drag) in <(String, List<Object>, double)>[
        ('mc_album', album, 0),
        ('mc_album_mid', album, 150),
        ('mc_album_down', album, 420),
        ('mc_album_end', album, 1400),
        ('mc_album_menu', [...album, ('tip', 'Options')], 0),
        ('mc_album_find', [...album, ('tip', 'Options'), 'Find a song', ('type', 'l')], 0),
        ('mc_artist', artist, 0),
        ('mc_artist_down', artist, 420),
        ('mc_playlist', playlist, 0),
        ('mc_playlist_mid', playlist, 200),
        ('mc_playlist_down', playlist, 420),
        ('mc_genre', const [('pill', 'Genres'), ('open', 'Ambient')], 0),
        ('mc_select', [...album, ('tip', 'Options'), 'Select songs'], 0),
      ]) {
        await library(name, steps, drag);
      }
      // A song's own page.
      const song = [('hold', 'Northern Lights'), 'Details'];
      const gone = [('hold', 'Low Tide'), 'Details'];
      for (final (name, steps, drag) in <(String, List<Object>, double)>[
        ('md_song', song, 0),
        ('md_song_mid', song, 330),
        ('md_song_down', song, 760),
        ('md_song_end', song, 2400),
        ('md_song_menu', [...song, ('tip', 'Options')], 0),
        ('md_song_far', song, 1300),
        ('md_song_words', [...song, ('to', 'Lyrics'), 'Lights are dancing over snow'], 0),
        ('md_song_check', [...song, 'Check'], 0),
        ('md_song_numbers', [...song, ('to', 'All numbers'), 'All numbers'], 200),
        ('md_gone', gone, 0),
        ('md_gone_down', gone, 600),
      ]) {
        await library(name, steps, drag);
      }
    }

    if (const String.fromEnvironment('LOOK') == 'material') {
      for (final (name, title, drag) in const [
        ('mo_album', ('top', 'Harbour Songs'), 0.0),
        ('mo_album_down', ('top', 'Harbour Songs'), 420.0),
        ('mo_artist', ('at', 480.0), 0.0),
        ('mo_artist_down', ('at', 480.0), 420.0),
      ]) {
        await library(
          name,
          [const ('type', 'harbour'), const ('type', 'harbour'), title],
          drag,
          'Search',
          _Searching(covers),
        );
      }
    }

    // The Material Extensions tab, one page of it at a time.
    if (const String.fromEnvironment('LOOK') == 'material') {
      for (final (name, steps, drag) in <(String, List<Object>, double)>[
        ('mr_page', const [], 0),
        ('mr_down', const [], 420),
        ('mr_lyrics', const ['Lyrics'], 0),
        ('mr_search', const [('tip', 'Search extensions...'), ('type', 'ly')], 0),
        ('mr_none', const [('tip', 'Search extensions...'), ('type', 'zzz')], 0),
        ('mr_repos', const [('tip', 'Repositories')], 0),
        ('mr_extension', const ['Deezer'], 0),
        ('mr_extension_down', const ['Deezer'], 500),
        ('mr_offer', const [('tip', 'Search extensions...'), ('type', 'melon'), 'Melon Music'], 0),
        ('mr_broken', const ['Gamma'], 0),
      ]) {
        await library(
          name,
          steps,
          drag,
          'Repo',
          const _Shelf(),
        );
      }
    }

    // The Material Search tab, with a front page and without.
    if (const String.fromEnvironment('LOOK') == 'material') {
      for (final (name, steps, drag) in <(String, List<Object>, double)>[
        ('ms_page', const [], 0),
        ('ms_down1', const [], 560),
        ('ms_down2', const [], 1150),
        ('ms_down3', const [], 1750),
        ('ms_down4', const [], 2400),
        ('ms_recent', const [('type', '')], 0),
        ('ms_found', const [('type', 'li')], 0),
        ('ms_found_down', const [('type', 'li')], 420),
        ('ms_none', const [('type', 'zzzz')], 0),
        ('ms_source', const [('tip', 'Home feed provider')], 0),
        ('ms_whole', const [('to', 'Quick picks'), ('tip', 'Show all: Quick picks')], 0),
        ('ms_whole_3s', const [('to', 'Quick picks'), ('tip', 'Show all: Quick picks'), ('wait', 3)], 0),
        ('ms_whole_6s', const [('to', 'Quick picks'), ('tip', 'Show all: Quick picks'), ('wait', 6)], 0),
        ('ms_whole_down', const [('to', 'Quick picks'), ('tip', 'Show all: Quick picks')], 420),
        ('ms_whole_artists', const [('to', 'Hot artists'), ('tip', 'Show all: Hot artists')], 0),
        ('ms_whole_chart', const [('to', 'Top songs'), ('tip', 'Show all: Top songs')], 0),
        ('ms_mood', const [('to', 'Workout'), 'Workout'], 0),
        ('ms_mood_down', const [('to', 'Workout'), 'Workout'], 500),
      ]) {
        await library(name, steps, drag, 'Search', PreviewFeedChannel(covers));
      }
      for (final (name, steps, drag) in <(String, List<Object>, double)>[
        ('mv_page', const [], 0),
        ('mv_recent', const [('type', '')], 0),
        ('mv_typing', const [('type', 'harbour')], 0),
        ('mv_found', const [('type', 'harbour'), 'keys'], 0),
        ('mv_second', const [('type', 'harbour'), 'keys', ('at', 560.0)], 0),
        ('mv_down', const [('type', 'harbour'), 'keys'], 420),
        ('mv_none', const [('type', 'zzzz'), 'keys'], 0),
      ]) {
        await library(name, steps, drag, 'Search', name == 'mv_page' ? PreviewFeedChannel(covers) : _Searching(covers));
      }
      await library('ms_own', const [], 0, 'Search');
      await library('ms_own_down', const [], 500, 'Search');
    }

    await library('17_library');
    await library('17_library_scrolled', const [], 420);
    await library('17_library_edit', const [('tip', 'Edit sections')]);
    await library('18_library_search', const [
      ('tip', 'Search the library'),
      ('type', 'li'),
    ]);
    await library('30_songs', const ['Songs']);
    await library('30_songs_scrolled', const ['Songs'], 260);
    await library('30_songs_grid', const ['Songs', ('tip', 'Show as grid')]);
    // The grid is kept, so the next ones go back to rows first.
    await library('30_songs_menu', const [
      'Songs',
      ('tip', 'Show as list'),
      ('hold', 'Northern Lights'),
    ]);
    await library('30_songs_sort', const ['Songs', 'Title A–Z']);
    await library('30_songs_filter', const ['Songs', ('tip', 'Filter')]);
    await library('30_songs_select', const [
      'Songs',
      ('tip', 'Select songs'),
      ('row', 'Northern Lights'),
    ]);
    await library('31_albums', const ['Albums']);
    await library('31_albums_menu', const ['Albums', ('hold', 'Tidewater')]);
    await library('32_album', const ['Albums', 'Midnight Sessions']);
    await library('32_album_scrolled', const [
      'Albums',
      'Midnight Sessions',
    ], 420);
    await library('33_artists', const ['Artists']);
    await library('33_artist', const ['Artists', ('row', 'Aurora Vale')]);
    await library('34_genres', const ['Genres']);
    await library('34_folders', const ['Folders']);
    await library('35_playlists', const ['Playlists']);
    await library('35_playlists_new', const [
      'Playlists',
      ('tip', 'New playlist'),
    ]);
    await library('12_playlist', const ['Playlists', 'Night drive']);
    await library('12_playlist_menu', const [
      'Playlists',
      'Night drive',
      ('tip', 'Playlist options'),
    ]);
    await library('12_playlist_add', const [
      'Playlists',
      'Night drive',
      ('tip', 'Playlist options'),
      'Add to playlist…',
    ]);
    await library('12_playlist_order', const [
      'Playlists',
      'Night drive',
      ('tip', 'Playlist options'),
      'Edit order',
    ]);
    await library('19_favourites', const ['Favourites']);
    await library('36_downloads', const ['Downloads']);
    await library('b2_song_menu', const ['Songs', ('hold', 'Northern Lights')]);
    await library('b2_file_import', const [
      'Playlists',
      ('tip', 'New playlist'),
    ]);
    await preferences.setString(
      Wishlist.key,
      jsonEncode([
        const WishedSong(title: 'Paper Boats', artist: 'Ines Moreau'),
        WishedSong(title: tracks[0].title, artist: tracks[0].displayArtist),
        const WishedSong(title: 'Glass Harbour', artist: 'The Long Winter'),
      ]),
    );
    await library('b2_wishlist', const ['Wishlist']);
    for (final (name, action) in const [
      ('b3_message', false),
      ('b3_message_action', true),
    ]) {
      await shoot(
        name,
        child: const NocTuneApp(),
        playing: tracks[0],
        act: () async {
          ScaffoldMessenger.of(tester.element(find.text('Library').last))
              .showSnackBar(
                SnackBar(
                  content: Text(
                    action
                        ? 'Glass Harbour is no longer in your Library'
                        : 'Added to Evening drive',
                  ),
                  action: action
                      ? SnackBarAction(label: 'Unpin', onPressed: () {})
                      : null,
                ),
              );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 600));
        },
      );
    }
    for (final (name, page) in const [
      ('b3_appearance', AppearancePage()),
      ('b3_backup', BackupPage()),
      ('b3_playback', PlaybackPage()),
      ('b3_app', AppPage()),
    ]) {
      await shoot(
        name,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildNocTheme(
            const String.fromEnvironment('THEME') == 'light'
                ? Brightness.light
                : Brightness.dark,
            NocAccent.red,
          ),
          home: page,
        ),
        playing: tracks[0],
        act: () async {
          final drag = switch (name) {
            'b3_appearance' => 900.0,
            'b3_backup' => 700.0,
            'b3_playback' => 900.0,
            _ => 0.0,
          };
          await tester.dragFrom(const Offset(195, 700), Offset(0, -drag));
          await tester.pump(const Duration(seconds: 2));
        },
      );
    }
    final recognized = RecognizedSong(
      key: '1',
      title: 'Winter Harbour (feat. Marlowe)',
      artist: 'Ellis Grey',
      album: 'Harbour Songs',
      release: '2024',
      genre: 'Folk',
      coverUrl: covers[1],
      webUrl: 'https://www.shazam.com/track/1',
      recognizedAt: DateTime(2026),
    );
    for (final (name, page, drag) in [
      ('b4_repositories', const ExtensionRepositoriesPage(), 0.0),
      ('b4_repo', const ExtensionRepoScreen(), 0.0),
      ('b4_extensions', const ExtensionsScreen(), 0.0),
      ('b4_detail', const ExtensionDetailPage(extensionId: 'alpha'), 560.0),
      (
        'b4_detail_end',
        const ExtensionDetailPage(extensionId: 'alpha'),
        1600.0,
      ),
      ('b4_identify_listening', const SongRecognitionPage(), 0.0),
      ('b4_identify_denied', const SongRecognitionPage(), 0.0),
      ('b4_identify_found', const SongRecognitionPage(), 0.0),
      ('b4_identify_idle', const SongRecognitionPage(), 0.0),
    ]) {
      final microphone = _PreviewMicrophone(allowed: !name.contains('denied'));
      await shoot(
        name,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildNocTheme(
            const String.fromEnvironment('THEME') == 'light'
                ? Brightness.light
                : Brightness.dark,
            NocAccent.red,
          ),
          home: page,
        ),
        playing: tracks[0],
        channel: _Searching(covers),
        overrides: [
          songMicrophoneProvider.overrideWithValue(microphone),
          songRecognizerProvider.overrideWithValue(
            (pcm) async => name.contains('found')
                ? SongFound(recognized)
                : const SongUnknown(),
          ),
          healthFetchProvider.overrideWithValue(
            (check) async => (
              code: check.label == 'Covers' ? 503 : 200,
              body: const <int>[],
            ),
          ),
          registryFetchProvider.overrideWithValue(
            (url) async => utf8.encode(
              '{"name":"Friends of the harbour","extensions":[{"id":"tide",'
              '"display_name":"Tide Tables","version":"1.0.0","category":'
              '"metadata","description":"Songs about the sea.",'
              '"download_url":"https://catalogue.example/tide.ext"}]}',
            ),
          ),
        ],
        act: () async {
          await tester.pump(const Duration(milliseconds: 600));
          final container = ProviderScope.containerOf(
            tester.element(find.byType(Scaffold).first),
          );
          if (name.contains('identify')) {
            container.read(recognizedSongsProvider.notifier).add(recognized);
          }
          if (name.contains('repo') &&
              container.read(extensionRepositoriesProvider).isEmpty) {
            unawaited(
              container
                  .read(extensionRepositoriesProvider.notifier)
                  .add('https://github.com/harbour/extensions'),
            );
          }
          if (name.contains('listening') || name.contains('found')) {
            final loud = Int16List.fromList([
              for (var i = 0; i < 6 * 16000; i++) (i % 40 - 20) * 500,
            ]);
            microphone.sound.add(Uint8List.sublistView(loud));
          }
          if (name.contains('idle')) await tester.tap(find.text('Cancel'));
          await tester.pump(const Duration(milliseconds: 600));
          await tester.pump(const Duration(milliseconds: 600));
          if (drag > 0) {
            await tester.dragFrom(const Offset(195, 700), Offset(0, -drag));
            await tester.pump(const Duration(seconds: 2));
          }
          await settleCovers();
        },
      );
    }
    await shoot(
      'b2_song_info',
      child: const NocTuneApp(),
      playing: tracks[0],
      act: () async {
        final context = tester.element(find.text('Library').last);
        unawaited(
          showSongInfoSheet(
            context,
            track: tracks[0],
            written: {
              TagField.title: tracks[0].title,
              TagField.artist: tracks[0].displayArtist,
              TagField.album: tracks[0].displayAlbum,
              TagField.trackNumber: '3',
              TagField.year: '2024',
            },
            files: _NoFiles(),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
        await settleCovers();
      },
    );
    // The player part-way through growing out of the mini-player, to check
    // the shape it takes and where the tabs are while it does.
    for (final (name, elapsed) in const [
      ('14_player_opening_60', 60),
      ('15_player_opening_150', 150),
      ('16_player_opening_240', 240),
    ]) {
      await shoot(
        name,
        child: const NocTuneApp(),
        playing: tracks[0],
        settleAfterAct: false,
        act: () async {
          await tester.tap(find.byKey(miniPlayerSurfaceKey));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 16));
          await tester.pump(Duration(milliseconds: elapsed - 16));
        },
      );
    }
    // The player on its way back into the mini-player after a swipe down: the
    // finger still on it, then let go.
    for (final (name, elapsed) in const [
      ('25_player_closing_held', -1),
      ('25_player_closing_040', 40),
      ('25_player_closing_100', 100),
      ('25_player_closing_160', 160),
      ('25_player_closing_240', 240),
      ('25_player_closing_340', 340),
    ]) {
      await shoot(
        name,
        child: const NocTuneApp(),
        playing: tracks[0],
        settleAfterAct: false,
        act: () async {
          await tester.tap(find.byKey(miniPlayerSurfaceKey));
          for (var i = 0; i < 8; i++) {
            await tester.pump(const Duration(milliseconds: 120));
          }
          await settleCovers();
          final finger = await tester.startGesture(const Offset(195, 300));
          for (var i = 1; i <= 12; i++) {
            await finger.moveBy(
              const Offset(0, 18),
              timeStamp: Duration(milliseconds: 16 * i),
            );
            await tester.pump(const Duration(milliseconds: 16));
          }
          if (elapsed < 0) return;
          await finger.up(timeStamp: const Duration(milliseconds: 200));
          await tester.pump();
          for (var t = 0; t < elapsed; t += 20) {
            await tester.pump(const Duration(milliseconds: 20));
          }
        },
      );
    }
    await shoot(
      '26_dialog',
      child: const NocTuneApp(),
      playing: tracks[0],
      act: () async {
        await tester.tap(find.text('Library').last, warnIfMissed: false);
        await tester.pump(const Duration(milliseconds: 600));
        await tester.tap(find.text('Playlists'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
        await tester.tap(find.byTooltip('New playlist'));
        await tester.pump(const Duration(milliseconds: 600));
        await tester.tap(find.text('Empty playlist'));
      },
    );
    for (final (name, opened) in const [
      ('repo', null),
      ('list', ''),
      ('list_end', ''),
      ('detail', 'Open Catalogue'),
      ('detail_end', 'Open Catalogue'),
      ('priority', 'Provider Priority'),
    ]) {
      await shoot(
        'ext_$name',
        child: const NocTuneApp(),
        playing: tracks[0],
        channel: const _Installed(),
        act: () async {
          Future<void> tap(Finder finder) async {
            await tester.ensureVisible(finder);
            await tester.pump(const Duration(milliseconds: 100));
            await tester.tap(finder);
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 600));
            await tester.pump(const Duration(milliseconds: 600));
          }

          if (opened == null) return tap(find.text('Repo'));
          await tap(find.byTooltip('Settings'));
          await tap(find.text('Extensions').last);
          if (opened.isNotEmpty) await tap(find.text(opened).last);
          if (name.endsWith('_end')) {
            await tester.drag(
              find.byType(Scrollable).last,
              const Offset(0, -2400),
            );
          }
        },
      );
    }
    // The prompt of a new version: as it comes, on its way, for a version too
    // old, and its list of changes.
    for (final step in ['offer', 'downloading', 'ready', 'required', 'notes']) {
      const text =
          '### Added\n- **Material look**: A second look, in the colours of '
          'your wallpaper.\n- **Rewind**: Your year in songs.\n- **Updates in '
          'the app**: New versions download and install from here.\n'
          '### Fixed\n- Covers load again after a lost connection.\n';
      final prompt = UpdatePrompt(
        installed: const AppVersion(2, 4, 1),
        required: step == 'required',
        release: ReleaseInfo(
          version: const AppVersion(2, 6, 0),
          url: Uri.parse('https://github.com/a/b'),
          text: text,
          apk: (url: Uri.parse('https://github.com/a'), size: 38 << 20, sha256: null),
          history: const [
            (version: AppVersion(2, 6, 0), text: text),
            (version: AppVersion(2, 5, 0), text: '- Search as covers'),
          ],
        ),
      );
      final name = 'newver_$step';
      if (!name.contains(const String.fromEnvironment('ONLY'))) continue;
      await tester.pumpWidget(const SizedBox());
      await shoot(
        name,
        child: const NocTuneApp(),
        playing: tracks[0],
        settleAfterAct: false,
        act: () async {
          Future<void> wait(int frames) async {
            for (var i = 0; i < frames; i++) {
              await tester.pump(const Duration(milliseconds: 50));
            }
          }

          final download = UpdateDownload.instance
            ..debugSet(prompt.release, UpdatePhase.failed);
          unawaited(
            showUpdateDialog(tester.element(find.byType(Scaffold).first), prompt),
          );
          await wait(4);
          download.debugSet(
            step == 'downloading' || step == 'ready' ? prompt.release : null,
            switch (step) {
              'downloading' => UpdatePhase.downloading,
              'ready' => UpdatePhase.ready,
              _ => UpdatePhase.offer,
            },
            received: 14 << 20,
            total: 38 << 20,
          );
          await wait(50);
          if (step == 'notes') {
            await tester.tap(find.textContaining('See all').last, warnIfMissed: false);
            await wait(40);
          }
        },
      );
      UpdateDownload.instance.debugSet(null, UpdatePhase.offer);
    }
    // The card in the library, then every page of the year's Rewind.
    // 12 shares the last page, 13 lists the Rewinds in the statistics.
    const material = String.fromEnvironment('LOOK') == 'material';
    for (var page = -1; page < (material ? 13 : 14); page++) {
      if ('rewind_'.contains(const String.fromEnvironment('ONLY'))) {
        await tester.pumpWidget(const SizedBox());
      }
      await shoot(
        'rewind_${page < 0 ? 'card' : page.toString().padLeft(2, '0')}',
        child: const NocTuneApp(),
        playing: tracks[0],
        repository: _YearOfPlays(tracks),
        settleAfterAct: false,
        act: () async {
          Future<void> wait(int milliseconds) async {
            for (var i = 0; i < milliseconds; i += 50) {
              await tester.pump(const Duration(milliseconds: 50));
              if (i % 500 == 0) {
                await tester.runAsync(
                  () => Future<void>.delayed(const Duration(milliseconds: 20)),
                );
              }
            }
          }

          if (page == 13) {
            await tester.tap(find.byTooltip('Settings'));
            await wait(1200);
            await tester.tap(find.text('Playback').last);
            await wait(1200);
            await tester.ensureVisible(find.text('Listening statistics'));
            await wait(200);
            await tester.tap(find.text('Listening statistics'));
            await wait(2500);
            return;
          }
          final tab = find.byTooltip('Library');
          await tester.tap(
            tab.evaluate().isEmpty ? find.text('Library').last : tab.last,
          );
          await wait(2500);
          // The Material Library has its songs a page further.
          if (find.byType(RewindCard).evaluate().isEmpty) {
            await tester.tap(find.text('Songs').first);
            await wait(2500);
          }
          if (page < 0) {
            await tester.drag(
              find.byType(CustomScrollView).last,
              const Offset(0, -260),
            );
            return wait(4000);
          }
          await tester.ensureVisible(find.byType(RewindCard));
          await wait(500);
          await tester.tap(find.byType(RewindCard));
          await wait(2500);
          for (var turn = 0; turn < page; turn++) {
            await tester.tapAt(const Offset(330, 500));
            await wait(1200);
          }
          await wait(2500);
          if (page == 12) await tester.tap(find.text('Share'));
          await wait(1200);
        },
      );
    }
    // What autoplay, levelling, the sleep timer, speed and smart playlists
    // show. They leave their settings on, so they come late.
    Future<void> press(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(finder);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 600));
    }

    for (final (name, steps) in <(String, List<Finder>)>[
      ('menu', [find.byTooltip('More for this track')]),
      (
        'sleep',
        [find.byTooltip('More for this track'), find.text('Sleep timer')],
      ),
      (
        'tempo',
        [
          find.byTooltip('More for this track'),
          find.text('Speed and pitch'),
          find.text('1.25x'),
          find.text('Remember for this song'),
        ],
      ),
      ('player', const []),
      ('queue', [find.byTooltip('Queue'), find.byTooltip('Autoplay off')]),
      (
        'queue_menu',
        [
          find.byTooltip('Queue'),
          find.byTooltip('AutoMix off'),
          find.byTooltip('Queue options'),
        ],
      ),
      ('gain', [find.byTooltip('More for this track'), find.text('Volume')]),
      ('share', [find.byTooltip('More for this track'), find.text('Share…')]),
      (
        'cover',
        [find.byTooltip('More for this track'), find.text('View cover')],
      ),
      (
        'lyrics_share',
        [
          find.byTooltip('Show lyrics'),
          find.byTooltip('Lyrics options'),
          find.text('Share lyrics…'),
        ],
      ),
      (
        'lyrics_share_style',
        [
          find.byTooltip('Show lyrics'),
          find.byTooltip('Lyrics options'),
          find.text('Share lyrics…'),
          find.text('Style'),
        ],
      ),
    ]) {
      await shoot(
        'fn_$name',
        child: player(),
        playing: tracks[0],
        act: () async {
          for (final step in steps) {
            await press(step);
          }
          // Covers load in real time.
          for (var i = 0; i < 4; i++) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 120)),
            );
            await tester.pump(const Duration(milliseconds: 300));
          }
        },
      );
    }
    await shoot(
      'fn_settings_mid',
      child: const NocTuneApp(),
      playing: tracks[0],
      act: () async {
        await press(find.byTooltip('Settings'));
        await press(find.text('Playback').last);
        await press(find.text('Song analysis'));
        await tester.ensureVisible(find.text('Lock queue'));
      },
    );
    for (final foot in [false, true]) {
      await shoot(
        'fn_settings${foot ? '_foot' : ''}',
        child: const NocTuneApp(),
        playing: tracks[0],
        act: () async {
          await press(find.byTooltip('Settings'));
          await press(find.text('Playback').last);
          if (!foot) {
            await press(find.text('Volume levelling'));
            await tester.ensureVisible(find.text('Decoder'));
          } else {
            await tester.ensureVisible(find.text('Wave seek bar'));
          }
        },
      );
    }
    const list = 'Playlists';
    await library('fn_smart_new', const [list, ('tip', 'New playlist')]);
    const editor = [list, ('tip', 'New playlist'), 'Smart playlist'];
    await library('fn_smart_rule', const [
      ...editor,
      'Add rule',
      'contains',
      ('type', 'o'),
    ]);
    await library('fn_smart_rules', const [
      ...editor,
      ('type', 'Long rock nights'),
      'Add rule',
      'Rock',
      'Done',
      'Add rule',
      'Last played',
      'not in the last',
      '90 days',
      'Done',
    ]);
    await library('fn_smart_made', const [
      ...editor,
      ('type', 'This year'),
      'Add rule',
      'Year',
      'after',
      ('type', '2020'),
      'Done',
      'Create',
    ]);
    await library('fn_smart_list', const [list]);

    // Last, because it leaves the equaliser switched on in the preferences.
    await shoot(
      '20_equaliser',
      child: const NocTuneApp(),
      playing: tracks[0],
      act: () async {
        await tester.tap(find.byTooltip('Settings'));
        await tester.pump(const Duration(milliseconds: 600));
        await tester.pump(const Duration(milliseconds: 600));
        await tester.tap(find.text('Playback'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
        await tester.pump(const Duration(milliseconds: 300));
        await tester.tap(find.text('Equaliser'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
        await tester.tap(find.byType(MornyeSwitch).last);
        await tester.pump(const Duration(milliseconds: 300));
        await tester.ensureVisible(find.text('Rock'));
        await tester.pump(const Duration(milliseconds: 300));
        await tester.tap(find.text('Rock'));
      },
    );
    tester.view.reset();
  });
}
