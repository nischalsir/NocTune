import '../../core/kept_options.dart';
import '../../third_party/mornye/download_names.dart';

/// Where every app and computer finds downloads.
const kSharedDownloadFolder = '/storage/emulated/0/Download/NocTune';

/// What the listener chose about downloads: how they are fetched, where they
/// go and what is written into them.
abstract final class DownloadOptions {
  // ---- Fetching ----
  static const service = KeptOption('download_service', '');
  static const quality = KeptOption('download_quality', '');
  static const ask = KeptOption('download_ask', true);
  static const wifiOnly = KeptOption('download_wifi_only', false);
  static const atOnce = KeptOption('download_at_once', 3);
  static const background = KeptOption('download_background', true);
  static const fallback = KeptOption('download_fallback', false);

  /// The extensions that are not asked when a download fails, by id.
  static const noFallback = KeptOption('download_no_fallback', '');
  static const exportFailed = KeptOption('download_export_failed', false);
  static const searchTab = KeptOption('search_default_tab', 'all');

  // ---- Converting ----
  static const convert = KeptOption('download_convert', false);
  static const convertTo = KeptOption('download_convert_to', 'aac');
  static const convertBitrate = KeptOption('download_convert_kbps', 320);
  static const maxBits = KeptOption('download_max_bits', 0);
  static const maxRate = KeptOption('download_max_rate', 0);
  static const dither = KeptOption('download_dither', true);
  static const ditherHigh = KeptOption('download_dither_high', true);

  // ---- Files and folders ----

  /// Empty for NocTune's own folder.
  static const folder = KeptOption('download_folder', '');
  static const fileName = KeptOption(
    'download_file_name',
    DownloadNaming.defaultFileName,
  );
  static const singleFileName = KeptOption(
    'download_single_file_name',
    DownloadNaming.defaultFileName,
  );
  static const folderCover = KeptOption('download_folder_cover', false);
  static const folderCoverSize = KeptOption('download_folder_cover_size', 0);
  static const folders = KeptOption('download_folders', 'none');
  static const folderTemplate = KeptOption(
    'download_folder_template',
    DownloadNaming.defaultTemplate,
  );
  static const separateSingles = KeptOption('download_singles_apart', false);
  static const albumFolders = KeptOption(
    'download_album_folders',
    'artist_album',
  );
  static const playlistFolder = KeptOption('download_playlist_folder', false);
  static const albumArtist = KeptOption('download_folder_album_artist', true);
  static const primaryArtist = KeptOption(
    'download_folder_first_artist',
    false,
  );
  static const leadAlbumArtist = KeptOption(
    'download_folder_lead_album_artist',
    false,
  );
  static const removeEmpty = KeptOption('download_remove_empty', false);

  // ---- Tags ----

  /// Also read by MornyeExtensionRuntime.kt.
  static const embed = KeptOption('download_embed_tags', true);
  static const artistTags = KeptOption('download_artist_tags', 'joined');
  static const artistSeparator = KeptOption('download_separator_artist', '');
  static const albumArtistSeparator = KeptOption(
    'download_separator_album_artist',
    '',
  );
  static const composerSeparator = KeptOption(
    'download_separator_composer',
    '',
  );
  static const genreSeparator = KeptOption('download_separator_genre', '');
  static const coverSize = KeptOption('download_cover_size', 0);
  static const replayGain = KeptOption('download_replay_gain', false);

  /// The tags that are left out, by name.
  static const leftOutTags = KeptOption('download_left_out_tags', '');
  static const skipKnown = KeptOption('download_skip_known', false);
  static const keepQualities = KeptOption('download_keep_qualities', false);

  static const all = <KeptOption>[
    service,
    quality,
    ask,
    wifiOnly,
    atOnce,
    background,
    fallback,
    noFallback,
    exportFailed,
    searchTab,
    convert,
    convertTo,
    convertBitrate,
    maxBits,
    maxRate,
    dither,
    ditherHigh,
    folder,
    fileName,
    singleFileName,
    folderCover,
    folderCoverSize,
    folders,
    folderTemplate,
    separateSingles,
    albumFolders,
    playlistFolder,
    albumArtist,
    primaryArtist,
    leadAlbumArtist,
    removeEmpty,
    embed,
    artistTags,
    artistSeparator,
    albumArtistSeparator,
    composerSeparator,
    genreSeparator,
    coverSize,
    replayGain,
    leftOutTags,
    skipKnown,
    keepQualities,
  ];
}

/// The names in an option that keeps a list of them.
Set<String> namesIn(String list) => {
  for (final name in list.split(','))
    if (name.isNotEmpty) name,
};

extension DownloadChoices on KeptOptions {
  DownloadNaming get naming => DownloadNaming(
    fileName: of(DownloadOptions.fileName),
    singleFileName: of(DownloadOptions.singleFileName),
    folders: of(DownloadOptions.folders),
    template: of(DownloadOptions.folderTemplate),
    separateSingles: of(DownloadOptions.separateSingles),
    albumFolders: of(DownloadOptions.albumFolders),
    playlistFolder: of(DownloadOptions.playlistFolder),
    albumArtist: of(DownloadOptions.albumArtist),
    primaryArtist: of(DownloadOptions.primaryArtist),
    leadAlbumArtist: of(DownloadOptions.leadAlbumArtist),
  );
}
