import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../app/app.dart';
import '../../app/providers.dart';
import '../../core/app_log.dart';
import '../../core/kept_options.dart';
import '../../core/tr.dart';
import '../../data/models/track.dart';
import '../library/scan/scan_controller.dart';
import '../library/song_match.dart';
import '../settings/settings_controller.dart';
import 'download_finisher.dart';
import 'download_history.dart';
import 'download_options.dart';
import 'extension_actions.dart';
import 'extension_channel.dart';
import 'extension_models.dart';
import 'extension_repositories.dart';
import 'verification_sheet.dart';

final extensionChannelProvider = Provider<ExtensionChannel>(
  (ref) => const ExtensionChannel(),
);

/// Interactive handler called when a signed-session provider asks the user to
/// verify before downloading. Returns true when verification completed.
typedef ExtensionVerificationHandler = Future<bool> Function(
  String extensionId,
  String providerName,
);

final extensionVerificationHandlerProvider =
    Provider<ExtensionVerificationHandler>((ref) {
      final channel = ref.watch(extensionChannelProvider);
      return (extensionId, providerName) async {
        final pending = await channel.pendingVerification(
          extensionId: extensionId.isEmpty ? null : extensionId,
        );
        final resolvedId = (pending['extensionId']?.trim().isNotEmpty == true)
            ? pending['extensionId']!.trim()
            : extensionId;
        final authUrl = pending['authUrl']?.trim() ?? '';
        if (resolvedId.isEmpty || authUrl.isEmpty) return false;
        return showExtensionVerification(
          rootNavigatorKey,
          extensionId: resolvedId,
          providerName: providerName,
          authUrl: authUrl,
          expectedState: pending['state'],
          channel: channel,
        );
      };
    });

@immutable
class ExtensionState {
  const ExtensionState({
    this.extensions = const [],
    this.loading = false,
    this.downloadingKeys = const {},
    this.downloadedPaths = const {},
    this.downloadQueue = const [],
  });

  final List<InstalledExtension> extensions;
  final bool loading;
  final Set<String> downloadingKeys;
  final Map<String, String> downloadedPaths;
  final List<ExtensionDownloadItem> downloadQueue;

  int get activeDownloadCount =>
      downloadQueue.where((item) => item.isActive).length;

  int get completedDownloadCount => downloadQueue
      .where((item) => item.status == ExtensionDownloadStatus.completed)
      .length;

  /// True when at least one enabled extension can search or download tracks.
  bool get hasActiveSearchOrDownload => extensions.any(
    (ext) =>
        ext.enabled &&
        (ext.hasMetadataProvider ||
            ext.hasCustomSearch ||
            ext.hasDownloadProvider ||
            ext.hasUrlHandler),
  );

  /// Enabled extensions that can be selected as a search source.
  List<InstalledExtension> get enabledSearchExtensions => [
    for (final ext in extensions)
      if (ext.enabled &&
          (ext.hasMetadataProvider ||
              ext.hasCustomSearch ||
              ext.hasDownloadProvider))
        ext,
  ];

  /// Enabled extensions that provide audio downloads.
  List<InstalledExtension> get enabledDownloadExtensions => [
    for (final ext in extensions)
      if (ext.enabled && ext.hasDownloadProvider) ext,
  ];

  /// True when at least one enabled extension provides downloads.
  bool get hasActiveDownloader =>
      extensions.any((ext) => ext.enabled && ext.hasDownloadProvider);

  /// True when at least one enabled extension provides lyrics.
  bool get hasActiveLyrics =>
      extensions.any((ext) => ext.enabled && ext.hasLyricsProvider);

  String get summary {
    if (extensions.isEmpty) {
      return tr(
        'Load .spotiflac-ext, .sflx or .mornye-ext files on this device',
      );
    }
    final active = extensions.where((ext) => ext.enabled).length;
    if (active == 0) {
      return tr('{extensions} installed · all off', {
        'extensions': extensions.length,
      });
    }
    return tr('{active} active of {extensions} installed', {
      'active': active,
      'extensions': extensions.length,
    });
  }

  ExtensionState copyWith({
    List<InstalledExtension>? extensions,
    bool? loading,
    Set<String>? downloadingKeys,
    Map<String, String>? downloadedPaths,
    List<ExtensionDownloadItem>? downloadQueue,
  }) {
    return ExtensionState(
      extensions: extensions ?? this.extensions,
      loading: loading ?? this.loading,
      downloadingKeys: downloadingKeys ?? this.downloadingKeys,
      downloadedPaths: downloadedPaths ?? this.downloadedPaths,
      downloadQueue: downloadQueue ?? this.downloadQueue,
    );
  }
}

const kPreinstalledMornyeExtensions = <InstalledExtension>[
  InstalledExtension(
    id: 'deezer',
    name: 'deezer',
    displayName: 'Deezer',
    version: '1.3.12',
    description: 'Deezer metadata and lossless Hi-Res downloads, with audio quality measured from each downloaded file and complete release metadata.',
    hasMetadataProvider: true,
    hasDownloadProvider: true,
    hasCustomSearch: true,
    hasUrlHandler: true,
    qualityOptions: [
      ExtensionQualityOption(
        id: 'flac',
        label: 'FLAC / Hi-Res',
        description: 'Best available lossless audio, up to 24-bit/192 kHz on supported tracks.',
      ),
    ],
  ),
  InstalledExtension(
    id: 'tidal-web',
    name: 'tidal-web',
    displayName: 'Tidal',
    version: '1.2.17',
    description: 'TIDAL metadata, search, and lossless/Hi-Res download provider for Mornye using TIDAL Web.',
    hasMetadataProvider: true,
    hasDownloadProvider: true,
    hasCustomSearch: true,
    hasUrlHandler: true,
    qualityOptions: [
      ExtensionQualityOption(
        id: 'DOLBY_ATMOS',
        label: 'Dolby Atmos',
        description: 'Require Dolby Atmos when supported; otherwise fall back to best FLAC tier',
      ),
      ExtensionQualityOption(
        id: 'HI_RES_LOSSLESS',
        label: 'HiRes FLAC',
        description:
            'Prefer 24-bit Hi-Res FLAC; fall back to 16-bit Lossless FLAC',
      ),
      ExtensionQualityOption(
        id: 'LOSSLESS',
        label: 'Lossless',
        description: 'Require TIDAL 16-bit / 44.1 kHz lossless FLAC',
      ),
      ExtensionQualityOption(
        id: 'HIGH',
        label: 'High',
        description: 'TIDAL High AAC 320 kbps',
      ),
      ExtensionQualityOption(
        id: 'LOW',
        label: 'Low',
        description: 'TIDAL Low AAC 96 kbps',
      ),
    ],
  ),
  InstalledExtension(
    id: 'qobuz-web',
    name: 'qobuz-web',
    displayName: 'Qobuz',
    version: '1.2.27',
    description: 'Qobuz metadata and 24-Bit Hi-Res / Lossless FLAC download provider with complete release metadata and original artwork.',
    hasMetadataProvider: true,
    hasDownloadProvider: true,
    hasCustomSearch: true,
    hasUrlHandler: true,
    qualityOptions: [
      ExtensionQualityOption(
        id: 'HI_RES_LOSSLESS',
        label: '24-Bit Max',
        description: 'Attempt the highest Qobuz 24-bit / 192 kHz quality first',
      ),
      ExtensionQualityOption(
        id: 'HI_RES',
        label: '24-Bit',
        description: 'Prefer 24-bit / 96 kHz Qobuz quality',
      ),
      ExtensionQualityOption(
        id: 'LOSSLESS',
        label: 'Lossless',
        description: 'Standard Qobuz 16-bit / 44.1 kHz lossless FLAC',
      ),
    ],
  ),
  InstalledExtension(
    id: 'jiosaavn',
    name: 'jiosaavn',
    displayName: 'JioSaavn',
    version: '1.0.10',
    description: 'Search and download JioSaavn AAC tracks, browse albums, playlists, artists, and the home feed.',
    hasMetadataProvider: true,
    hasDownloadProvider: true,
    hasCustomSearch: true,
    hasUrlHandler: true,
    qualityOptions: [
      ExtensionQualityOption(
        id: 'AAC_320',
        label: 'AAC 320 kbps',
        description: 'Highest quality JioSaavn offers',
      ),
      ExtensionQualityOption(
        id: 'AAC_160',
        label: 'AAC 160 kbps',
        description: 'Good quality, smaller files',
      ),
      ExtensionQualityOption(
        id: 'AAC_96',
        label: 'AAC 96 kbps',
        description: 'Data saver',
      ),
      ExtensionQualityOption(
        id: 'AAC_48',
        label: 'AAC 48 kbps',
        description: 'Low quality',
      ),
      ExtensionQualityOption(
        id: 'AAC_12',
        label: 'AAC 12 kbps',
        description: 'Lowest bitrate',
      ),
    ],
  ),
  InstalledExtension(
    id: 'ytmusic-spotiflac',
    name: 'ytmusic-spotiflac',
    displayName: 'YouTube Music',
    version: '2.4.8',
    description: 'YouTube Music metadata and download provider with native album, artist, explicit, release, and song-credit metadata.',
    hasMetadataProvider: true,
    hasDownloadProvider: true,
    hasCustomSearch: true,
    hasUrlHandler: true,
    qualityOptions: [
      ExtensionQualityOption(
        id: 'best',
        label: 'Best Audio',
        description: 'Opus/M4A audio direct from YouTube Music',
      ),
    ],
  ),
  InstalledExtension(
    id: 'soundcloud',
    name: 'soundcloud',
    displayName: 'SoundCloud',
    version: '1.0.15',
    description: 'SoundCloud metadata and download provider. Search tracks, albums, playlists, artists. Downloads via direct SoundCloud streams.',
    hasMetadataProvider: true,
    hasDownloadProvider: true,
    hasCustomSearch: true,
    hasUrlHandler: true,
    qualityOptions: [
      ExtensionQualityOption(
        id: 'aac_160',
        label: 'AAC up to 160kbps',
        description:
            'Current SoundCloud quality, saved as M4A without re-encoding',
      ),
    ],
  ),
  InstalledExtension(
    id: 'amazon',
    name: 'amazon',
    displayName: 'Amazon Music',
    version: '2.3.19',
    description: 'Amazon Music metadata & download provider for Mornye. Downloads lossless FLAC and Dolby Atmos audio.',
    hasMetadataProvider: true,
    hasDownloadProvider: true,
    hasCustomSearch: true,
    hasUrlHandler: true,
    qualityOptions: [
      ExtensionQualityOption(
        id: 'best',
        label: 'FLAC Best Available',
        description: 'Best available quality (up to 24-bit/192kHz)',
      ),
      ExtensionQualityOption(
        id: 'opus',
        label: 'Opus 320kbps',
        description: 'High quality Opus audio at 320kbps',
      ),
      ExtensionQualityOption(
        id: 'eac3',
        label: 'Dolby Digital Plus',
        description: 'Dolby Digital Plus surround sound (E-AC-3)',
      ),
      ExtensionQualityOption(
        id: 'ac4',
        label: 'Dolby Atmos (AC-4)',
        description: 'Dolby Atmos immersive audio (AC-4)',
      ),
    ],
  ),
  InstalledExtension(
    id: 'beatport',
    name: 'beatport',
    displayName: 'Beatport',
    version: '1.0.2',
    description: 'Beatport track, artist and release search, artist discographies, and original FLAC or AAC 256 kbps downloads.',
    hasMetadataProvider: true,
    hasDownloadProvider: true,
    hasCustomSearch: true,
    hasUrlHandler: true,
    qualityOptions: [
      ExtensionQualityOption(
        id: 'LOSSLESS',
        label: 'FLAC Lossless',
        description: 'Original lossless audio.',
      ),
      ExtensionQualityOption(
        id: 'HIGH',
        label: 'AAC 256 kbps',
        description: 'Original AAC in M4A, without re-encoding.',
      ),
    ],
  ),
  InstalledExtension(
    id: 'spotify-web',
    name: 'spotify-web',
    displayName: 'Spotify Web',
    version: '1.10.6',
    description: 'Spotify metadata provider with complete native release, disc, catalog ID, credits, and artwork metadata.',
    hasMetadataProvider: true,
    hasCustomSearch: true,
    hasUrlHandler: true,
  ),
  InstalledExtension(
    id: 'apple-music',
    name: 'apple-music',
    displayName: 'Apple Music',
    version: '1.4.17',
    description: 'Apple Music metadata and lyrics provider with guarded track matching and complete release metadata.',
    hasMetadataProvider: true,
    hasLyricsProvider: true,
    hasCustomSearch: true,
    hasUrlHandler: true,
  ),
  InstalledExtension(
    id: 'bugs-music',
    name: 'bugs-music',
    displayName: 'Bugs Music',
    version: '2.0.7',
    description: 'Bugs Music metadata, artist catalogs, realtime/daily/weekly charts, genre charts, and URL imports.',
    hasMetadataProvider: true,
    hasCustomSearch: true,
    hasUrlHandler: true,
  ),
  InstalledExtension(
    id: 'melon-music',
    name: 'melon-music',
    displayName: 'Melon Music',
    version: '2.0.7',
    description: 'Melon Music metadata, period and genre charts, HOT100, album and artist catalogs, and URL imports.',
    hasMetadataProvider: true,
    hasCustomSearch: true,
    hasUrlHandler: true,
  ),
  InstalledExtension(
    id: 'genie-music',
    name: 'genie-music',
    displayName: 'Genie Music',
    version: '2.0.7',
    description: 'Genie Music metadata, paginated artist catalogs, period TOP200 charts, genre charts, and URL imports.',
    hasMetadataProvider: true,
    hasCustomSearch: true,
    hasUrlHandler: true,
  ),
  InstalledExtension(
    id: 'jellyfin',
    name: 'jellyfin',
    displayName: 'Jellyfin',
    version: '1.1.1',
    description: 'Use your own Jellyfin server as a search provider, download source, lyrics source and home feed.',
    enabled: false,
    hasMetadataProvider: true,
    hasDownloadProvider: true,
    hasLyricsProvider: true,
    hasCustomSearch: true,
  ),
];

class ExtensionController extends Notifier<ExtensionState> {
  @override
  ExtensionState build() {
    final channel = ref.watch(extensionChannelProvider);
    final isRealAndroidChannel =
        channel.isSupported && channel.runtimeType == ExtensionChannel;
    if (channel.isSupported) {
      Future.microtask(_init);
    }
    final history = _history;
    if (history != null) {
      ref.listen(settingsProvider.select((s) => s.saveDownloadHistory), (
        _,
        save,
      ) {
        history.write(save ? state.downloadQueue : const []);
      });
    }
    final done = history?.read() ?? const <ExtensionDownloadItem>[];
    if (done.isNotEmpty) Future.microtask(() => _findDownloads(done));
    return ExtensionState(
      extensions: isRealAndroidChannel
          ? kPreinstalledMornyeExtensions
          : const [],
      downloadQueue: done,
    );
  }

  /// Null without the app's preferences.
  DownloadHistory? get _history {
    try {
      return DownloadHistory(ref.read(sharedPreferencesProvider));
    } on Object {
      return null;
    }
  }

  void _setQueue(List<ExtensionDownloadItem> queue) {
    state = state.copyWith(downloadQueue: queue);
    final history = _history;
    if (history != null && ref.read(settingsProvider).saveDownloadHistory) {
      history.write(queue);
    }
  }

  /// Plays the downloads of earlier launches from their files, those that
  /// are still there.
  Future<void> _findDownloads(List<ExtensionDownloadItem> done) async {
    final found = {
      for (final item in done)
        if (item.filePath case final path?
            when path.contains('://') || await File(path).exists())
          item.uniqueKey: path,
    };
    if (!ref.mounted) return;
    state = state.copyWith(
      downloadedPaths: {...found, ...state.downloadedPaths},
    );
  }

  /// The finished downloads whose files were deleted or moved.
  Future<List<ExtensionDownloadItem>> goneDownloads() async => [
    for (final item in state.downloadQueue)
      if (item.status == ExtensionDownloadStatus.completed &&
          await isFileGone(item.filePath ?? ''))
        item,
  ];

  /// Points the downloads whose files were moved to where the library has
  /// them now. Returns how many it found and how many it did not.
  Future<({int relinked, int missing})> relinkDownloads() async {
    final gone = await goneDownloads();
    if (gone.isEmpty) return (relinked: 0, missing: 0);
    final library = SongMatcher(
      await ref.read(libraryRepositoryProvider).tracks(),
    );
    final found = {
      for (final item in gone)
        item.uniqueKey: ?library.find((
          path: item.filePath,
          title: item.track.title,
          artist: item.track.artist,
          album: item.track.album,
        ))?.uri,
    };
    if (found.isNotEmpty) {
      state = state.copyWith(
        downloadedPaths: {...state.downloadedPaths, ...found},
      );
      _setQueue([
        for (final item in state.downloadQueue)
          if (found[item.uniqueKey] case final path?)
            item.copyWith(filePath: path)
          else
            item,
      ]);
    }
    return (relinked: found.length, missing: gone.length - found.length);
  }

  /// Takes the downloads off the history whose files were deleted. Returns
  /// how many there were.
  Future<int> cleanUpDownloads() async {
    final gone = {for (final item in await goneDownloads()) item.uniqueKey};
    if (gone.isNotEmpty) _forget(gone);
    return gone.length;
  }

  /// Takes the download saved at [path] off the history: its file was deleted.
  void forgetDownload(String path) {
    final gone = {
      for (final MapEntry(:key, :value) in state.downloadedPaths.entries)
        if (value == path) key,
    };
    if (gone.isNotEmpty) _forget(gone);
  }

  void _forget(Set<String> keys) {
    state = state.copyWith(
      downloadedPaths: {...state.downloadedPaths}
        ..removeWhere((key, _) => keys.contains(key)),
    );
    _setQueue([
      for (final item in state.downloadQueue)
        if (!keys.contains(item.uniqueKey) ||
            item.status != ExtensionDownloadStatus.completed)
          item,
    ]);
  }

  /// Points the downloads at the files of [moved], old place to new.
  void moveDownloads(Map<String, String> moved) {
    state = state.copyWith(
      downloadedPaths: {
        for (final MapEntry(:key, :value) in state.downloadedPaths.entries)
          key: moved[value] ?? value,
      },
    );
    _setQueue([
      for (final item in state.downloadQueue)
        if (moved[item.filePath] case final path?)
          item.copyWith(filePath: path)
        else
          item,
    ]);
  }

  /// The last [count] songs that finished, as they are in the library.
  Future<List<Track>> downloadedTracks(int count) async {
    final paths = [
      for (final item in state.downloadQueue)
        if (item.status == ExtensionDownloadStatus.completed) ?item.filePath,
    ].take(count);
    final library = {
      for (final track in await ref.read(libraryRepositoryProvider).tracks())
        track.uri: track,
    };
    return [for (final path in paths) ?library[path]];
  }

  /// Tries every download again that did not come through.
  void retryFailed() {
    for (final item in state.downloadQueue) {
      if (item.status != ExtensionDownloadStatus.failed) continue;
      // What goes wrong is on its row.
      downloadTrack(item.track).ignore();
    }
  }

  /// Adds [items] to the history, or puts them in its place. A song that is
  /// in both takes the details of [items].
  void restoreHistory(
    List<ExtensionDownloadItem> items, {
    bool replace = false,
  }) {
    final fresh = {for (final item in items) item.uniqueKey: item};
    _setQueue([
      ...fresh.values,
      for (final item in state.downloadQueue)
        if (!fresh.containsKey(item.uniqueKey) &&
            (!replace || item.status != ExtensionDownloadStatus.completed))
          item,
    ]);
    unawaited(_findDownloads(items));
  }

  static final _secretName = RegExp(
    'token|secret|passw|cookie|auth|credential|api.?key|session',
    caseSensitive: false,
  );

  /// The installed extensions with their settings, for a backup. Sign-ins and
  /// keys are only in it with [secrets].
  Future<List<Map<String, Object?>>> backup({required bool secrets}) async {
    final channel = ref.read(extensionChannelProvider);
    final entries = <Map<String, Object?>>[];
    for (final extension in state.extensions) {
      final package = await channel.pack(extension.id);
      if (package == null) continue;
      // Extensions don't always say which of their settings are secret.
      final open = {
        for (final field in extension.settings)
          if (!field.secret && !_secretName.hasMatch(field.key)) field.key,
      };
      entries.add({
        'id': extension.id,
        'enabled': extension.enabled,
        'settings': {...await channel.getSettings(extension.id)}
          ..removeWhere((key, _) => !secrets && !open.contains(key)),
        'package': base64Encode(package),
      });
    }
    return entries;
  }

  /// Installs what [backup] kept, in its order. An extension that is here
  /// already keeps its version. Returns how many could not be installed.
  Future<int> restore(List<Object?> entries) async {
    final channel = ref.read(extensionChannelProvider);
    final folder = await Directory.systemTemp.createTemp('extensions');
    final order = <String>[];
    var failed = 0;
    try {
      for (final entry in entries) {
        if (entry case {
          'id': final String id,
          'package': final String package,
        }) {
          try {
            final file = File('${folder.path}/${order.length + failed}.zip');
            await file.writeAsBytes(base64Decode(package));
            if (!state.extensions.any((extension) => extension.id == id)) {
              await channel.installFile(file.path);
            }
            if (entry['settings'] case final Map<String, Object?> settings) {
              await channel.updateSettings(id, settings);
            }
            await channel.setEnabled(id, entry['enabled'] != false);
            order.add(id);
          } on Exception catch (error) {
            AppLog.instance.error('Backup', '$id: $error');
            failed++;
          }
        }
      }
      if (order.isNotEmpty) await channel.setPriority(order);
      state = state.copyWith(extensions: await channel.list());
    } finally {
      await folder.delete(recursive: true);
    }
    return failed;
  }

  /// Forgets the finished downloads. Their files stay.
  void clearDownloadHistory() => _setQueue([
    for (final item in state.downloadQueue)
      if (item.status != ExtensionDownloadStatus.completed) item,
  ]);

  String get _musicDir {
    try {
      return ref.read(appPathsProvider).musicDir;
    } on Object {
      return '';
    }
  }

  Future<void> _init() async {
    try {
      unawaited(ref.read(downloadFinisherProvider).clearStage());
    } on Object {
      // In isolated tests without the app's folders.
    }
    final channel = ref.read(extensionChannelProvider);
    final isRealAndroidChannel =
        channel.isSupported && channel.runtimeType == ExtensionChannel;
    final list = await channel.init(musicDir: _musicDir);
    if (list.isNotEmpty || !isRealAndroidChannel) {
      state = state.copyWith(extensions: list, loading: false);
    } else {
      state = state.copyWith(
        extensions: kPreinstalledMornyeExtensions,
        loading: false,
      );
    }
  }

  Future<void> refresh() async {
    final list = await ref.read(extensionChannelProvider).list();
    if (list.isNotEmpty) {
      state = state.copyWith(extensions: list);
    }
  }

  Future<int> checkForUpdates() async {
    state = state.copyWith(loading: true);
    try {
      await ref.read(extensionRepositoriesProvider.notifier).refresh();
      final list = await ref.read(extensionChannelProvider).checkUpdates();
      if (list.isNotEmpty) {
        state = state.copyWith(extensions: list, loading: false);
      } else {
        state = state.copyWith(loading: false);
      }
      return state.extensions.where((ext) => ext.hasUpdate).length;
    } finally {
      if (state.loading) state = state.copyWith(loading: false);
    }
  }

  Future<void> updateFromRegistry({String? id}) async {
    state = state.copyWith(loading: true);
    try {
      final list = await ref
          .read(extensionChannelProvider)
          .updateFromRegistry(id: id);
      if (list.isNotEmpty) {
        state = state.copyWith(extensions: list, loading: false);
      } else {
        state = state.copyWith(loading: false);
      }
    } finally {
      if (state.loading) state = state.copyWith(loading: false);
    }
  }

  /// Makes the extensions of the user's own repositories known.
  Future<void> setRepositoryExtensions(
    List<Map<String, String>> extensions,
  ) async {
    final list = await ref
        .read(extensionChannelProvider)
        .setRepositoryExtensions(extensions);
    if (list.isNotEmpty) state = state.copyWith(extensions: list);
  }

  Future<int> discoverOnDevice() async {
    final before = state.extensions.length;
    state = state.copyWith(loading: true);
    try {
      final list = await ref
          .read(extensionChannelProvider)
          .discoverDeviceExtensions();
      state = state.copyWith(extensions: list, loading: false);
      return list.length - before;
    } finally {
      if (state.loading) state = state.copyWith(loading: false);
    }
  }

  Future<void> installFile(String path) async {
    state = state.copyWith(loading: true);
    try {
      final list = await ref.read(extensionChannelProvider).installFile(path);
      state = state.copyWith(extensions: list, loading: false);
    } finally {
      if (state.loading) state = state.copyWith(loading: false);
    }
  }

  Future<void> installFromUrl(String url) async {
    state = state.copyWith(loading: true);
    try {
      final list = await ref.read(extensionChannelProvider).installFromUrl(url);
      state = state.copyWith(extensions: list, loading: false);
    } finally {
      if (state.loading) state = state.copyWith(loading: false);
    }
  }

  Future<void> setEnabled(String id, bool enabled) async {
    final list = await ref
        .read(extensionChannelProvider)
        .setEnabled(id, enabled);
    state = state.copyWith(extensions: list);
  }

  Future<void> remove(String id) async {
    final list = await ref.read(extensionChannelProvider).remove(id);
    state = state.copyWith(extensions: list);
  }

  Future<void> updateSettings(String id, Map<String, Object?> settings) async {
    final list = await ref
        .read(extensionChannelProvider)
        .updateSettings(id, settings);
    state = state.copyWith(extensions: list);
  }

  Future<void> setPriority(List<String> ids) async {
    final list = await ref.read(extensionChannelProvider).setPriority(ids);
    state = state.copyWith(extensions: list);
  }

  void _upsertQueueItem(ExtensionDownloadItem item) {
    final existingIndex = state.downloadQueue.indexWhere(
      (entry) => entry.uniqueKey == item.uniqueKey,
    );
    final updated = List<ExtensionDownloadItem>.of(state.downloadQueue);
    if (existingIndex >= 0) {
      updated[existingIndex] = item;
    } else {
      updated.insert(0, item);
    }
    AppLog.instance.detail(
      tr('Download'),
      '${item.track.title}: ${item.status.name}',
    );
    _setQueue(updated);
  }

  void removeDownloadItem(String uniqueKey) {
    _setQueue([
      for (final item in state.downloadQueue)
        if (item.uniqueKey != uniqueKey) item,
    ]);
    // Those that wait look whether they are still wanted, and wait on.
    for (var i = _waiting.length; i > 0; i--) {
      _wake();
    }
  }

  void clearFinishedDownloads() {
    _setQueue([
      for (final item in state.downloadQueue)
        if (item.isActive) item,
    ]);
  }

  /// Resolves an immediate stream URL (or local file) for [track] and plays it
  /// in `NocAudioHandler`.
  Future<String?> resolvePlayableUri(ExtensionTrackResult track) async {
    final saved = state.downloadedPaths[track.uniqueKey];
    if (saved != null && saved.isNotEmpty) return saved;
    final uri = await ref
        .read(extensionChannelProvider)
        .resolveStream(track, musicDir: _musicDir);
    if (uri != null && uri.isNotEmpty && !uri.startsWith('http')) {
      state = state.copyWith(
        downloadedPaths: {...state.downloadedPaths, track.uniqueKey: uri},
      );
      try {
        await ref.read(scanControllerProvider.notifier).scan();
      } on Object {
        // In isolated widget tests.
      }
    }
    return uri;
  }

  /// Downloads [track] into the download folder and has the library read it,
  /// with its cover, tags and lyrics. [providerId] is the extension that is
  /// asked; without one, the service chosen in the settings.
  ///
  /// Waits for its turn, and for Wi-Fi where the settings ask for that. Null
  /// when it was taken off the list meanwhile.
  Future<String?> downloadTrack(
    ExtensionTrackResult track, {
    String? providerId,
    String? quality,
    FromPlaylist? playlist,
  }) async {
    final key = track.uniqueKey;
    if (state.downloadingKeys.contains(key)) return null;
    state = state.copyWith(downloadingKeys: {...state.downloadingKeys, key});
    void note(
      ExtensionDownloadStatus status, {
      String? path,
      String? problem,
    }) => _upsertQueueItem(
      ExtensionDownloadItem(
        track: track,
        status: status,
        updatedAt: DateTime.now(),
        filePath: path,
        errorMessage: problem,
        quality: quality ?? '',
      ),
    );
    _hold(true);
    try {
      if (await _isKnown(key, quality)) return state.downloadedPaths[key];
      if (!await _turn(key, note)) return null;
      String? savedPath;
      try {
        note(ExtensionDownloadStatus.downloading);
        savedPath = await _fetch(track, providerId, quality, playlist);
        if (savedPath == null || savedPath.isEmpty) {
          note(
            ExtensionDownloadStatus.failed,
            problem: tr('Track could not be downloaded'),
          );
          return null;
        }
        state = state.copyWith(
          downloadingKeys: {...state.downloadingKeys}..remove(key),
          downloadedPaths: {...state.downloadedPaths, key: savedPath},
        );
        note(ExtensionDownloadStatus.completed, path: savedPath);
      } finally {
        _next();
      }
      try {
        await ref.read(scanControllerProvider.notifier).scan();
      } on Object {
        // In isolated widget tests without a scan controller override.
      }
      return savedPath;
    } on Object catch (e) {
      final problem = extensionError(e);
      note(ExtensionDownloadStatus.failed, problem: problem);
      unawaited(_exportFailed(track, problem));
      rethrow;
    } finally {
      state = state.copyWith(
        downloadingKeys: {...state.downloadingKeys}..remove(key),
      );
      _hold(false);
    }
  }

  /// Null without the app's preferences, as in isolated tests.
  KeptOptions? get _options {
    try {
      return ref.read(keptOptionsProvider);
    } on Object {
      return null;
    }
  }

  /// Whether the song is there already and the settings say not to download
  /// one twice. With several qualities kept, it has to be the same one.
  Future<bool> _isKnown(String key, String? quality) async {
    final options = _options;
    final path = state.downloadedPaths[key];
    if (options == null ||
        path == null ||
        !options.of(DownloadOptions.skipKnown)) {
      return false;
    }
    final same =
        !options.of(DownloadOptions.keepQualities) ||
        state.downloadQueue.any(
          (item) => item.uniqueKey == key && item.quality == (quality ?? ''),
        );
    return same && await File(path).exists();
  }

  var _running = 0;
  final _waiting = <Completer<void>>[];

  /// Waits until fewer songs are downloading than may at once, and for Wi-Fi.
  /// False when the song was taken off the list meanwhile.
  Future<bool> _turn(
    String key,
    void Function(ExtensionDownloadStatus status) note,
  ) async {
    final channel = ref.read(extensionChannelProvider);
    var listed = false;
    void list() {
      if (!listed) note(ExtensionDownloadStatus.queued);
      listed = true;
    }

    bool gone() => !state.downloadQueue.any((item) => item.uniqueKey == key);

    while (_running >= (_options?.of(DownloadOptions.atOnce) ?? 3)) {
      list();
      final turn = Completer<void>();
      _waiting.add(turn);
      await turn.future;
      if (gone()) {
        _wake();
        return false;
      }
    }
    _running++;
    try {
      while ((_options?.of(DownloadOptions.wifiOnly) ?? false) &&
          !await channel.onWifi()) {
        list();
        await Future<void>.delayed(const Duration(seconds: 4));
        if (gone()) {
          _next();
          return false;
        }
      }
    } on Object {
      _next();
      rethrow;
    }
    return true;
  }

  void _next() {
    _running--;
    _wake();
  }

  void _wake() {
    if (_waiting.isNotEmpty) _waiting.removeAt(0).complete();
  }

  var _held = 0;

  /// Keeps the app running for as long as songs are downloading.
  void _hold(bool more) {
    final before = _held;
    _held += more ? 1 : -1;
    if ((before == 0) == (_held == 0)) return;
    if (more && !(_options?.of(DownloadOptions.background) ?? false)) return;
    ref.read(extensionChannelProvider).holdDownloads(more).ignore();
  }

  /// Asks the chosen service for [track], and where the settings say so the
  /// other ones after it.
  Future<String?> _fetch(
    ExtensionTrackResult track,
    String? providerId,
    String? quality,
    FromPlaylist? playlist,
  ) async {
    final options = _options;
    final able = {
      for (final extension in state.extensions)
        if (extension.enabled && extension.hasDownloadProvider) extension.id,
    };
    final service = options?.of(DownloadOptions.service) ?? '';
    final first = (providerId ?? '').isNotEmpty
        ? providerId
        : able.contains(service)
        ? service
        : null;
    try {
      return await _ask(track, first, quality, playlist);
    } on Object catch (problem) {
      if (options == null || !options.of(DownloadOptions.fallback)) rethrow;
      final skipped = {
        first ?? track.providerId,
        ...namesIn(options.of(DownloadOptions.noFallback)),
      };
      for (final other in able.difference(skipped)) {
        AppLog.instance.warning(
          'Download',
          '${track.title}: ${extensionError(problem)} Trying $other.',
        );
        try {
          final path = await _ask(track, other, null, playlist);
          if (path != null && path.isNotEmpty) return path;
        } on Object catch (error) {
          AppLog.instance.warning(
            'Download',
            '$other: ${extensionError(error)}',
          );
        }
      }
      rethrow;
    }
  }

  /// Has [providerId] download [track], and finishes what came.
  Future<String?> _ask(
    ExtensionTrackResult track,
    String? providerId,
    String? quality,
    FromPlaylist? playlist,
  ) async {
    DownloadFinisher? finisher;
    try {
      finisher = ref.read(downloadFinisherProvider);
    } on Object {
      // In isolated tests without the app's folders.
    }
    final stage = await finisher?.stage();
    try {
      final path = await _download(
        track,
        providerId,
        quality,
        stage?.path ?? _musicDir,
      );
      if (path == null || finisher == null || !p.isWithin(stage!.path, path)) {
        return path;
      }
      return await finisher.finish(
        path,
        track: track,
        provider: providerId ?? track.providerId,
        quality: quality ?? '',
        playlist: playlist,
        replaces: state.downloadedPaths[track.uniqueKey],
      );
    } finally {
      try {
        await stage?.delete(recursive: true);
      } on FileSystemException {
        // Cleared at the next start.
      }
    }
  }

  Future<String?> _download(
    ExtensionTrackResult track,
    String? providerId,
    String? quality,
    String folder,
  ) async {
    final channel = ref.read(extensionChannelProvider);
    for (var attempt = 0; ; attempt++) {
      try {
        return await channel.download(
          track,
          musicDir: folder,
          providerId: providerId,
          quality: quality,
        );
      } on PlatformException catch (e) {
        if (e.code != 'VERIFY_REQUIRED' || attempt == 1) rethrow;
        final pending = await channel.pendingVerification(
          extensionId: providerId,
        );
        final targetId = (providerId != null && providerId.isNotEmpty)
            ? providerId
            : (pending['extensionId'] ?? '');
        final name =
            state.extensions
                .where((ext) => ext.id == targetId)
                .firstOrNull
                ?.displayName ??
            state.extensions
                .where((ext) => ext.hasDownloadProvider && ext.enabled)
                .firstOrNull
                ?.displayName ??
            tr('this provider');
        final verified = await ref.read(extensionVerificationHandlerProvider)(
          targetId,
          name,
        );
        if (!verified) rethrow;
      }
    }
  }

  /// Adds [track] to the day's list of songs that did not come through.
  Future<void> _exportFailed(ExtensionTrackResult track, String problem) async {
    final options = _options;
    if (options == null || !options.of(DownloadOptions.exportFailed)) return;
    final now = DateTime.now();
    String two(int number) => '$number'.padLeft(2, '0');
    final day = '${now.year}-${two(now.month)}-${two(now.day)}';
    final chosen = options.of(DownloadOptions.folder);
    final folder = chosen.isEmpty ? kSharedDownloadFolder : chosen;
    try {
      await Directory(folder).create(recursive: true);
      await File(p.join(folder, 'failed_downloads_$day.txt')).writeAsString(
        '[${two(now.hour)}:${two(now.minute)}] ${track.title} - '
        '${track.artist} (${track.providerName}): $problem\n',
        mode: FileMode.append,
      );
    } on FileSystemException catch (error) {
      AppLog.instance.warning(
        'Download',
        "The list of failed downloads can't be saved: ${error.message}",
      );
    }
  }
}

final extensionControllerProvider =
    NotifierProvider<ExtensionController, ExtensionState>(
      ExtensionController.new,
    );

/// Searches installed & enabled extensions for [query]. When no extensions
/// are active, returns an empty list immediately without any channel call.
final extensionSearchResultsProvider = FutureProvider.autoDispose
    .family<List<ExtensionTrackResult>, String>((ref, query) async {
      final hasActive = ref.watch(
        extensionControllerProvider.select(
          (state) => state.hasActiveSearchOrDownload,
        ),
      );
      if (!hasActive || query.trim().isEmpty) return const [];
      return ref.watch(extensionChannelProvider).search(query.trim());
    });

/// Searches installed & enabled extensions for a [query] with an optional
/// category [filter] (`'all'`, `'tracks'`, `'albums'`, `'artists'`) and
/// optional [providerId] (specific extension ID or `'all'`).
typedef ExtensionSearchRequest = ({
  String query,
  String filter,
  String? providerId,
});

final extensionFilteredSearchProvider = FutureProvider.autoDispose
    .family<List<ExtensionTrackResult>, ExtensionSearchRequest>((
      ref,
      request,
    ) async {
      final channel = ref.watch(extensionChannelProvider);
      final hasActive = ref.watch(
        extensionControllerProvider.select(
          (state) => state.hasActiveSearchOrDownload,
        ),
      );
      final allowOnlineBuiltIn =
          channel.isSupported && request.providerId == 'ytmusic';
      if ((!hasActive && !allowOnlineBuiltIn) || request.query.trim().isEmpty) {
        return const [];
      }
      return channel.search(
        request.query.trim(),
        filter: request.filter,
        providerId: request.providerId,
      );
    });
