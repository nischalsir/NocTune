import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

import '../../core/tr.dart';
import '../extensions/extensions_screen.dart';
import 'pages/about_page.dart';
import 'pages/app_page.dart';
import 'pages/appearance_page.dart';
import 'pages/backup_page.dart';
import 'pages/download_page.dart';
import 'pages/files_page.dart';
import 'pages/local_library_page.dart';
import 'pages/lock_player_page.dart';
import 'pages/logs_page.dart';
import 'pages/lyrics_page.dart';
import 'pages/metadata_page.dart';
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
  required bool performance,
}) => [
  [
    SettingsDestination(
      icon: CupertinoIcons.paintbrush,
      color: Colors.purple,
      title: tr('Appearance'),
      page: AppearancePage.new,
      keywords: [
        'colour',
        tr('dark mode'),
        tr('navigation bar'),
        'look',
        'theme',
        tr('app icon'),
      ],
      settings: [
        tr('Glass'),
        tr('Material'),
        tr('Accent color'),
        tr('Match the cover art'),
        tr('Glass clarity'),
        tr('Full Liquid Glass'),
        tr('Glass outlines'),
        if (android) tr('Match the app color'),
        tr('Use system font'),
        tr('Hero animations'),
        tr('Animation speed'),
        if (performance) tr('Performance mode'),
        tr('Custom font'),
        tr('Always use blur effects'),
        tr('Lighter effects'),
        tr('App Language'),
        tr('Interface size'),
        tr('Hide status bar'),
        tr('Fold the navigation bar'),
        tr('Library view'),
        if (recommendations) tr('Recommended for you'),
        tr('Edit Home'),
      ],
    ),
    SettingsDestination(
      icon: CupertinoIcons.play_circle,
      color: Colors.indigo,
      title: tr('Playback'),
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
        if (android) ...[tr('External player'), tr('Built-in player')],
        tr('Equalizer'),
        tr('Speed and pitch'),
        tr('Gain'),
        tr('Volume normalization'),
        if (android) ...[
          tr('Fine player volume'),
          tr('Confirm loud volume'),
          tr('Music haptics'),
        ],
        tr('Autoplay from your Library'),
        tr('Autoplay randomness'),
        tr('Personalized autoplay'),
        if (android) tr('Song analysis'),
        tr('No duplicates in queue'),
        tr('Lock queue'),
        if (android) ...[
          tr('Pause when muted'),
          tr('Play when headphones or a car connect'),
          tr('Shuffle Library when nothing is queued'),
          tr('Stop when cleared from recent apps'),
        ],
        tr('Cover art'),
        tr('Full screen'),
        tr('Cover size'),
        tr('Cover fade'),
        tr('Whole cover'),
        tr('Moving background'),
        tr('Automatic fullscreen lyrics'),
        tr('Wave seek bar'),
        tr('Your own artwork'),
        tr('Track artwork folder'),
        if (android) ...[
          tr('Decoder'),
          tr('Output sample rate'),
          tr('Skip silence'),
          tr('Spatial audio'),
        ],
        tr('Dolby Atmos'),
        tr('Libre.fm'),
        tr('ListenBrainz'),
        tr('Listening statistics'),
      ],
    ),
    SettingsDestination(
      icon: CupertinoIcons.quote_bubble,
      color: Colors.cyan,
      title: tr('Lyrics'),
      page: LyricsPage.new,
      keywords: ['lrc', 'synced', 'words', tr('font size'), 'translate'],
      settings: [
        tr('Lyrics text size'),
        tr('Lyrics blur'),
        tr('Lyrics timing'),
        tr('Keep screen on while viewing lyrics'),
        tr('Hide controls with lyrics'),
        tr('Lyrics on lock screen'),
        tr('Preferred lyrics'),
        tr('Keep the song title'),
        tr('Also in the notification'),
        tr('Also in the widget'),
        tr('Lyric line in player'),
        tr('Translation in lyric line'),
        tr('Romanize lyrics'),
        tr('Romanization as main line'),
        tr('AI Translation'),
        tr('Embed Lyrics'),
        tr('Lyrics Mode'),
        tr('Lyrics Provider Priority'),
        tr('Best timing first'),
        tr('Where lyrics come from'),
      ],
    ),
  ],
  [
    SettingsDestination(
      icon: CupertinoIcons.music_note_list,
      color: Colors.blue,
      title: tr('Local Library'),
      page: LocalLibraryPage.new,
      keywords: const ['scan', 'import', 'folders', 'songs'],
      settings: [
        tr('Default view'),
        tr('Audio quality'),
        tr('Show file format in albums'),
        tr('Track duration in albums'),
        tr('Artist grouping'),
        tr('Swipe songs to queue'),
        tr('Tapping a song'),
        if (android) tr('Add library folder'),
        tr('Add music files'),
        tr('Review duplicates'),
        tr('Auto Scan'),
        tr('Scan Library'),
        tr('Force Full Scan'),
        if (android) ...[
          tr('Find artist pictures'),
          tr('Show Duplicate Indicator'),
          tr('Re-enrich All Songs'),
          tr('Find Missing Artwork'),
          tr('Find Moved Downloads'),
          tr('Cleanup Missing Files'),
        ],
        tr('Clear Library'),
      ],
    ),
  ],
  [
    if (android) ...[
      SettingsDestination(
        icon: CupertinoIcons.arrow_down_circle,
        color: Colors.green,
        title: tr('Download'),
        page: DownloadPage.new,
        keywords: ['service', 'quality', 'wifi', 'convert', 'fallback'],
        settings: [
          tr('Ask Before Download'),
          tr('Auto-convert after download'),
          tr('Output format'),
          tr('Maximum bit depth'),
          tr('Maximum sample rate'),
          tr('Smart Dither'),
          tr('Smart Dither type'),
          tr('Output quality'),
          tr('Download Network'),
          tr('Concurrent downloads'),
          tr('Native download worker'),
          tr('Primary Provider'),
          tr('Default Search Tab'),
          tr('Auto Fallback'),
          tr('Fallback Extensions'),
          tr('Auto-export failed downloads'),
        ],
      ),
      SettingsDestination(
        icon: CupertinoIcons.square_grid_2x2,
        color: Colors.teal,
        title: tr('Extensions'),
        page: ExtensionsScreen.new,
        keywords: ['plugin', 'provider', 'repo', 'online', 'downloads'],
        settings: [
          tr('Provider Priority'),
          tr('Search Provider'),
          tr('Install Extension'),
          tr('Extension Repo'),
          tr('Repositories'),
          tr('Install from an address'),
          tr('Search this device'),
          tr('Update extensions'),
        ],
      ),
      SettingsDestination(
        icon: CupertinoIcons.folder,
        color: Colors.orange,
        title: tr('Files & Folders'),
        page: FilesPage.new,
        keywords: ['location', 'filename', 'path', 'organize', 'rename'],
        settings: [
          tr('Download Directory'),
          tr('Filename Format'),
          tr('Single Filename Format'),
          tr('Save Album Covers'),
          tr('Album Cover File Size'),
          tr('Separate Singles Folder'),
          tr('Custom Folder Structure'),
          tr('Album Folder Structure'),
          tr('Folder Organization'),
          tr('Playlist Source Folder'),
          tr('Use Album Artist for folders'),
          tr('Artist Name Filters'),
          tr('Primary artist only for folders'),
          tr('Filter Contributing Artists'),
          tr('Apply Rules to Existing Files'),
          tr('Remove Empty Folders'),
        ],
      ),
      SettingsDestination(
        icon: CupertinoIcons.tag,
        color: Colors.amber,
        title: tr('Metadata'),
        page: MetadataPage.new,
        keywords: ['tags', 'cover', 'replaygain', 'duplicates'],
        settings: [
          tr('Embed Metadata'),
          tr('Artist Tag Mode'),
          tr('Metadata separators'),
          tr('Embedded Cover Size'),
          tr('ReplayGain'),
          tr('Comment'),
          tr('Genre'),
          tr('Composer'),
          tr('Label'),
          tr('Copyright'),
          tr('ISRC'),
          tr('UPC / Barcode'),
          tr('Metadata Provider Priority'),
          tr('Skip Duplicate Downloads'),
          tr('Allow different quality versions'),
        ],
      ),
    ],
  ],
  [
    SettingsDestination(
      icon: CupertinoIcons.slider_horizontal_3,
      color: Colors.blueGrey,
      title: tr('App'),
      page: AppPage.new,
      keywords: const ['startup', 'privacy', 'internet', 'version'],
      settings: [
        tr('Startup tab'),
        if (android) ...[
          tr('Extension Repo'),
          tr('Update extensions automatically'),
        ],
        if (updates) ...[
          tr('Check for Updates'),
          tr('Update Channel'),
          tr('Check for updates now'),
        ],
        if (android) ...[
          tr('Cleanup Orphaned Downloads'),
          tr('Clear Download History'),
          tr('Save download history'),
        ],
        tr('Detailed Logging'),
        tr('Your data'),
        tr('Network use'),
      ],
    ),
    if (android)
      SettingsDestination(
        icon: Icons.notifications_outlined,
        color: Colors.red,
        title: tr('Notifications and widgets'),
        page: NotificationsPage.new,
        keywords: [tr('home screen'), 'permission', 'shade'],
        settings: [
          tr('Cover shape'),
          tr('Colors of the covers'),
          tr('Covers in notifications'),
          tr('Count while downloading'),
          tr('Finished downloads'),
          tr('New songs in the Library'),
          tr('New versions of NocTune'),
          tr('Customize player widget'),
          tr('Customize downloads widget'),
          tr('Playback notification'),
        ],
      ),
    if (android)
      SettingsDestination(
        icon: CupertinoIcons.lock,
        color: Colors.indigo,
        title: tr('Lock screen'),
        page: LockPlayerSettingsPage.new,
        keywords: ['clock', 'lyrics', 'cover', 'unlock'],
        settings: [
          tr('Show on the lock screen'),
          tr('Look'),
          tr('Show while paused'),
          tr('Skip by swiping'),
        ],
      ),
    SettingsDestination(
      icon: CupertinoIcons.tray,
      color: Colors.indigo,
      title: tr('Storage & Cache'),
      page: StoragePage.new,
      keywords: ['clear', 'space', 'size'],
      settings: [
        tr('App cache directory'),
        tr('Temporary directory'),
        tr('Cover image cache'),
        tr('Library cover cache'),
        tr('Audio analysis cache'),
        tr('Home feed cache'),
        tr('Search history'),
        tr('Repair missing artwork'),
        tr('Cleanup unused data'),
      ],
    ),
    SettingsDestination(
      icon: CupertinoIcons.clock,
      color: Colors.teal,
      title: tr('Backup & Restore'),
      page: BackupPage.new,
      keywords: ['export', 'import', tr('new phone')],
      settings: [
        tr('App settings'),
        tr('Library collections'),
        tr('Create backup file'),
        tr('Choose backup file'),
        if (android) tr('Back up automatically'),
      ],
    ),
  ],
  [
    SettingsDestination(
      icon: CupertinoIcons.doc_text,
      color: Colors.brown,
      title: tr('Logs'),
      page: LogsPage.new,
      keywords: ['error', 'problem', 'debug'],
    ),
    SettingsDestination(
      icon: CupertinoIcons.info,
      color: Colors.grey,
      title: tr('About'),
      page: AboutPage.new,
      keywords: ['noctune', 'contact'],
      settings: [
        tr('Developer'),
        tr('Instagram'),
        tr('Email'),
        tr('Source code'),
        tr('Report a problem'),
        tr('Version'),
        tr('Open-source licences'),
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
