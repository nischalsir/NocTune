// From Mornye (lib/screens/settings/places/place_parts.dart and
// lib/utils/settings_search_catalog.dart), https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in lib/third_party/mornye. Changed for NocTune:
// its own pages and its own list of what they hold.

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/tr.dart';
import '../../../third_party/mornye/frame_boost.dart';
import '../../../third_party/mornye/material/settings_place.dart';
import '../../../third_party/mornye/seasonal_decoration.dart';
import '../../extensions/extensions_screen.dart';
import '../../home/recommended_page.dart';
import '../../playback/playback_options.dart';
import '../../startup/startup_prompts.dart';
import '../pages/about_page.dart';
import '../pages/app_page.dart';
import '../pages/appearance_page.dart';
import '../pages/backup_page.dart';
import '../pages/download_page.dart';
import '../pages/files_page.dart';
import '../pages/local_library_page.dart';
import '../pages/lock_player_page.dart';
import '../pages/lyrics_page.dart';
import '../pages/metadata_page.dart';
import '../pages/notifications_page.dart';
import '../pages/playback_page.dart';
import '../pages/storage_page.dart';
import '../settings_catalog.dart';

bool get _android => defaultTargetPlatform == TargetPlatform.android;

/// The parts [place] has on this device. An external player takes the parts
/// that only shape the app's own player with it.
List<SettingsPart> settingsPlaceParts(
  WidgetRef ref,
  SettingsPlace place, {
  bool watch = false,
}) {
  final player = playbackOptionsProvider.select((s) => !s.externalPlayer);
  final builtInPlayer = watch ? ref.watch(player) : ref.read(player);
  return [
    for (final part in place.parts)
      if (switch (part) {
        SettingsPart.lock => builtInPlayer && _android,
        SettingsPart.player ||
        SettingsPart.sound ||
        SettingsPart.upNext ||
        SettingsPart.output ||
        SettingsPart.reading ||
        SettingsPart.accounts => builtInPlayer,
        SettingsPart.controls ||
        SettingsPart.quality ||
        SettingsPart.extensions ||
        SettingsPart.files ||
        SettingsPart.tags ||
        SettingsPart.outside => _android,
        _ => true,
      })
        part,
  ];
}

/// The places that have something to set on this device, in their order.
List<SettingsPlace> settingsPlaces(WidgetRef ref, {bool watch = false}) => [
  for (final place in SettingsPlace.values)
    if (settingsPlaceParts(ref, place, watch: watch).isNotEmpty) place,
];

/// The page that has the options of [part]. Inside a place it gives them as a
/// sliver, and elsewhere it is a page of its own.
Widget settingsPartPage(SettingsPart part) => switch (part) {
  SettingsPart.theme ||
  SettingsPart.layout ||
  SettingsPart.text => const AppearancePage(),
  SettingsPart.player ||
  SettingsPart.sound ||
  SettingsPart.upNext ||
  SettingsPart.controls ||
  SettingsPart.output ||
  SettingsPart.accounts => const PlaybackPage(),
  SettingsPart.lock => const LockPlayerSettingsPage(),
  SettingsPart.reading ||
  SettingsPart.language ||
  SettingsPart.sources => const LyricsPage(),
  SettingsPart.folders => const LocalLibraryPage(),
  SettingsPart.quality => const DownloadPage(),
  SettingsPart.extensions => const ExtensionsScreen(),
  SettingsPart.files => const FilesPage(),
  SettingsPart.tags => const MetadataPage(),
  SettingsPart.storage => const StoragePage(),
  SettingsPart.general => const AppPage(),
  SettingsPart.outside => const NotificationsPage(),
  SettingsPart.backup => const BackupPage(),
  SettingsPart.about => const AboutPage(),
};

/// One option a search of Settings can find.
class SettingsSearchEntry {
  SettingsSearchEntry({
    required this.icon,
    required this.title,
    this.subtitle,
    this.keywords = const [],
    String? targetLabel,
  }) : targetLabel = targetLabel ?? title;

  final IconData icon;
  final String title;
  final String? subtitle;
  final List<String> keywords;

  /// The label of the row it leads to.
  final String targetLabel;

  // The same entry is searched once per keystroke.
  late final _searchText = SettingsSearchQuery.normalize([
    title,
    ?subtitle,
    ...keywords,
  ]);

  bool matches(SettingsSearchQuery query) => query.matches(_searchText);
}

/// The words of a search, each of which a result must hold.
class SettingsSearchQuery {
  SettingsSearchQuery(String value)
    : terms = value
          .trim()
          .toLowerCase()
          .split(RegExp(r'\s+'))
          .where((term) => term.isNotEmpty)
          .toList(growable: false);

  final List<String> terms;

  static String normalize(Iterable<String> values) =>
      values.join(' ').toLowerCase();

  bool matches(String normalizedText) => terms.every(normalizedText.contains);
}

/// Every option the pages of Settings hold, by the part that has it.
Map<SettingsPart, List<SettingsSearchEntry>> settingsPartEntries(
  WidgetRef ref,
) {
  final catalog = settingsCatalog(
    android: _android,
    updates: ref.read(updateServiceProvider).value?.isConfigured ?? false,
    recommendations: ref.read(hasRecommendationsProvider),
    performance: ref.read(frameBoostSupportedProvider),
  );
  final parts = <SettingsPart, List<SettingsSearchEntry>>{};
  final (theme, text, layout) = (
    {tr('Glass'), tr('Material')},
    {
      tr('Use system font'),
      tr('Hero animations'),
      tr('Animation speed'),
      tr('Performance mode'),
      tr('Custom font'),
      tr('Always use blur effects'),
      tr('Lighter effects'),
      tr('App Language'),
    },
    {
      tr('Interface size'),
      tr('Hide status bar'),
      tr('Library view'),
      tr('Recommended for you'),
      tr('Edit Home'),
    },
  );
  final playback = {
    SettingsPart.sound: {
      tr('Equalizer'),
      tr('Speed and pitch'),
      tr('Gain'),
      tr('Volume normalization'),
      tr('Fine player volume'),
      tr('Confirm loud volume'),
      tr('Music haptics'),
    },
    SettingsPart.upNext: {
      tr('Autoplay from your Library'),
      tr('Autoplay randomness'),
      tr('Personalized autoplay'),
      tr('Song analysis'),
      tr('No duplicates in queue'),
      tr('Lock queue'),
    },
    SettingsPart.controls: {
      tr('External player'),
      tr('Built-in player'),
      tr('Pause when muted'),
      tr('Play when headphones or a car connect'),
      tr('Shuffle Library when nothing is queued'),
      tr('Stop when cleared from recent apps'),
    },
    SettingsPart.output: {
      tr('Decoder'),
      tr('Output sample rate'),
      tr('Skip silence'),
      tr('Spatial audio'),
      tr('Dolby Atmos'),
    },
    SettingsPart.accounts: {
      tr('Libre.fm'),
      tr('ListenBrainz'),
      tr('Listening statistics'),
    },
  };
  final language = {
    tr('Romanize lyrics'),
    tr('Romanization as main line'),
    tr('AI Translation'),
  };
  final sources = {
    tr('Embed Lyrics'),
    tr('Lyrics Mode'),
    tr('Lyrics Provider Priority'),
    tr('Best timing first'),
    tr('Where lyrics come from'),
  };
  SettingsPart? partOf(Widget page, String label) => switch (page) {
    // The other rows of Color belong to the Glass look.
    AppearancePage() =>
      theme.contains(label)
          ? SettingsPart.theme
          : text.contains(label)
          ? SettingsPart.text
          : layout.contains(label)
          ? SettingsPart.layout
          : null,
    PlaybackPage() =>
      playback.entries
              .where((entry) => entry.value.contains(label))
              .firstOrNull
              ?.key ??
          SettingsPart.player,
    LyricsPage() =>
      language.contains(label)
          ? SettingsPart.language
          : sources.contains(label)
          ? SettingsPart.sources
          : SettingsPart.reading,
    _ =>
      SettingsPart.values
          .where(
            (part) => settingsPartPage(part).runtimeType == page.runtimeType,
          )
          .firstOrNull,
  };
  for (final destination in catalog.expand((group) => group)) {
    final page = destination.page();
    for (final label in destination.settings) {
      final part = partOf(page, label);
      if (part == null) continue;
      (parts[part] ??= []).add(
        SettingsSearchEntry(icon: destination.icon, title: label),
      );
    }
  }
  (parts[SettingsPart.theme] ??= []).addAll([
    SettingsSearchEntry(icon: Icons.contrast, title: tr('Theme')),
    SettingsSearchEntry(
      icon: Icons.wallpaper,
      title: tr('Dynamic color'),
      subtitle: tr('Use colors from your wallpaper'),
    ),
    SettingsSearchEntry(icon: Icons.contrast, title: tr('AMOLED dark')),
  ]);
  // Only this look has it, and only in its season.
  if (ref.read(holidaySeasonProvider)) {
    (parts[SettingsPart.layout] ??= []).add(
      SettingsSearchEntry(icon: Icons.ac_unit, title: tr('Holiday snow')),
    );
  }
  // The log is a page behind one row of About.
  (parts[SettingsPart.about] ??= []).add(
    SettingsSearchEntry(
      icon: Icons.article_outlined,
      title: tr('Logs'),
      keywords: const ['error', 'problem', 'debug'],
    ),
  );
  return parts;
}

/// What a part is called besides its name, for a search.
List<String> settingsPartKeywords(SettingsPart part) => switch (part) {
  SettingsPart.theme => const ['dark', 'light', 'amoled', 'color'],
  SettingsPart.layout => const ['grid', 'home'],
  SettingsPart.text => const ['font', 'animation'],
  SettingsPart.player => const ['now playing', 'cover'],
  SettingsPart.lock => const ['lock screen', 'always on', 'screensaver'],
  SettingsPart.sound => const ['audio', 'playback'],
  SettingsPart.upNext => const ['queue', 'autoplay'],
  SettingsPart.controls => const ['headphones'],
  SettingsPart.output => const ['decoder', 'sample rate'],
  SettingsPart.reading => const ['lrc', 'synced'],
  SettingsPart.language => const ['translation', 'romanization'],
  SettingsPart.sources => const ['provider'],
  SettingsPart.folders => const ['scan', 'local', 'duplicate'],
  SettingsPart.quality => const ['flac', 'concurrent', 'wifi', 'service'],
  SettingsPart.extensions => const ['plugin', 'provider', 'priority', 'store'],
  SettingsPart.files => const ['folder', 'filename', 'path'],
  SettingsPart.tags => const ['metadata', 'cover', 'artwork', 'isrc'],
  SettingsPart.storage => const ['cache', 'clear', 'space', 'temp'],
  SettingsPart.general => const ['update', 'channel', 'startup'],
  SettingsPart.outside => const ['notification', 'widget', 'alert'],
  SettingsPart.backup => const ['export', 'import', 'restore', 'json'],
  SettingsPart.accounts => const ['scrobble', 'last.fm'],
  SettingsPart.about => const ['version', 'license', 'support', 'log'],
};
