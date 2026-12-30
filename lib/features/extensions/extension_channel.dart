import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'extension_models.dart';

/// Platform bridge to `noctune/extensions` on Android. Replaced with a fake
/// in widget and unit tests.
class ExtensionChannel {
  const ExtensionChannel();

  static const _channel = MethodChannel('noctune/extensions');
  static const _grantChannel = EventChannel('noctune/session_grant');

  bool get isSupported => !kIsWeb && Platform.isAndroid;

  /// Deep-link callbacks delivered as `noctune://session-grant?...`.
  Stream<String> get sessionGrantCallbacks => isSupported
      ? _grantChannel
            .receiveBroadcastStream()
            .where((event) => event is String)
            .cast<String>()
      : const Stream<String>.empty();

  /// Returns the pending verification challenge (`extensionId`, `authUrl`,
  /// `state`), if the runtime asked for one.
  Future<Map<String, String?>> pendingVerification({
    String? extensionId,
  }) async {
    if (!isSupported) return const {};
    try {
      final raw = await _channel.invokeMapMethod<Object?, Object?>(
        'pendingVerification',
        {
          if (extensionId != null && extensionId.isNotEmpty)
            'extensionId': extensionId,
        },
      );
      if (raw == null) return const {};
      return {
        'extensionId': raw['extensionId'] as String?,
        'authUrl': raw['authUrl'] as String?,
        'state': raw['state'] as String?,
      };
    } on PlatformException {
      return const {};
    } on MissingPluginException {
      return const {};
    }
  }

  /// Exchanges a verification grant and returns whether it succeeded along
  /// with an optional error message from the extension runtime.
  Future<({bool success, String? error})> completeGrantResult(
    String extensionId,
    String grant,
  ) async {
    if (!isSupported) {
      return (success: false, error: 'Not supported on this platform');
    }
    try {
      final raw = await _channel.invokeMapMethod<Object?, Object?>(
        'completeGrant',
        {'extensionId': extensionId, 'grant': grant},
      );
      final ok = raw?['success'] == true;
      final error = raw?['error'] as String?;
      return (success: ok, error: ok ? null : error);
    } on PlatformException catch (e) {
      return (success: false, error: e.message ?? 'Verification failed');
    } on MissingPluginException {
      return (success: false, error: 'Verification is unavailable');
    }
  }

  /// Exchanges a verification grant returned by the browser callback.
  Future<bool> completeGrant(String extensionId, String grant) async =>
      (await completeGrantResult(extensionId, grant)).success;

  /// Clears a provider's stored signed session.
  Future<bool> clearSession(String extensionId) async {
    if (!isSupported) return false;
    try {
      final raw = await _channel.invokeMapMethod<Object?, Object?>(
        'clearSession',
        {'extensionId': extensionId},
      );
      return raw?['success'] == true;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  Future<List<InstalledExtension>> init({required String musicDir}) async {
    if (!isSupported) return const [];
    try {
      final raw = await _channel.invokeListMethod<Object?>('init', {
        'musicDir': musicDir,
      });
      return _parseExtensions(raw);
    } on PlatformException {
      return const [];
    } on MissingPluginException {
      return const [];
    }
  }

  Future<List<InstalledExtension>> list() async {
    if (!isSupported) return const [];
    try {
      final raw = await _channel.invokeListMethod<Object?>('list');
      return _parseExtensions(raw);
    } on PlatformException {
      return const [];
    } on MissingPluginException {
      return const [];
    }
  }

  Future<List<InstalledExtension>> discoverDeviceExtensions() async {
    if (!isSupported) return const [];
    final raw = await _channel.invokeListMethod<Object?>(
      'discoverDeviceExtensions',
    );
    return _parseExtensions(raw);
  }

  Future<List<InstalledExtension>> installFile(String path) async {
    if (!isSupported) return const [];
    final raw = await _channel.invokeListMethod<Object?>('installFile', {
      'path': path,
    });
    return _parseExtensions(raw);
  }

  /// The extension's files as a package that can be installed again.
  Future<Uint8List?> pack(String id) =>
      _channel.invokeMethod<Uint8List>('pack', id);

  Future<List<InstalledExtension>> installFromUrl(String url) async {
    if (!isSupported) return const [];
    final raw = await _channel.invokeListMethod<Object?>('installFromUrl', {
      'url': url,
    });
    return _parseExtensions(raw);
  }

  Future<List<InstalledExtension>> setEnabled(String id, bool enabled) async {
    if (!isSupported) return const [];
    final raw = await _channel.invokeListMethod<Object?>('setEnabled', {
      'id': id,
      'enabled': enabled,
    });
    return _parseExtensions(raw);
  }

  Future<List<InstalledExtension>> remove(String id) async {
    if (!isSupported) return const [];
    final raw = await _channel.invokeListMethod<Object?>('remove', {'id': id});
    return _parseExtensions(raw);
  }

  Future<List<InstalledExtension>> updateSettings(
    String id,
    Map<String, Object?> settings,
  ) async {
    if (!isSupported) return const [];
    final raw = await _channel.invokeListMethod<Object?>('updateSettings', {
      'id': id,
      'settings': settings,
    });
    return _parseExtensions(raw);
  }

  /// Everything saved for the extension called [id], over its defaults.
  Future<Map<String, Object?>> getSettings(String id) async {
    if (!isSupported) return const {};
    return await _channel.invokeMapMethod<String, Object?>('getSettings', {
          'id': id,
        }) ??
        const {};
  }

  Future<List<InstalledExtension>> setPriority(List<String> ids) async {
    if (!isSupported) return const [];
    final raw = await _channel.invokeListMethod<Object?>('setPriority', {
      'ids': ids,
    });
    return _parseExtensions(raw);
  }

  Future<List<InstalledExtension>> checkUpdates() async {
    if (!isSupported) return const [];
    try {
      final raw = await _channel.invokeListMethod<Object?>('checkUpdates');
      return _parseExtensions(raw);
    } on PlatformException {
      return const [];
    } on MissingPluginException {
      return const [];
    }
  }

  Future<List<InstalledExtension>> updateFromRegistry({String? id}) async {
    if (!isSupported) return const [];
    final raw = await _channel.invokeListMethod<Object?>('updateFromRegistry', {
      if (id != null && id.isNotEmpty) 'id': id,
    });
    return _parseExtensions(raw);
  }

  Future<List<ExtensionTrackResult>> search(
    String query, {
    int limit = 50,
    String? filter,
    String? providerId,
  }) async {
    if (!isSupported || query.trim().isEmpty) return const [];
    try {
      final raw = await _channel.invokeListMethod<Object?>('search', {
        'query': query.trim(),
        'limit': limit,
        'filter': ?filter,
        'providerId': ?providerId,
      });
      if (raw == null) return const [];
      return [
        for (final item in raw)
          if (item is Map<Object?, Object?>) ExtensionTrackResult.fromMap(item),
      ];
    } on PlatformException catch (e) {
      throw StateError(e.message ?? 'Search failed');
    } on MissingPluginException {
      return const [];
    }
  }

  /// Asks the enabled extension that knows [url] what is behind it. Null when
  /// none of them can open it.
  Future<OpenedLink?> openLink(String url) async {
    if (!isSupported) return null;
    final raw = await _channel.invokeMapMethod<Object?, Object?>('handleUrl', {
      'url': url,
    });
    final tracks = [
      for (final item in (raw?['tracks'] as List<Object?>?) ?? const [])
        if (item is Map<Object?, Object?>) ExtensionTrackResult.fromMap(item),
    ];
    if (tracks.isEmpty) return null;
    return OpenedLink(name: (raw?['name'] as String?) ?? '', tracks: tracks);
  }

  /// Names the extensions of the repositories the user added, so that they
  /// can be installed and updated like the built-in ones.
  Future<List<InstalledExtension>> setRepositoryExtensions(
    List<Map<String, String>> extensions,
  ) async {
    if (!isSupported) return const [];
    final raw = await _channel.invokeListMethod<Object?>(
      'setRepositoryExtensions',
      {'extensions': extensions},
    );
    return _parseExtensions(raw);
  }

  Future<ExtensionAlbumDetails?> getAlbum({
    required String providerId,
    required String albumId,
  }) async {
    if (!isSupported || providerId.isEmpty || albumId.isEmpty) return null;
    try {
      final raw = await _channel.invokeMapMethod<Object?, Object?>('getAlbum', {
        'providerId': providerId,
        'albumId': albumId,
      });
      if (raw == null || raw.isEmpty) return null;
      return ExtensionAlbumDetails.fromMap(raw);
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  /// A playlist and its songs; its owner stands as the artist.
  Future<ExtensionAlbumDetails?> getPlaylist({
    required String providerId,
    required String playlistId,
  }) async {
    if (!isSupported || providerId.isEmpty || playlistId.isEmpty) return null;
    try {
      final raw = await _channel.invokeMapMethod<Object?, Object?>(
        'getPlaylist',
        {'providerId': providerId, 'playlistId': playlistId},
      );
      if (raw == null || raw.isEmpty) return null;
      return ExtensionAlbumDetails.fromMap(raw);
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  /// What is on the front page of the extension called [providerId]. Throws
  /// when it can't be read.
  Future<List<ExtensionFeedSection>> browseFeed(String providerId) async {
    if (!isSupported) return const [];
    final raw = await _channel.invokeListMethod<Object?>('browseFeed', {
      'providerId': providerId,
    });
    return [
      for (final section in raw ?? const [])
        if (section is Map<Object?, Object?>)
          (
            title: (section['title'] as String?) ?? '',
            items: _results(section['items'] as List<Object?>?),
          ),
    ];
  }

  /// The front page of the extension called [providerId] as it sends it, or
  /// the whole of one [section] of it. Throws when it can't be read.
  Future<List<Map<String, Object?>>> exploreFeed(
    String providerId, {
    String? section,
  }) async {
    if (!isSupported) return const [];
    final raw = await _channel.invokeListMethod<Object?>('browseFeed', {
      'providerId': providerId,
      'options': {
        'layouts': ['moods'],
        'section': ?section,
      },
    });
    return [
      for (final section in raw ?? const [])
        if (section is Map<Object?, Object?>) section.cast<String, Object?>(),
    ];
  }

  /// Songs like [seeds] from the extension called [providerId]. Throws when
  /// it can't tell.
  Future<List<ExtensionTrackResult>> relatedTracks(
    String providerId,
    List<Map<String, Object?>> seeds, {
    int limit = 25,
  }) async {
    if (!isSupported) return const [];
    return _results(
      await _channel.invokeListMethod<Object?>('getRelatedTracks', {
        'providerId': providerId,
        'seeds': seeds,
        'limit': limit,
      }),
    );
  }

  static List<ExtensionTrackResult> _results(List<Object?>? raw) => [
    for (final item in raw ?? const [])
      if (item is Map<Object?, Object?>) ExtensionTrackResult.fromMap(item),
  ];

  Future<ExtensionArtistDetails?> getArtist({
    required String providerId,
    required String artistId,
  }) async {
    if (!isSupported || providerId.isEmpty || artistId.isEmpty) return null;
    try {
      final raw = await _channel.invokeMapMethod<Object?, Object?>(
        'getArtist',
        {'providerId': providerId, 'artistId': artistId},
      );
      if (raw == null || raw.isEmpty) return null;
      return ExtensionArtistDetails.fromMap(raw);
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  Future<String?> download(
    ExtensionTrackResult track, {
    required String musicDir,
    String? providerId,
    String? quality,
  }) async {
    if (!isSupported) return null;
    final raw = await _channel.invokeMapMethod<Object?, Object?>('download', {
      'track': track.raw,
      'musicDir': musicDir,
      if (providerId != null && providerId.isNotEmpty) 'providerId': providerId,
      if (quality != null && quality.isNotEmpty) 'quality': quality,
    });
    return raw?['filePath'] as String?;
  }

  /// Whether what is downloaded now costs no mobile data.
  Future<bool> onWifi() async {
    if (!isSupported) return true;
    return await _channel.invokeMethod<bool>('onWifi') ?? true;
  }

  /// Has Android's own music index take in the files at [paths], or that they
  /// are gone.
  Future<void> index(List<String> paths) async {
    if (isSupported) await _channel.invokeMethod<void>('index', paths);
  }

  /// Keeps the app running for its downloads while another one is open.
  Future<void> holdDownloads(bool hold) async {
    if (isSupported) await _channel.invokeMethod<void>('holdDownloads', hold);
  }

  static int? _lastProxyPort;
  static String? _lastCodec;
  static int? _lastBitrate;
  static int? _lastSampleRate;
  static int? _lastDurationMs;

  String? get lastResolvedCodec => _lastCodec;
  int? get lastResolvedBitrate => _lastBitrate;
  int? get lastResolvedSampleRate => _lastSampleRate;
  int? get lastResolvedDurationMs => _lastDurationMs;

  Future<String?> resolveStream(
    ExtensionTrackResult track, {
    required String musicDir,
  }) async {
    if (!isSupported) return null;
    final raw = await _channel.invokeMapMethod<Object?, Object?>(
      'resolveStream',
      {'track': track.raw, 'musicDir': musicDir},
    );
    final port = (raw?['proxyPort'] as num?)?.toInt();
    if (port != null && port > 0) {
      _lastProxyPort = port;
    }
    _lastCodec = raw?['codec'] as String?;
    _lastBitrate = (raw?['bitrate'] as num?)?.toInt();
    _lastSampleRate = (raw?['sampleRate'] as num?)?.toInt();
    _lastDurationMs = (raw?['durationMs'] as num?)?.toInt();
    return raw?['uri'] as String?;
  }

  /// Builds a local lazy-resolved stream URL for an upcoming track in the
  /// online play queue so ExoPlayer resolves it on demand when skipped to.
  String buildLazyStreamUri(ExtensionTrackResult track) {
    final port = _lastProxyPort;
    final query = Uri(
      queryParameters: {
        'id': track.id,
        'provider_id': track.providerId,
        'title': track.title,
        'artist': track.artist,
        'duration_ms': '${track.duration.inMilliseconds}',
      },
    ).query;
    if (port != null && port > 0) {
      return 'http://127.0.0.1:$port/ytlazy?$query';
    }
    return 'http://127.0.0.1/ytlazy?$query';
  }

  Future<String?> fetchLyrics({
    required String title,
    required String artist,
    required String album,
    required Duration duration,
  }) async {
    if (!isSupported || title.trim().isEmpty) return null;
    try {
      final lrc = await _channel.invokeMethod<String>('fetchLyrics', {
        'title': title,
        'artist': artist,
        'album': album,
        'durationMs': duration.inMilliseconds,
      });
      return (lrc == null || lrc.trim().isEmpty) ? null : lrc.trim();
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  Future<ExtensionHomeFeed> getHomeFeed({
    List<String> seedArtists = const [],
    List<String> seedTracks = const [],
    String? providerId,
    String? chipParams,
  }) async {
    if (!isSupported) return const ExtensionHomeFeed();
    try {
      final raw = await _channel.invokeMapMethod<Object?, Object?>(
        'getHomeFeed',
        {
          'seedArtists': seedArtists,
          'seedTracks': seedTracks,
          if (providerId != null && providerId.isNotEmpty)
            'providerId': providerId,
          if (chipParams != null && chipParams.isNotEmpty)
            'chipParams': chipParams,
        },
      );
      if (raw == null || raw.isEmpty) return const ExtensionHomeFeed();
      return ExtensionHomeFeed.fromMap(raw);
    } on PlatformException {
      return const ExtensionHomeFeed();
    } on MissingPluginException {
      return const ExtensionHomeFeed();
    }
  }

  List<InstalledExtension> _parseExtensions(List<Object?>? raw) {
    if (raw == null) return const [];
    return [
      for (final item in raw)
        if (item is Map<Object?, Object?>) InstalledExtension.fromMap(item),
    ];
  }
}
