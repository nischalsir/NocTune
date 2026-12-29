import 'package:flutter/material.dart';

import '../extensions/extensions_screen.dart';
import 'pages/about_page.dart';
import 'pages/app_page.dart';
import 'pages/appearance_page.dart';
import 'pages/backup_page.dart';
import 'pages/local_library_page.dart';
import 'pages/logs_page.dart';
import 'pages/lyrics_page.dart';
import 'pages/notifications_page.dart';
import 'pages/playback_page.dart';
import 'pages/storage_page.dart';

/// One page of Settings, and what the search can find on it.
class SettingsDestination {
  const SettingsDestination({
    required this.icon,
    required this.color,
    required this.title,
    required this.page,
    this.keywords = const [],
    this.settings = const [],
  });

  final IconData icon;
  final MaterialColor color;
  final String title;
  final Widget Function() page;

  /// Other words people look for the page by.
  final List<String> keywords;

  /// The labels of its rows, exactly as they are on the page.
  final List<String> settings;
}

/// What a search found: a page, or one of the settings on it.
typedef SettingsMatch = ({SettingsDestination page, String? setting});

/// The pages of Settings in their groups. What this device or build can't do
/// is left out.
List<List<SettingsDestination>> settingsCatalog({
  required bool android,
  required bool updates,
  required bool recommendations,
}) => [
  [
    SettingsDestination(
      icon: Icons.palette_outlined,
      color: Colors.purple,
      title: 'Appearance',
      page: AppearancePage.new,
      keywords: const ['color', 'dark mode', 'navigation bar', 'look'],
      settings: [
        'Match the cover art',
        'Accent colour',
        'Glass clarity',
        'Theme',
        'Interface size',
        'Use system font',
        'Lighter effects',
        'Animation speed',
        'Hide status bar',
        'Fold the navigation bar',
        if (recommendations) 'Recommended for you',
        'Edit Home',
      ],
    ),
    SettingsDestination(
      icon: Icons.play_circle_outline,
      color: Colors.indigo,
      title: 'Playback',
      page: PlaybackPage.new,
      keywords: const [
        'sound',
        'audio',
        'player',
        'equalizer',
        'history',
        'replaygain',
        'loudness',
        'normalization',
        'tempo',
      ],
      settings: [
        'Equaliser',
        if (android) ...['Decoder', 'Output sample rate'],
        'Speed and pitch',
        'Dolby Atmos',
        'Volume levelling',
        'Autoplay from your library',
        if (android) ...['AutoMix', 'Play when headphones or a car connect'],
        'Full screen cover',
        'Wave seek bar',
        if (android) 'Stop when cleared from recents',
        'Listening statistics',
      ],
    ),
    const SettingsDestination(
      icon: Icons.lyrics_outlined,
      color: Colors.cyan,
      title: 'Lyrics',
      page: LyricsPage.new,
      keywords: ['lrc', 'synced', 'words', 'font size'],
      settings: [
        'Lyrics text size',
        'Hide controls with lyrics',
        'Keep screen on with lyrics',
        'Where lyrics come from',
      ],
    ),
  ],
  [
    const SettingsDestination(
      icon: Icons.library_music_outlined,
      color: Colors.blue,
      title: 'Local library',
      page: LocalLibraryPage.new,
      keywords: ['scan', 'import', 'folders', 'songs'],
      settings: [
        'Scan by itself',
        'Rescan library',
        'Read every file again',
        'Add music files',
        'Find duplicates',
      ],
    ),
    if (android)
      const SettingsDestination(
        icon: Icons.extension_outlined,
        color: Colors.teal,
        title: 'Extensions',
        page: ExtensionsScreen.new,
        keywords: ['plugin', 'provider', 'repo', 'online', 'downloads'],
        settings: [
          'Provider Priority',
          'Search Provider',
          'Install Extension',
          'Extension Repo',
          'Repositories',
          'Install from an address',
          'Search this device',
          'Update extensions',
        ],
      ),
  ],
  [
    SettingsDestination(
      icon: Icons.tune_outlined,
      color: Colors.blueGrey,
      title: 'App',
      page: AppPage.new,
      keywords: const ['startup', 'privacy', 'internet', 'version'],
      settings: [
        'Open NocTune on',
        if (android) ...['Show the Repo tab', 'Home screen widget'],
        if (updates) ...['Look for updates at launch', 'Check for updates'],
        'Your data',
        'Network use',
      ],
    ),
    if (android)
      const SettingsDestination(
        icon: Icons.notifications_outlined,
        color: Colors.red,
        title: 'Notifications',
        page: NotificationsPage.new,
        keywords: ['lock screen', 'permission', 'shade'],
        settings: ['Playback notification'],
      ),
    const SettingsDestination(
      icon: Icons.storage_outlined,
      color: Colors.indigo,
      title: 'Storage & cache',
      page: StoragePage.new,
      keywords: ['clear', 'space', 'size'],
      settings: [
        'Cover art',
        'Audio analyses',
        'Temporary files',
        'Pictures in memory',
        'Search history',
        'Repair missing artwork',
        'Clean up unused pictures',
      ],
    ),
    SettingsDestination(
      icon: Icons.settings_backup_restore,
      color: Colors.teal,
      title: 'Backup & restore',
      page: BackupPage.new,
      keywords: const ['export', 'import', 'new phone'],
      settings: [
        'Create backup',
        'Restore backup',
        if (android) 'Back up automatically',
      ],
    ),
  ],
  [
    const SettingsDestination(
      icon: Icons.article_outlined,
      color: Colors.brown,
      title: 'Logs',
      page: LogsPage.new,
      keywords: ['error', 'problem', 'debug'],
    ),
    const SettingsDestination(
      icon: Icons.info_outline,
      color: Colors.grey,
      title: 'About',
      page: AboutPage.new,
      keywords: ['noctune', 'contact'],
      settings: [
        'Developer',
        'Instagram',
        'Email',
        'Source code',
        'Report a problem',
        'Version',
        'Open-source licences',
      ],
    ),
  ],
];

/// The pages and settings of [catalog] every word of [query] is found in,
/// each page before its settings.
List<SettingsMatch> searchSettings(
  List<List<SettingsDestination>> catalog,
  String query,
) {
  final words = query.toLowerCase().split(RegExp(r'\s+'))
    ..removeWhere((word) => word.isEmpty);
  bool has(String text) => words.every(text.toLowerCase().contains);
  return [
    if (words.isNotEmpty)
      for (final page in catalog.expand((group) => group)) ...[
        if (has([page.title, ...page.keywords].join(' ')))
          (page: page, setting: null),
        for (final setting in page.settings)
          if (has(setting)) (page: page, setting: setting),
      ],
  ];
}
