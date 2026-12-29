import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../app/providers.dart';
import '../audio_output/audio_output_controller.dart';
import '../audio_output/audio_output_settings.dart';
import '../equalizer/equalizer_controller.dart';
import '../equalizer/equalizer_settings.dart';
import '../extensions/extension_repositories.dart';
import '../home/home_pins.dart';
import '../home/taste_artists_shelf.dart';
import '../library/library_view.dart';
import '../library/smart_playlists.dart';
import '../library/wishlist.dart';
import '../lyrics/lyrics_offset.dart';
import '../playback/playback_options.dart';
import '../profile/user_profile.dart';
import '../rewind/rewind.dart';
import '../search/search_history.dart';
import '../search/search_screen.dart';
import 'settings_controller.dart';

/// What a backup can hold; each part is there or not by itself.
enum BackupPart {
  settings(
    'App settings',
    'Appearance, player, equaliser, audio output, lyrics and Home',
  ),
  collections(
    'Library collections',
    'Favourites, playlists and their rules, imported lyrics and their '
        'timing',
  ),
  history(
    'Listening history',
    'Every play, play counts, listening time and recent searches',
  ),
  profile('Profile', 'Your name and picture');

  const BackupPart(this.title, this.about);

  final String title;
  final String about;
}

/// The file picked isn't a backup of this app, or a newer app made it.
class NotABackupException implements Exception {
  const NotABackupException();
}

/// Writes what the user made of the app into one file, and reads it back.
/// Music files, covers and extensions, with whatever they are signed in to,
/// are never part of it.
class BackupService {
  BackupService(this._ref);

  final Ref _ref;

  static const _app = 'noctune-backup';
  static const _version = 1;

  /// The only preferences that go into a backup or are taken from one.
  static const _settingsKeys = [
    ...SettingsController.keys,
    'equalizer_enabled',
    'equalizer_curve',
    'equalizer_preamp',
    'equalizer_saved',
    'audio_decoder',
    'audio_output_rate',
    ...PlaybackOptions.keys,
    'library_sort',
    'library_sort_ascending',
    LibraryViewController.key,
    Wishlist.key,
    'selected_taste_artists',
    'taste_artists_prompted',
    kSelectedSearchProviderPrefKey,
    ExtensionRepositories.key,
  ];
  static const _searchesKey = 'search_history';
  static const _offsetPrefix = 'lyrics_offset_';

  SharedPreferences get _preferences => _ref.read(sharedPreferencesProvider);

  Future<Uint8List> write(Set<BackupPart> parts) async {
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
    }
    if (history) {
      data['searches'] = preferences.getStringList(_searchesKey) ?? const [];
    }
    if (parts.contains(BackupPart.profile)) {
      final profile = _ref.read(userProfileProvider);
      final photo = profile.photoPath == null ? null : File(profile.photoPath!);
      data['profile'] = {
        'name': profile.name,
        'photo': photo != null && await photo.exists()
            ? base64Encode(await photo.readAsBytes())
            : null,
      };
    }
    return utf8.encode(jsonEncode(data));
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
        },
      );
    }
    throw const NotABackupException();
  }

  /// Brings back everything in [data]. Resolves to how many of its songs
  /// aren't in this library.
  Future<int> restore(Map<String, Object?> data) async {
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
        ..invalidate(equalizerProvider)
        ..invalidate(audioOutputProvider)
        ..invalidate(playbackOptionsProvider)
        ..invalidate(trackOrderProvider)
        ..invalidate(libraryViewProvider)
        ..invalidate(tasteArtistsProvider)
        ..invalidate(selectedSearchProviderIdProvider)
        ..invalidate(extensionRepositoriesProvider);
      final handler = _ref.read(audioHandlerProvider);
      await handler.applyAudioOutput(AudioOutputSettings.load(preferences));
      await handler.applyOptions(PlaybackOptions.load(preferences));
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
      final photo = (data['profile']! as Map)['photo'];
      await _ref
          .read(userProfileProvider.notifier)
          .save(
            name: name,
            photo: photo is String ? await _picture(photo) : null,
            removePhoto: photo == null,
          );
    }
    return missing;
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
  static const _kinds = {
    'accent_from_cover': _Kind.flag,
    'lyrics_scale': _Kind.number,
    'fold_navigation_on_scroll': _Kind.flag,
    'wave_seek_bar': _Kind.flag,
    'full_screen_cover': _Kind.flag,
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
    'stop_when_cleared': _Kind.flag,
    'record_listening': _Kind.flag,
    'equalizer_enabled': _Kind.flag,
    'equalizer_preamp': _Kind.number,
    'equalizer_saved': _Kind.list,
    'audio_output_rate': _Kind.whole,
    'autoplay': _Kind.flag,
    'level_volume': _Kind.flag,
    'level_by_album': _Kind.flag,
    'level_preamp': _Kind.number,
    'level_boost': _Kind.flag,
    'playback_gain': _Kind.number,
    'queue_no_duplicates': _Kind.flag,
    'queue_locked': _Kind.flag,
    'auto_mix': _Kind.flag,
    'auto_mix_albums_straight': _Kind.flag,
    'autoplay_learning': _Kind.flag,
    'song_analysis': _Kind.flag,
    'song_analysis_only_charging': _Kind.flag,
    'auto_mix_duration': _Kind.whole,
    'auto_mix_speed': _Kind.number,
    'auto_mix_pitch': _Kind.number,
    'auto_mix_echo': _Kind.flag,
    'auto_mix_low_pass': _Kind.flag,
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
