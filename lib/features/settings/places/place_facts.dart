// From Mornye (lib/screens/settings/places/place_facts.dart and
// pictures/picture_facts_provider.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune: its own settings,
// library and services.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart' show Brightness, Color, ThemeMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../../app/providers.dart';
import '../../../core/kept_options.dart';
import '../../../core/theme/app_look.dart';
import '../../../core/tr.dart';
import '../../../third_party/mornye/download_names.dart';
import '../../../third_party/mornye/lyrics/lyrics_translation_languages.dart';
import '../../../third_party/mornye/lyrics/lyrics_translation_provider.dart';
import '../../../third_party/mornye/material/material_look_theme.dart';
import '../../../third_party/mornye/material/picture_facts.dart';
import '../../../third_party/mornye/material/settings_place.dart';
import '../../audio_output/audio_output_controller.dart';
import '../../equalizer/equalizer_controller.dart';
import '../../equalizer/equalizer_settings.dart';
import '../../extensions/download_format_picker.dart';
import '../../extensions/download_options.dart';
import '../../extensions/extension_controller.dart';
import '../../library/collection_actions.dart' show songCount;
import '../../library/library_view.dart';
import '../../library/scan/scan_controller.dart';
import '../../lyrics/lyrics_providers.dart';
import '../../lyrics/lyrics_settings.dart';
import '../../playback/playback_options.dart';
import '../../../third_party/mornye/headphone_resume.dart';
import '../../playback/scrobbling.dart';
import '../../startup/startup_prompts.dart';
import '../auto_backup_controller.dart';
import '../settings_controller.dart';
import '../storage.dart';

/// The newest songs, one of an album, read again when the Library changes.
final pictureSongsProvider = FutureProvider.autoDispose<List<PictureSong>>((
  ref,
) async {
  ref.watch(recentlyAddedProvider);
  final tracks = await ref
      .watch(libraryRepositoryProvider)
      .recentlyAdded(limit: 80);
  final songs = <PictureSong>[];
  final albums = <(String, String)>{};
  for (final track in tracks) {
    final album = track.album ?? '';
    if (!albums.add((album, track.displayArtist))) continue;
    songs.add(
      PictureSong(
        title: track.title,
        artist: track.displayArtist,
        album: album,
      ),
    );
    if (songs.length == 16) break;
  }
  return songs;
});

/// Where a song goes and what it is called there, by the app's own rules.
PictureFiles _files(KeptOptions options, String extension) {
  final song = NamedSong(
    title: PictureFiles.title,
    artist: PictureFiles.artist,
    album: PictureFiles.album,
    albumArtist: PictureFiles.artist,
    date: '${DateTime.now().year}-01-01',
    track: 3,
    totalTracks: 10,
    disc: 1,
    playlist: PictureFiles.playlist,
    playlistPosition: 5,
    isrc: 'EXABC2600001',
    provider: 'example',
    providerId: '123',
    quality: 'LOSSLESS',
    albumType: 'album',
  );
  final naming = options.naming;
  final folders = naming.foldersOf(song);
  final root = options
      .of(DownloadOptions.folder)
      .split(RegExp(r'[/\\:]'))
      .where((part) => part.trim().isNotEmpty);
  return PictureFiles(
    folders: [root.isEmpty ? 'NocTune' : root.last, ...folders],
    name: '${naming.nameOf(song)}.$extension',
    folderCover:
        options.of(DownloadOptions.folderCover) &&
        folders.isNotEmpty &&
        folders.last.toLowerCase().contains(PictureFiles.album),
  );
}

final _accountsProvider = Provider.autoDispose<PictureAccounts>((ref) {
  final scrobbling = ref.watch(scrobblingProvider);
  void changed() => ref.invalidateSelf();
  scrobbling.changes.addListener(changed);
  ref.onDispose(() => scrobbling.changes.removeListener(changed));
  for (final service in scrobbling.services) {
    unawaited(service.initialize());
  }
  return (
    lastfm: scrobbling.lastfm.configured
        ? scrobbling.lastfm.connected && scrobbling.lastfm.enabled
        : null,
    librefm: scrobbling.librefm.connected && scrobbling.librefm.enabled,
    listenBrainz:
        scrobbling.listenBrainz.connected && scrobbling.listenBrainz.enabled,
  );
});

typedef _Download = ({
  PictureQuality quality,
  String format,
  String extension,
  int megabytes,
});

// Of a song of four minutes.
int _megabytesAt(int kbps) => math.max(1, (kbps * 240 / 8000).round());

/// What a download ends up as: the quality asked for, then the conversion.
_Download _downloadFormat(String quality, KeptOptions options) {
  final asked = quality.toLowerCase().replaceAll('_', '');
  final kbps = RegExp(r'(?<!\d)(64|96|128|160|192|256|320)(?!\d)')
      .firstMatch(asked)
      ?.group(1);
  final lossy =
      kbps != null ||
      const ['mp3', 'aac', 'm4a', 'opus', 'lossy'].any(asked.contains);
  final deep =
      !lossy && const ['hires', 'hi-res', 'master', '24'].any(asked.contains);

  _Download small(String format, String extension, int rate) => (
    quality: PictureQuality.small,
    format: format,
    extension: extension,
    megabytes: _megabytesAt(rate),
  );
  _Download full({required bool deep}) => (
    quality: deep ? PictureQuality.hiRes : PictureQuality.cd,
    format: 'FLAC ${deep ? 24 : 16}-bit',
    extension: 'flac',
    megabytes: deep ? 78 : 34,
  );

  if (options.of(DownloadOptions.convert)) {
    if (options.of(DownloadOptions.convertTo) == 'aac') {
      return small('AAC', 'm4a', options.of(DownloadOptions.convertBitrate));
    }
    if (!lossy) {
      return full(deep: deep && options.of(DownloadOptions.maxBits) != 16);
    }
  }
  if (lossy) {
    final rate = int.tryParse(kbps ?? '') ?? 320;
    if (asked.contains('opus')) return small('Opus', 'opus', rate);
    if (asked.contains('aac') || asked.contains('m4a')) {
      return small('AAC', 'm4a', rate);
    }
    return small('MP3', 'mp3', rate);
  }
  return full(deep: deep);
}

/// The gain of the equalizer at frequencies as far apart as they are heard.
List<double> _equalizerCurve(EqualizerSettings settings) {
  if (!settings.enabled) return const [];
  const count = PictureFacts.equalizerPoints;
  return [
    for (var i = 0; i < count; i++)
      (settings.curve.levelAt(40 * math.pow(400, i / (count - 1)).toDouble()) *
                  10)
              .roundToDouble() /
          10,
  ];
}

List<PictureSource> _downloadSources(
  ExtensionState state,
  KeptOptions options,
) {
  final chosen = downloadServiceOf(state, options)?.id;
  final passedOver = namesIn(options.of(DownloadOptions.noFallback));
  final providers = state.enabledDownloadExtensions;
  return [
    for (final extension in providers)
      if (extension.id == chosen)
        PictureSource(extension.id, extension.displayName),
    for (final extension in providers)
      if (extension.id != chosen && !passedOver.contains(extension.id))
        PictureSource(extension.id, extension.displayName),
  ];
}

/// How the app is set now, in words of its language.
final pictureFactsProvider = Provider.autoDispose<PictureFacts>((ref) {
  final settings = ref.watch(settingsProvider);
  final options = ref.watch(keptOptionsProvider);
  final playback = ref.watch(playbackOptionsProvider);
  final lyrics = ref.watch(lyricsSettingsProvider);
  final extensions = ref.watch(extensionControllerProvider);
  final backup = ref.watch(autoBackupProvider);
  final wallpaper = options.of(wallpaperColorsOption)
      ? ref.watch(wallpaperColorsProvider)
      : null;
  final service = downloadServiceOf(extensions, options);
  final quality = service == null ? null : downloadQualityOf(service, options);
  final download = _downloadFormat(
    quality == null ? '' : '${quality.id} ${quality.label}',
    options,
  );
  final outputRate = ref.watch(
    audioOutputProvider.select((output) => output.outputRateHz),
  );

  return PictureFacts(
    words: PictureWords.here(),
    songs: ref.watch(pictureSongsProvider).value ?? const [],
    songCount: ref.watch(
      libraryStatsProvider.select((stats) => stats.value?.trackCount),
    ),
    scanning: ref.watch(
      scanControllerProvider.select((scan) => scan is ScanRunning),
    ),
    themeMode: settings.themeMode,
    seed: Color(options.of(seedColorOption)),
    wallpaper: wallpaper == null
        ? null
        : (
            light: MaterialLookTheme.wallpaperScheme(
              Brightness.light,
              wallpaper.light,
            ),
            dark: MaterialLookTheme.wallpaperScheme(
              Brightness.dark,
              wallpaper.dark,
            ),
          ),
    pureBlack: options.of(pureBlackOption),
    softLight: options.of(softLightOption),
    libraryGrid: ref.watch(songsAsCoversProvider),
    interfaceScale: settings.interfaceScale,
    hideStatusBar: settings.hideStatusBar,
    animationSpeed: settings.animationSpeed,
    fullScreenCover: settings.fullScreenCover,
    coverSize: settings.coverSize,
    coverFade: .5 * settings.coverFade.reach,
    movingBackground: settings.movingBackground,
    equalizer: _equalizerCurve(ref.watch(equalizerProvider)),
    speed: playback.tempo.speed,
    pitch: playback.tempo.pitch,
    sameLoudness: playback.levelVolume,
    spatial: playback.spatialAudio,
    autoplay: playback.autoplay,
    headphonesResume: playback.headphoneResume != HeadphoneResume.off,
    haptics: playback.musicHaptics,
    sentRate: outputRate == 0 ? null : outputRate,
    lyricsScale: settings.lyricsScale,
    lyricsOffset: lyrics.lyricsOffsetMs / 1000,
    lyricLine: lyrics.playerShowLyricSnippet,
    lockScreenLyrics: lyrics.lockScreenLyrics,
    romanize: lyrics.lyricsRomanize,
    romanizedFirst: lyrics.lyricsRomanizedMainLine,
    translate: lyrics.lyricsAutoTranslate,
    translateTo: lyricsTranslationTargetFor(lyrics).code
        .split('-')
        .first
        .toLowerCase(),
    lyricsSources: [
      for (final source in ref.watch(lyricsProvidersInOrderProvider))
        if (source.enabled) PictureSource(source.id, source.name),
    ],
    quality: download.quality,
    format: download.format,
    songMegabytes: download.megabytes,
    downloadsAtOnce: options.of(DownloadOptions.atOnce),
    extensions: _downloadSources(extensions, options),
    fallback: options.of(DownloadOptions.fallback),
    files: _files(options, download.extension),
    writesTags: options.of(DownloadOptions.embed),
    tagCoverSize: options.of(DownloadOptions.coverSize),
    skippedTags: namesIn(options.of(DownloadOptions.leftOutTags)).toList(),
    startTab: settings.startupTab,
    extensionTab: settings.showRepoTab,
    outside: settings.outsideLook,
    lockPlayer: settings.lockPlayer,
    backupOn: backup.enabled,
    backupRunning: backup.running,
    backupFailed: backup.error != null,
    lastBackup: backup.lastSuccess,
    accounts: ref.watch(_accountsProvider),
    version: ref.watch(installedVersionProvider).value?.label ?? '',
  );
});

/// Measures what the app keeps, once the page that shows it has settled.
final placeStorageWantedProvider = NotifierProvider.autoDispose<_Wanted, bool>(
  _Wanted.new,
);

class _Wanted extends Notifier<bool> {
  @override
  bool build() => false;

  void ensure() => state = true;
}

/// How the app is set now, with the room it takes once that is measured.
final placedFactsProvider = Provider.autoDispose<PictureFacts>((ref) {
  final facts = ref.watch(pictureFactsProvider);
  if (!ref.watch(placeStorageWantedProvider)) return facts;
  final sizes = ref.watch(storageUseProvider).value;
  if (sizes == null) return facts;
  int bytes(CacheKind kind) => sizes[kind]?.bytes ?? 0;
  return facts.copyWith(
    storage: PictureStorage(
      temporary:
          bytes(CacheKind.app) +
          bytes(CacheKind.temporary) +
          bytes(CacheKind.feed),
      covers: bytes(CacheKind.pictures) + bytes(CacheKind.covers),
      analysis: bytes(CacheKind.analyses),
    ),
  );
});

/// The one line under the name of each place: how it is set now.
Map<SettingsPlace, String> watchPlaceFacts(WidgetRef ref) {
  final facts = ref.watch(placedFactsProvider);
  final external = ref.watch(
    playbackOptionsProvider.select((options) => options.externalPlayer),
  );
  final extensions = ref.watch(
    extensionControllerProvider.select((state) => state.extensions.length),
  );
  return {
    for (final place in SettingsPlace.values)
      place: _factOf(
        facts,
        place,
        externalPlayer: external,
        extensions: extensions,
      ),
  };
}

String _factOf(
  PictureFacts facts,
  SettingsPlace place, {
  required bool externalPlayer,
  required int extensions,
}) => switch (place) {
  SettingsPlace.appearance => [
    switch (facts.themeMode) {
      ThemeMode.system => tr('System'),
      ThemeMode.light => tr('Light'),
      ThemeMode.dark => tr('Dark'),
    },
    if (facts.wallpaper != null) tr('Wallpaper colors'),
  ].join(', '),
  SettingsPlace.layout => [
    facts.libraryGrid ? tr('Grid') : tr('List'),
    if (facts.interfaceScale != 1) '${(facts.interfaceScale * 100).round()}%',
  ].join(', '),
  SettingsPlace.player =>
    facts.movingBackground
        ? tr('Moving background')
        : facts.fullScreenCover
        ? tr('Full screen')
        : tr('Card'),
  SettingsPlace.playback =>
    externalPlayer
        ? tr('External player')
        : [tr('Gapless'), if (facts.autoplay) tr('Autoplay')].join(', '),
  SettingsPlace.sound => _listed([
    if (facts.equalizer.isNotEmpty) tr('Equalizer'),
    if (facts.speed != 1) '${_number(facts.speed)}x',
    if (facts.sameLoudness) tr('Volume normalization'),
  ], tr('Original')),
  SettingsPlace.lyrics =>
    facts.translate
        ? tr('Translated to {language}', {
            'language':
                lyricsTranslationLanguageFor(facts.translateTo)?.nativeName ??
                facts.translateTo,
          })
        : facts.romanize
        ? tr('Romanized')
        : tr('As sung'),
  SettingsPlace.library => switch (facts.songCount) {
    null || 0 => tr('No songs yet'),
    final count => songCount(count),
  },
  SettingsPlace.downloads => facts.format,
  SettingsPlace.files =>
    facts.files.name
        .replaceAll(PictureFiles.title, tr('Track'))
        .replaceAll(PictureFiles.artist, tr('Artist Name'))
        .replaceAll(PictureFiles.album, tr('Album Name')),
  SettingsPlace.extensions =>
    extensions == 1
        ? tr('1 extension')
        : tr('{count} extensions', {'count': extensions}),
  SettingsPlace.general => '${tr('Startup tab')}: ${facts.startTab.label}',
  // Measured once the page has settled.
  SettingsPlace.storage => switch (facts.storage) {
    null => '',
    final storage => tr('{size} can be cleared', {
      'size': formatBytes(
        storage.clearable.fold(0, (sum, bytes) => sum + bytes),
      ),
    }),
  },
  SettingsPlace.backup => switch (facts.lastBackup) {
    _ when facts.backupRunning => tr('Saving a backup now'),
    null => tr('No backup yet'),
    final time => DateFormat.yMMMd(dateLanguage).format(time.toLocal()),
  },
  SettingsPlace.accounts => _listed([
    if (facts.accounts.lastfm ?? false) 'Last.fm',
    if (facts.accounts.librefm) 'Libre.fm',
    if (facts.accounts.listenBrainz) 'ListenBrainz',
  ], tr('Not connected')),
  SettingsPlace.about => tr('Version {version}', {'version': facts.version}),
};

/// The first two of [on], or [otherwise] while nothing is.
String _listed(List<String> on, String otherwise) =>
    on.isEmpty ? otherwise : on.take(2).join(', ');

String _number(double value) => value
    .toStringAsFixed(2)
    .replaceFirst(RegExp(r'0+$'), '')
    .replaceFirst(RegExp(r'\.$'), '');
