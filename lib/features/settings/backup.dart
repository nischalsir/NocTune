import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../app/providers.dart';
import '../../core/language.dart';
import '../../core/theme/app_look.dart';
import '../audio_output/audio_output_controller.dart';
import '../audio_output/audio_output_settings.dart';
import '../equalizer/equalizer_controller.dart';
import '../equalizer/equalizer_settings.dart';
import '../extensions/download_history.dart';
import '../extensions/download_options.dart';
import '../extensions/extension_controller.dart';
import '../extensions/extension_repositories.dart';
import '../home/home_pins.dart';
import '../home/taste_artists_shelf.dart';
import '../../third_party/mornye/lyrics/lyrics_output_offset_provider.dart';
import '../../third_party/mornye/seasonal_decoration.dart';
import '../library/covers.dart';
import '../library/library_folders.dart';
import '../library/library_options.dart';
import '../library/library_view.dart';
import '../library/smart_playlists.dart';
import '../library/wishlist.dart';
import '../lyrics/lyrics_offset.dart';
import '../lyrics/lyrics_settings.dart';
import '../playback/autoplay_learning.dart';
import '../playback/playback_options.dart';
import '../playback/system_volume.dart';
import '../profile/user_profile.dart';
import '../rewind/rewind.dart';
import '../search/search_history.dart';
import '../search/search_screen.dart';
import 'settings_controller.dart';

/// What a backup can hold; each part is there or not by itself.
enum BackupPart {
  settings,
  downloads,
  collections,
  history,
  extensions,
  profile,
}

/// What restoring a backup came to.
typedef RestoreResult = ({int missingSongs, int failedExtensions});

/// The file picked isn't a backup of this app, or a newer app made it.
class NotABackupException implements Exception {
  const NotABackupException();
}

/// Writes what the user made of the app into one file, and reads it back.
/// Music files are never part of it.
class BackupService {
  BackupService(this._ref);

  final Ref _ref;

  static const _app = 'noctune-backup';
  static const _version = 1;

  /// The only preferences that go into a backup or are taken from one.
  static final _settingsKeys = [
    ...SettingsController.keys,
    ...LyricsSettings.keys,
    languageOption.key,
    ...appLookOptions,
    for (final option in LibraryOptions.all) option.key,
    LibraryFolders.key,
    for (final option in DownloadOptions.all) option.key,
    holidaySnowOption.key,
    kLyricsOutputOffsetsKey,
    'equalizer_enabled',
    'equalizer_curve',
    'equalizer_preamp',
    'equalizer_saved',
    'audio_decoder',
    'audio_output_rate',
    ...PlaybackOptions.keys,
    FineVolume.key,
    'library_sort',
    'library_sort_ascending',
    LibraryViewController.key,
    'selected_taste_artists',
    'taste_artists_prompted',
    kSelectedSearchProviderPrefKey,
    ExtensionRepositories.key,
  ];
  static const _searchesKey = 'search_history';
  static const _offsetPrefix = 'lyrics_offset_';

  SharedPreferences get _preferences => _ref.read(sharedPreferencesProvider);

  /// Sign-ins and keys of extensions are only written with [secrets].
  Future<Uint8List> write(Set<BackupPart> parts, {bool secrets = false}) async {
    final preferences = _preferences;
    final collections = parts.contains(BackupPart.collections);
    final history = parts.contains(BackupPart.history);
    final data = <String, Object?>{
      'type': _app,
      'version': _version,
      'createdAt': DateTime.now().toUtc().toIso8601String(),
    };
    if (parts.contains(BackupPart.settings)) {
      data['settings'] = {
        for (final key in _settingsKeys) key: ?preferences.get(key),
      };
    }
    if (collections || history) {
      data['library'] = await _ref
          .read(libraryRepositoryProvider)
          .exportLibrary(
            collections: collections,
            history: history,
            lyricsOffsets: {
              for (final key in preferences.getKeys())
                if (key.startsWith(_offsetPrefix))
                  ?int.tryParse(key.substring(_offsetPrefix.length)):
                      preferences.getInt(key) ?? 0,
            },
          );
    }
    if (collections) {
      data['smartPlaylists'] = jsonDecode(
        SmartPlaylists.encode(_ref.read(smartPlaylistsProvider)),
      );
      data['homePins'] = _ref.read(homePinsProvider);
      data['wishlist'] = preferences.getString(Wishlist.key) ?? '[]';
      data['covers'] = await _covers();
    }
    if (history) {
      data['searches'] = preferences.getStringList(_searchesKey) ?? const [];
      if (_ref.read(autoplayLearningProvider) case final learning?) {
        data['learning'] = await learning.backup();
      }
    }
    final extensions = _ref.read(extensionControllerProvider.notifier);
    if (parts.contains(BackupPart.downloads)) {
      data['downloads'] = DownloadHistory.encode(
        _ref.read(extensionControllerProvider).downloadQueue,
      );
    }
    if (parts.contains(BackupPart.extensions)) {
      data['extensions'] = await extensions.backup(secrets: secrets);
    }
    if (parts.contains(BackupPart.profile)) {
      final profile = _ref.read(userProfileProvider);
      final photo = profile.photoPath == null ? null : File(profile.photoPath!);
      data['profile'] = {
        'name': profile.name,
        'photo': photo != null && await photo.exists()
            ? base64Encode(await photo.readAsBytes())
            : null,
        'shape': profile.shape,
      };
    }
    return utf8.encode(jsonEncode(data));
  }

  /// The pictures the user gave to playlists, by name, and to the favourites.
  Future<Map<String, Object?>> _covers() async {
    Future<String?> picture(String? path) async {
      final file = path == null ? null : File(path);
      return file != null && await file.exists()
          ? base64Encode(await file.readAsBytes())
          : null;
    }

    final playlists = await _ref.read(libraryRepositoryProvider).playlists();
    return {
      'favourites': await picture(_ref.read(favouritesCoverProvider)),
      'playlists': {
        for (final playlist in playlists)
          playlist.name: ?await picture(playlist.coverPath),
      },
    };
  }

  /// A cover chosen here stays.
  Future<void> _restoreCovers(Map<String, Object?> covers) async {
    final store = _ref.read(coverStoreProvider);
    final repository = _ref.read(libraryRepositoryProvider);
    if (covers['favourites'] case final String picture
        when _ref.read(favouritesCoverProvider) == null) {
      _ref
          .read(favouritesCoverProvider.notifier)
          .set(await store.keep(base64Decode(picture)));
    }
    if (covers['playlists'] case final Map<String, Object?> pictures) {
      for (final playlist in await repository.playlists()) {
        if (pictures[playlist.name] case final String picture
            when playlist.coverPath == null) {
          await repository.setPlaylistCover(
            playlist.id,
            await store.keep(base64Decode(picture)),
          );
        }
      }
    }
  }

  /// Which parts the backup in [bytes] has. Throws [NotABackupException].
  static ({Map<String, Object?> data, Set<BackupPart> parts}) read(
    Uint8List bytes,
  ) {
    final Object? json;
    try {
      json = jsonDecode(utf8.decode(bytes));
    } on FormatException {
      throw const NotABackupException();
    }
    if (json case {'type': _app, 'version': final int version}
        when version <= _version) {
      final data = json as Map<String, Object?>;
      final library = data['library'];
      return (
        data: data,
        parts: {
          if (data['settings'] is Map) BackupPart.settings,
          if (library is Map && library['playlists'] is List)
            BackupPart.collections,
          if (library is Map && library['plays'] is List) BackupPart.history,
          if (data['profile'] is Map) BackupPart.profile,
          if (data['downloads'] is List) BackupPart.downloads,
          if (data['extensions'] is List) BackupPart.extensions,
        },
      );
    }
    throw const NotABackupException();
  }

  /// Brings back everything in [data]. Its downloads are added to the ones
  /// here, or take their place with [replaceDownloads].
  Future<RestoreResult> restore(
    Map<String, Object?> data, {
    bool replaceDownloads = false,
  }) async {
    final preferences = _preferences;
    var missing = 0;
    if (data['library'] case final Map<String, Object?> library) {
      final restored = await _ref
          .read(libraryRepositoryProvider)
          .importLibrary(library);
      missing = restored.missing;
      _ref.invalidate(listeningDaysProvider);
      final offsets = _ref.read(lyricsOffsetProvider.notifier);
      restored.lyricsOffsets.forEach(offsets.set);
    }
    // Until 2.4.1 it was with the settings.
    if (data['wishlist'] ?? (data['settings'] as Map?)?[Wishlist.key]
        case final String wishlist) {
      await preferences.setString(Wishlist.key, wishlist);
      _ref.invalidate(wishlistProvider);
    }
    if (data['covers'] case final Map<String, Object?> covers) {
      await _restoreCovers(covers);
    }
    if (data['learning'] case final Map<String, Object?> learned) {
      await _ref.read(autoplayLearningProvider)?.restore(learned);
    }
    if (data['downloads'] case final List<Object?> downloads) {
      _ref
          .read(extensionControllerProvider.notifier)
          .restoreHistory(
            DownloadHistory.decode(downloads),
            replace: replaceDownloads,
          );
    }
    if (data['smartPlaylists'] case final List<Object?> playlists) {
      _ref
          .read(smartPlaylistsProvider.notifier)
          .restore(SmartPlaylists.decode(jsonEncode(playlists)));
    }
    if (data['homePins'] case final List<Object?> pins) {
      // A playlist has another number here, so it is known by its name.
      final playlists = await _ref.read(libraryRepositoryProvider).playlists();
      _ref.read(homePinsProvider.notifier).replace([
        for (final pin in HomePins.decode(pins))
          if (pin.kind != HomePinKind.playlist)
            pin
          else
            for (final playlist
                in playlists
                    .where((playlist) => playlist.name == pin.title)
                    .take(1))
              HomePin.playlist(playlist.id, playlist.name),
      ]);
    }
    if (data['settings'] case final Map<String, Object?> settings) {
      for (final key in _settingsKeys) {
        await _put(preferences, key, settings[key]);
      }
      _ref
        ..invalidate(settingsProvider)
        ..invalidate(lyricsSettingsProvider)
        ..invalidate(lyricsOutputOffsetsProvider)
        ..invalidate(equalizerProvider)
        ..invalidate(audioOutputProvider)
        ..invalidate(playbackOptionsProvider)
        ..invalidate(fineVolumeProvider)
        ..invalidate(trackOrderProvider)
        ..invalidate(libraryViewProvider)
        ..invalidate(tasteArtistsProvider)
        ..invalidate(selectedSearchProviderIdProvider)
        ..invalidate(extensionRepositoriesProvider);
      final handler = _ref.read(audioHandlerProvider);
      await handler.applyAudioOutput(AudioOutputSettings.load(preferences));
      await handler.applyOptions(PlaybackOptions.load(preferences));
      await handler.setFineVolume(
        (FineVolume.load(preferences) ?? 100) / 100,
      );
      // This finishes once a track is loaded, so it is not waited for.
      handler.applyEqualizer(EqualizerSettings.load(preferences)).ignore();
    }
    if (data['searches'] case final List<Object?> searches) {
      await preferences.setStringList(_searchesKey, [
        for (final search in searches.take(SearchHistory.limit))
          if (search is String) search,
      ]);
      _ref.invalidate(searchHistoryProvider);
    }
    if (data['profile'] case {'name': final String name}) {
      final {'photo': photo, 'shape': shape} = {
        'photo': null,
        'shape': null,
        ...data['profile']! as Map,
      };
      await _ref
          .read(userProfileProvider.notifier)
          .save(
            name: name,
            photo: photo is String ? await _picture(photo) : null,
            removePhoto: photo == null,
            shape: shape is String ? shape : null,
          );
    }
    final failed = switch (data['extensions']) {
      final List<Object?> extensions =>
        await _ref
            .read(extensionControllerProvider.notifier)
            .restore(extensions),
      _ => 0,
    };
    return (missingSongs: missing, failedExtensions: failed);
  }

  static Future<Uint8List?> _picture(String encoded) async {
    try {
      return await prepareProfilePhoto(base64Decode(encoded));
    } on Exception {
      return null;
    }
  }

  /// Stores [value], or goes back to the default without one. A value of
  /// another kind than the setting's own would stop the app from opening, so
  /// it is left out.
  static Future<void> _put(
    SharedPreferences preferences,
    String key,
    Object? value,
  ) async {
    switch ((_kinds[key], value)) {
      case (_, null):
        await preferences.remove(key);
      case (_Kind.flag, final bool value):
        await preferences.setBool(key, value);
      case (_Kind.whole, final int value):
        await preferences.setInt(key, value);
      case (_Kind.number, final num value):
        await preferences.setDouble(key, value.toDouble());
      case (null, final String value):
        await preferences.setString(key, value);
      case (_Kind.list, final List<Object?> value)
          when value.every((entry) => entry is String):
        await preferences.setStringList(key, value.cast());
    }
  }

  /// The settings that aren't text.
  static final _kinds = {
    for (final option in [
      ...LyricsSettings.all,
      ...LibraryOptions.all,
      ...DownloadOptions.all,
      holidaySnowOption,
    ])
      option.key: ?switch (option.initial) {
        bool() => _Kind.flag,
        int() => _Kind.whole,
        double() => _Kind.number,
        _ => null,
      },
    'performance_mode': _Kind.flag,
    'accent_from_cover': _Kind.flag,
    'lyrics_scale': _Kind.number,
    'fold_navigation_on_scroll': _Kind.flag,
    'wave_seek_bar': _Kind.flag,
    'full_screen_cover': _Kind.flag,
    FineVolume.key: _Kind.whole,
    'autoplay_randomness': _Kind.number,
    'pause_on_mute': _Kind.flag,
    'shuffle_when_empty': _Kind.flag,
    'skip_silence': _Kind.flag,
    'spatial_audio': _Kind.flag,
    'music_haptics': _Kind.flag,
    'music_haptics_sensitivity': _Kind.number,
    'music_haptics_strength': _Kind.number,
    'player_cover_size': _Kind.number,
    'player_cover_whole': _Kind.flag,
    'player_moving_background': _Kind.flag,
    'confirm_loud_volume': _Kind.flag,
    'loud_volume_level': _Kind.whole,
    'auto_hide_lyrics_controls': _Kind.flag,
    'keep_screen_on_lyrics': _Kind.flag,
    'navigation_glass_clarity': _Kind.number,
    'light_effects': _Kind.flag,
    'interface_scale': _Kind.number,
    'animation_speed': _Kind.number,
    'system_font': _Kind.flag,
    'hide_status_bar': _Kind.flag,
    'show_repo_tab': _Kind.flag,
    'check_for_updates': _Kind.flag,
    'full_liquid_glass': _Kind.flag,
    'glass_outlines': _Kind.flag,
    'force_blur': _Kind.flag,
    'hero_animations': _Kind.flag,
    'auto_update_extensions': _Kind.flag,
    'save_download_history': _Kind.flag,
    'preview_updates': _Kind.flag,
    'detailed_logging': _Kind.flag,
    'stop_when_cleared': _Kind.flag,
    'record_listening': _Kind.flag,
    'equalizer_enabled': _Kind.flag,
    'equalizer_preamp': _Kind.number,
    'equalizer_saved': _Kind.list,
    'audio_output_rate': _Kind.whole,
    'external_player': _Kind.flag,
    'autoplay': _Kind.flag,
    'level_volume': _Kind.flag,
    'level_by_album': _Kind.flag,
    'level_preamp': _Kind.number,
    'level_boost': _Kind.flag,
    'playback_gain': _Kind.number,
    'queue_no_duplicates': _Kind.flag,
    'queue_locked': _Kind.flag,
    'autoplay_learning': _Kind.flag,
    'song_analysis': _Kind.flag,
    'song_analysis_only_charging': _Kind.flag,
    'playback_speed': _Kind.number,
    'playback_keep_pitch': _Kind.flag,
    'playback_pitch': _Kind.number,
    'library_sort_ascending': _Kind.flag,
    'selected_taste_artists': _Kind.list,
    'taste_artists_prompted': _Kind.flag,
    ExtensionRepositories.key: _Kind.list,
  };

  /// Lets the user save [bytes] where they like. False if they backed out.
  Future<bool> save(Uint8List bytes) async {
    final now = DateTime.now();
    String two(int n) => '$n'.padLeft(2, '0');
    final saved = await FilePicker.saveFile(
      fileName:
          'NocTune-backup-${now.year}-${two(now.month)}-${two(now.day)}.json',
      bytes: bytes,
      mimeType: 'application/json',
      type: FileType.custom,
      allowedExtensions: const ['json'],
    );
    return saved != null;
  }

  /// Lets the user pick a file. Null if they backed out.
  Future<Uint8List?> pick() async {
    // Some file apps don't know the kind of a .json file and would grey it
    // out, so any file can be picked and is checked when read.
    final picked = await FilePicker.pickFile();
    if (picked == null) return null;
    final bytes = await picked.readAsBytes();
    await FilePicker.clearTemporaryFiles();
    return bytes;
  }
}

enum _Kind { flag, whole, number, list }

final backupServiceProvider = Provider<BackupService>(BackupService.new);
