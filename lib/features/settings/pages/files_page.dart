// From Mornye (lib/screens/settings/files_settings_page.dart,
// files_settings_page_reorganize.dart and files_settings_page_widgets.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune: a folder is a
// plain path, and by default songs stay in the app's own.

import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart'
    show CupertinoActivityIndicator, CupertinoIcons, CupertinoTextField;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../../core/app_log.dart';
import '../../../core/kept_options.dart';
import '../../../core/tr.dart';
import '../../../core/widgets/noc_dialog.dart';
import '../../../core/widgets/pill_button.dart';
import '../../../data/models/track.dart';
import '../../../third_party/mornye/action_button.dart';
import '../../../third_party/mornye/download_names.dart';
import '../../../third_party/mornye/glass_sheet.dart';
import '../../../third_party/mornye/material/look_icon.dart';
import '../../../third_party/mornye/settings_rows.dart';
import '../../../third_party/spotiflac/mornye_theme.dart';
import '../../extensions/download_finisher.dart';
import '../../extensions/download_options.dart';
import '../../extensions/download_reorganizer.dart';
import '../settings_page_frame.dart';
import 'kept_rows.dart';

/// Where downloads go and what they are called.
class FilesPage extends ConsumerStatefulWidget {
  const FilesPage({super.key});

  @override
  ConsumerState<FilesPage> createState() => _FilesPageState();
}

class _FilesPageState extends ConsumerState<FilesPage> {
  bool _filters = false;

  /// Whether nothing can be put in the chosen folder any more.
  bool _lost = false;

  /// While the songs are being looked at: a second tap starts nothing.
  bool _planning = false;

  KeptOptions get _options => ref.read(keptOptionsProvider);

  void _set<T extends Object>(KeptOption<T> option, T value) =>
      ref.read(keptOptionsProvider.notifier).set(option, value);

  @override
  void initState() {
    super.initState();
    unawaited(_look());
  }

  Future<void> _look() async {
    final folder = _options.of(DownloadOptions.folder);
    final lost = folder.isNotEmpty && !await canSaveIn(folder);
    if (mounted && lost != _lost) setState(() => _lost = lost);
  }

  Future<void> _chooseFolder(BuildContext context) async {
    final current = _options.of(DownloadOptions.folder);
    final chosen = await showSettingsChoices<String>(
      context,
      title: tr('Download Location'),
      selected: switch (current) {
        '' => 'own',
        kSharedDownloadFolder => 'shared',
        _ => 'other',
      },
      choices: [
        (
          value: 'own',
          icon: CupertinoIcons.folder,
          title: tr('Automatic folder'),
          subtitle: tr(
            'NocTune’s own storage. Other apps don’t see it, and it goes when '
            'NocTune is removed.',
          ),
        ),
        (
          value: 'shared',
          icon: CupertinoIcons.arrow_down_circle,
          title: tr('Download/NocTune'),
          subtitle: tr('Other apps see it, and it stays on the phone.'),
        ),
        (
          value: 'other',
          icon: CupertinoIcons.folder,
          title: tr('Choose a folder'),
          subtitle: tr('One inside Download or Documents'),
        ),
      ],
    );
    if (chosen == null || !context.mounted) return;
    switch (chosen) {
      case 'own':
        _set(DownloadOptions.folder, '');
        setState(() => _lost = false);
      case 'shared':
        await _use(context, kSharedDownloadFolder);
      default:
        await _pickFolder(context);
    }
  }

  Future<void> _pickFolder(BuildContext context) async {
    final picked = await FilePicker.getDirectoryPath();
    if (picked != null && context.mounted) await _use(context, picked);
  }

  Future<void> _use(BuildContext context, String folder) async {
    final can = folder != '/' && await canSaveIn(folder);
    if (can) {
      _set(DownloadOptions.folder, p.normalize(folder));
      if (mounted) setState(() => _lost = false);
    } else if (context.mounted) {
      showSettingsMessage(
        context,
        tr(
          'NocTune can’t save there. Choose a folder inside Download or '
          'Documents.',
        ),
      );
    }
  }

  Future<void> _edit(
    BuildContext context, {
    required KeptOption<String> option,
    required String title,
    required String description,
    bool folders = false,
  }) async {
    final theme = Theme.of(context);
    final text = await showMornyeGlassSheet<String>(
      context,
      builder: (context) => Theme(
        data: theme,
        child: Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: MornyeSheetFrame(
            title: title,
            child: _TemplateEditor(
              initial: _options.of(option),
              description: description,
              folders: folders,
            ),
          ),
        ),
      ),
    );
    if (text == null) return;
    _set(option, text);
    if (!folders) return;
    // It takes the place of the ready-made layouts.
    _set(DownloadOptions.folders, 'custom');
    _set(DownloadOptions.separateSingles, false);
  }

  Future<void> _reorganize(BuildContext context) async {
    if (_planning) return;
    final files = ref.read(downloadReorganizerProvider);
    if (files.busy) {
      showSettingsMessage(
        context,
        tr('Wait for active downloads to finish before reorganizing files'),
      );
      return;
    }
    setState(() => _planning = true);
    final ReorganizePlan plan;
    try {
      plan = await files.plan();
    } on Exception catch (error) {
      if (context.mounted) _failed(context, error);
      return;
    } finally {
      if (mounted) setState(() => _planning = false);
    }
    if (!context.mounted) return;
    if (plan.moves.isEmpty) {
      await showNocDialog<void>(
        context,
        builder: (context) => NocDialogCard(
          title: tr('Already Organized'),
          actions: [
            PillButton(
              label: tr('Done'),
              onTap: () => Navigator.of(context).pop(),
            ),
          ],
          children: [
            Text(
              [
                tr(
                  '{count, plural, =0{There are no songs in your download '
                  'folder to reorganize.} =1{The song in your download folder '
                  'already follows the current rules.} other{All {count} '
                  'songs in your download folder already follow the current '
                  'rules.}}',
                  {'count': plan.already},
                ),
                ..._notes(plan),
              ].join('\n\n'),
            ),
          ],
        ),
      );
      return;
    }
    final confirmed = await showNocDialog<bool>(
      context,
      builder: (context) => NocDialogCard(
        title: tr(
          'Reorganize {count} {count, plural, =1{file} other{files}}?',
          {'count': plan.moves.length},
        ),
        actions: [
          PillButton(
            label: tr('Move Files'),
            onTap: () => Navigator.of(context).pop(true),
          ),
          PillButton(
            label: tr('Cancel'),
            onTap: () => Navigator.of(context).pop(false),
          ),
        ],
        children: [_PlanSummary(plan: plan)],
      ),
    );
    if (confirmed == true && context.mounted) await _move(context, files, plan);
  }

  Future<void> _move(
    BuildContext context,
    DownloadReorganizer files,
    ReorganizePlan plan,
  ) async {
    final at = ValueNotifier<(int, Track)>((0, plan.moves.first.track));
    final navigator = Navigator.of(context, rootNavigator: true);
    var stopped = false;
    Route<void>? route;
    unawaited(
      showNocDialog<void>(
        context,
        dismissible: false,
        builder: (context) {
          route ??= ModalRoute.of(context);
          return PopScope(
            canPop: false,
            child: NocDialogCard(
              title: tr('Moving files'),
              actions: [
                PillButton(label: tr('Stop'), onTap: () => stopped = true),
              ],
              children: [
                ValueListenableBuilder(
                  valueListenable: at,
                  builder: (context, value, _) => Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        value.$2.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text('${value.$1 + 1} / ${plan.moves.length}'),
                      const SizedBox(height: 12),
                      LinearProgressIndicator(
                        value: value.$1 / plan.moves.length,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
    ReorganizeResult? result;
    Object? problem;
    try {
      result = await files.apply(
        plan,
        cancelled: () => stopped,
        onProgress: (done, track) => at.value = (done, track),
      );
    } on Exception catch (error) {
      problem = error;
    }
    if (route case final route? when route.isActive) {
      navigator.removeRoute(route);
    }
    if (!context.mounted) return;
    if (result == null) return _failed(context, problem!);
    final values = {
      'moved': result.moved,
      'total': plan.moves.length,
      'failed': result.failed,
    };
    final message = result.cancelled
        ? tr(
            'Stopped after moving {moved} of {total} {total, plural, '
            '=1{file} other{files}}{failed, plural, =0{} other{ · {failed} '
            'failed}}',
            values,
          )
        : result.failed == 0
        ? tr(
            'Moved {moved} of {total} {total, plural, =1{file} '
            'other{files}}',
            values,
          )
        : tr(
            'Moved {moved} of {total} {total, plural, =1{file} '
            'other{files}} · {failed} failed',
            values,
          );
    showSettingsMessage(
      context,
      result.reason == null ? message : '$message\n${result.reason}',
    );
  }

  void _failed(BuildContext context, Object error) {
    AppLog.instance.error('Files', 'Reorganizing stopped: $error');
    showSettingsMessage(
      context,
      tr("Couldn't reorganize your files: {error}", {'error': error}),
    );
  }

  @override
  Widget build(BuildContext context) {
    final options = ref.watch(keptOptionsProvider);
    final folder = options.of(DownloadOptions.folder);
    final separate = options.of(DownloadOptions.separateSingles);
    final organization = options.of(DownloadOptions.folders);
    final primary = options.of(DownloadOptions.primaryArtist);
    final lead = options.of(DownloadOptions.leadAlbumArtist);
    final cover = options.of(DownloadOptions.folderCover);
    final track = '${tr('Track')}.flac';
    return SettingsPageFrame(
      title: tr('Files & Folders'),
      children: [
        SettingsSectionHeader(tr('Download Location')),
        SettingsGroup(
          children: [
            SettingsRowLabel(
              label: tr('Download Directory'),
              child: Builder(
                builder: (context) => SettingsItem(
                  title: tr('Download Directory'),
                  subtitle: folder.isEmpty
                      ? tr('Automatic folder')
                      : folder.replaceFirst('/storage/emulated/0/', ''),
                  onTap: () => _chooseFolder(context),
                ),
              ),
            ),
          ],
        ),
        SettingsReveal(
          visible: _lost,
          child: Builder(
            builder: (context) => SettingsInfoCard(
              icon: CupertinoIcons.exclamationmark_triangle,
              tone: SettingsInfoTone.error,
              title: tr('Download folder access lost'),
              message: tr(
                'Until you re-select the folder, NocTune keeps downloads in '
                'its own.',
              ),
              action: MornyeActionButton(
                kind: MornyeActionKind.tonal,
                label: tr('Re-select folder'),
                onPressed: () => _pickFolder(context),
              ),
            ),
          ),
        ),
        SettingsSectionHeader(tr('File Settings')),
        SettingsGroup(
          children: [
            SettingsRowLabel(
              label: tr('Filename Format'),
              child: Builder(
                builder: (context) => SettingsItem(
                  title: tr('Filename Format'),
                  subtitle: options.of(DownloadOptions.fileName),
                  onTap: () => _edit(
                    context,
                    option: DownloadOptions.fileName,
                    title: tr('Filename Format'),
                    description: tr(
                      'Use {artist}, {title}, {album}, {track}, {year}, {date}, '
                      '{disc} as placeholders.',
                    ),
                  ),
                ),
              ),
            ),
            SettingsRowLabel(
              label: tr('Single Filename Format'),
              child: Builder(
                builder: (context) => SettingsItem(
                  title: tr('Single Filename Format'),
                  subtitle: options.of(DownloadOptions.singleFileName),
                  onTap: () => _edit(
                    context,
                    option: DownloadOptions.singleFileName,
                    title: tr('Single Filename Format'),
                    description: tr(
                      'Filename pattern for singles and EPs. Uses the same tags '
                      'as the album format.',
                    ),
                  ),
                ),
              ),
            ),
            _found(
              [if (!cover) tr('Album Cover File Size')],
              KeptSwitchItem(
                option: DownloadOptions.folderCover,
                title: tr('Save Album Covers'),
                subtitle: tr(
                  "Adds the album's cover to its folder as folder.jpg, for "
                  'albums that have their own folder',
                ),
              ),
            ),
            SettingsReveal(
              visible: cover,
              child: KeptChoiceItem(
                option: DownloadOptions.folderCoverSize,
                title: tr('Album Cover File Size'),
                choices: coverSizeChoices(),
              ),
            ),
          ],
        ),
        SettingsSectionHeader(tr('Folder Organization')),
        SettingsGroup(
          children: [
            _found(
              [
                separate
                    ? tr('Folder Organization')
                    : tr('Album Folder Structure'),
              ],
              KeptSwitchItem(
                option: DownloadOptions.separateSingles,
                title: tr('Separate Singles Folder'),
                subtitle: separate
                    ? tr('Singles and EPs saved in a separate folder')
                    : tr('Singles and albums saved in the same folder'),
              ),
            ),
            SettingsRowLabel(
              label: tr('Custom Folder Structure'),
              child: Builder(
                builder: (context) => SettingsItem(
                  title: tr('Custom Folder Structure'),
                  subtitle: !separate && organization == 'custom'
                      ? options.of(DownloadOptions.folderTemplate)
                      : _customDescription,
                  onTap: () => _edit(
                    context,
                    option: DownloadOptions.folderTemplate,
                    title: tr('Custom Folder Structure'),
                    description: _customDescription,
                    folders: true,
                  ),
                ),
              ),
            ),
            SettingsReveal(
              visible: separate,
              child: KeptChoiceItem(
                option: DownloadOptions.albumFolders,
                title: tr('Album Folder Structure'),
                subtitle: _albumLayouts
                    .where(
                      (it) => it.$1 == options.of(DownloadOptions.albumFolders),
                    )
                    .map((it) => tr(it.$4))
                    .firstOrNull,
                choices: [
                  for (final (value, icon, title, example) in _albumLayouts)
                    (
                      value: value,
                      icon: icon,
                      title: tr(title),
                      subtitle: tr(example),
                    ),
                ],
              ),
            ),
            SettingsReveal(
              visible: !separate,
              child: KeptChoiceItem(
                option: DownloadOptions.folders,
                title: tr('Folder Organization'),
                subtitle: organization == 'custom'
                    ? tr('Custom template')
                    : null,
                choices: [
                  for (final (value, icon, title, about, path) in [
                    (
                      'none',
                      CupertinoIcons.folder,
                      tr('No organization'),
                      tr('All files in download folder'),
                      '',
                    ),
                    (
                      'playlist',
                      CupertinoIcons.music_note_list,
                      tr('By Playlist'),
                      tr('Separate folder for each playlist'),
                      '${tr('Playlist Name')}/',
                    ),
                    (
                      'artist',
                      CupertinoIcons.person,
                      tr('By Artist'),
                      tr('Separate folder for each artist'),
                      '${tr('Artist Name')}/',
                    ),
                    (
                      'album',
                      CupertinoIcons.square_stack,
                      tr('By Album'),
                      tr('Separate folder for each album'),
                      '${tr('Album Name')}/',
                    ),
                    (
                      'artist_album',
                      CupertinoIcons.folder_badge_plus,
                      tr('Artist/Album'),
                      tr('Nested folders for artist and album'),
                      '${tr('Artist Name')}/${tr('Album Name')}/',
                    ),
                  ])
                    (
                      value: value,
                      icon: icon,
                      title: tr(title),
                      subtitle: tr('{tr}\nNocTune/{path}{track}', {
                        'tr': tr(about),
                        'path': path,
                        'track': track,
                      }),
                    ),
                ],
              ),
            ),
            KeptSwitchItem(
              option: DownloadOptions.playlistFolder,
              title: tr('Playlist Source Folder'),
              subtitle: !separate && organization == 'playlist'
                  ? tr('Handled by folder organization setting')
                  : options.of(DownloadOptions.playlistFolder)
                  ? tr('A subfolder is created for each playlist')
                  : tr('All songs saved directly to download folder'),
            ),
            KeptSwitchItem(
              option: DownloadOptions.albumArtist,
              title: tr('Use Album Artist for folders'),
              subtitle: options.of(DownloadOptions.albumArtist)
                  ? tr('Folder named after Album Artist tag')
                  : tr('Folder named after Track Artist tag'),
            ),
            _found(
              [
                if (!_filters) ...[
                  tr('Primary artist only for folders'),
                  tr('Filter Contributing Artists'),
                ],
              ],
              SettingsItem(
                title: tr('Artist Name Filters'),
                subtitle: [
                  primary ? tr('Primary only: On') : tr('Primary only: Off'),
                  lead
                      ? tr('Album Artist metadata: Primary only')
                      : tr('Album Artist metadata: Full'),
                ].join(' | '),
                trailing: LookIcon(
                  _filters
                      ? CupertinoIcons.chevron_up
                      : CupertinoIcons.chevron_down,
                  size: 18,
                ),
                showChevron: false,
                onTap: () => setState(() => _filters = !_filters),
              ),
            ),
            SettingsReveal(
              visible: _filters,
              child: KeptSwitchItem(
                option: DownloadOptions.primaryArtist,
                title: tr('Primary artist only for folders'),
                subtitle: primary
                    ? tr(
                        'Featured artists removed from folder name (e.g. '
                        'Justin Bieber, Quavo → Justin Bieber)',
                      )
                    : tr('Full artist string used for folder name'),
              ),
            ),
            SettingsReveal(
              visible: _filters,
              child: KeptSwitchItem(
                option: DownloadOptions.leadAlbumArtist,
                title: tr('Filter Contributing Artists'),
                subtitle: lead
                    ? tr(
                        'Contributing artists removed from Album Artist '
                        'folder name',
                      )
                    : tr('Full Album Artist string used'),
              ),
            ),
          ],
        ),
        SettingsSectionHeader(tr('Existing Files')),
        SettingsGroup(
          children: [
            SettingsRowLabel(
              label: tr('Apply Rules to Existing Files'),
              child: Builder(
                builder: (context) => SettingsItem(
                  title: tr('Apply Rules to Existing Files'),
                  subtitle: _planning
                      ? tr('Checking your files…')
                      : tr(
                          'Move and rename downloads and Local Library files in '
                          'your download folder so they follow the folder and '
                          'filename rules above',
                        ),
                  trailing: _planning
                      ? const CupertinoActivityIndicator()
                      : null,
                  onTap: () => _reorganize(context),
                ),
              ),
            ),
            KeptSwitchItem(
              option: DownloadOptions.removeEmpty,
              title: tr('Remove Empty Folders'),
              subtitle: tr(
                'When you delete the last song in an album or artist folder, '
                'delete the folder too',
              ),
            ),
          ],
        ),
      ],
    );
  }

  static String get _customDescription => tr(
    'Use naming tags and / for subfolders. Saving replaces the preset album '
    'and singles layout. Empty folder names use Unknown.',
  );

  /// [child], also found by a search for the rows it brings, [labels].
  static Widget _found(List<String> labels, Widget child) => labels.fold(
    child,
    (child, label) => SettingsSearchTarget(label: label, child: child),
  );
}

const _albumLayouts = [
  (
    'artist_album',
    CupertinoIcons.folder,
    'Artist / Album',
    'Albums/Artist Name/Album Name/',
  ),
  (
    'artist_year_album',
    CupertinoIcons.calendar,
    'Artist / [Year] Album',
    'Albums/Artist Name/[2005] Album Name/',
  ),
  (
    'album_only',
    CupertinoIcons.square_stack,
    'Album Only',
    'Albums/Album Name/',
  ),
  (
    'year_album',
    CupertinoIcons.calendar,
    '[Year] Album',
    'Albums/[2005] Album Name/',
  ),
  (
    'artist_album_singles',
    Icons.person_outlined,
    'Artist / Album + Singles',
    'Artist/Album/ and Artist/Singles/',
  ),
  (
    'artist_album_flat',
    Icons.person_outline_outlined,
    'Artist / Album (Singles flat)',
    'Artist/Album/ and Artist/song.flac',
  ),
];

/// What is said about the songs that are left alone.
List<String> _notes(ReorganizePlan plan) => [
  if (plan.outside > 0)
    tr(
      '{count} {count, plural, =1{song is} other{songs are}} stored outside '
      'the current download folder and will be left alone.',
      {'count': plan.outside},
    ),
  if (plan.missing > 0)
    tr(
      '{count} {count, plural, =1{file} other{files}} could not be found and '
      'will be skipped.',
      {'count': plan.missing},
    ),
  if (plan.untagged > 0)
    tr(
      '{count} {count, plural, =1{file has} other{files have}} no artist tag '
      'and will be left alone.',
      {'count': plan.untagged},
    ),
];

/// Some of the moves and what to know about the rest.
class _PlanSummary extends StatelessWidget {
  const _PlanSummary({required this.plan});

  final ReorganizePlan plan;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final path = theme.textTheme.bodySmall?.copyWith(
      fontFamily: 'monospace',
      color: colors.onSurfaceVariant,
    );
    final examples = plan.moves.take(3).toList();
    String short(String file) => p.relative(file, from: plan.root);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          tr(
            'These songs will be moved or renamed to match your current Files '
            'settings, using their tags. Lyrics (.lrc) files next to them '
            'move too, and folders left empty are removed.',
          ),
        ),
        const SizedBox(height: 16),
        Text(tr('For example:'), style: theme.textTheme.labelLarge),
        for (final move in examples) ...[
          const SizedBox(height: 8),
          Text(short(move.track.uri), style: path),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Mirrors in right-to-left layouts, unlike a text arrow.
              LookIcon(
                CupertinoIcons.arrow_right,
                size: MediaQuery.textScalerOf(context).scale(12),
                color: colors.primary,
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  short(move.target),
                  style: path?.copyWith(color: colors.primary),
                ),
              ),
            ],
          ),
        ],
        if (plan.moves.length > examples.length) ...[
          const SizedBox(height: 8),
          Text(
            tr('…and {count} more', {
              'count': plan.moves.length - examples.length,
            }),
            style: theme.textTheme.bodySmall,
          ),
        ],
        for (final note in [
          if (plan.already > 0)
            tr(
              '{count} {count, plural, =1{song already matches} other{songs '
              'already match}} and will stay where {count, plural, =1{it is} '
              'other{they are}}.',
              {'count': plan.already},
            ),
          ..._notes(plan),
          if (plan.keepsPlaylistFolders)
            tr(
              "Your folder rule uses the playlist name, which NocTune doesn't "
              'keep for past downloads, so files stay in their current folder '
              'and are only renamed.',
            ),
          if (plan.dropsPlaylistFolders)
            tr(
              "NocTune doesn't keep which playlist a past download came from, "
              'so songs inside playlist folders will be moved out of them.',
            ),
        ]) ...[
          const SizedBox(height: 12),
          Text(note, style: theme.textTheme.bodySmall),
        ],
      ],
    );
  }
}

/// Edits what files are called or, with [folders], where they go.
class _TemplateEditor extends StatefulWidget {
  const _TemplateEditor({
    required this.initial,
    required this.description,
    required this.folders,
  });

  final String initial, description;
  final bool folders;

  @override
  State<_TemplateEditor> createState() => _TemplateEditorState();
}

class _TemplateEditorState extends State<_TemplateEditor> {
  static const _example = NamedSong(
    title: 'Example Song',
    artist: 'Example Artist',
    album: 'Example Album',
    albumArtist: 'Example Artist',
    date: '2026-05-04',
    track: 3,
    disc: 1,
    playlist: 'Example Playlist',
    playlistPosition: 5,
    isrc: 'EXABC2600001',
    provider: 'example',
    providerId: '123',
    quality: 'LOSSLESS',
  );

  late final _controller = TextEditingController(text: widget.initial);
  late bool _advanced = _more.any(widget.initial.contains);

  List<String> get _tags => widget.folders ? kFolderTags : kFileNameTags;
  List<String> get _more =>
      widget.folders ? kMoreFolderTags : kMoreFileNameTags;

  @override
  void initState() {
    super.initState();
    _controller.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _insert(String tag) {
    final text = _controller.text;
    final selection = _controller.selection;
    final start = selection.start >= 0 ? selection.start : text.length;
    final end = selection.end >= 0 ? selection.end : text.length;
    var insertion = tag;
    if (start > 0 && !widget.folders) {
      final before = text.substring(0, start);
      if (!before.trim().endsWith('-')) {
        insertion = ' - $tag';
      } else if (!before.endsWith(' ')) {
        insertion = ' $tag';
      }
    }
    _controller.value = TextEditingValue(
      text: text.replaceRange(start, end, insertion),
      selection: TextSelection.collapsed(offset: start + insertion.length),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = _controller.text;
    final valid = widget.folders
        ? isFolderTemplate(text)
        : isFileNameTemplate(text);
    Widget chips(List<String> tags) => Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final tag in tags)
          MornyeChoiceChip(
            label: tag,
            selected: false,
            onSelected: () => _insert(tag),
          ),
      ],
    );
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            widget.description,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 16),
          CupertinoTextField(
            controller: _controller,
            autofocus: true,
            autocorrect: false,
            enableSuggestions: false,
            placeholder: widget.folders
                ? DownloadNaming.defaultTemplate
                : DownloadNaming.defaultFileName,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: MornyeTheme.controlFill(context),
              borderRadius: BorderRadius.circular(12),
            ),
            style: theme.textTheme.bodyLarge,
          ),
          const SizedBox(height: 12),
          if (!valid)
            Text(
              widget.folders
                  ? tr(
                      'Enter a relative folder path with supported tags. '
                      'Empty folders, . and .. are not allowed.',
                    )
                  : tr(
                      'Enter a filename using the tags below, spelled exactly '
                      'as shown.',
                    ),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            )
          else ...[
            Text(
              widget.folders ? tr('Example folder path') : tr('Preview'),
              style: theme.textTheme.titleSmall,
            ),
            const SizedBox(height: 4),
            Text(
              widget.folders
                  ? DownloadNaming(
                      folders: 'custom',
                      template: text,
                    ).foldersOf(_example).join('/')
                  : '${DownloadNaming(fileName: text).nameOf(_example)}.flac',
              style: theme.textTheme.bodyMedium,
            ),
          ],
          const SizedBox(height: 24),
          Text(
            tr('Tap to insert tag:'),
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 12),
          chips(_tags),
          const SizedBox(height: 12),
          SettingsGroup(
            margin: EdgeInsets.zero,
            children: [
              SettingsSwitchItem(
                title: tr('Show advanced tags'),
                subtitle: tr(
                  'Enable formatted tags for track padding and date patterns',
                ),
                value: _advanced,
                onChanged: (value) => setState(() => _advanced = value),
              ),
            ],
          ),
          SettingsReveal(
            visible: _advanced,
            child: Padding(
              padding: const EdgeInsets.only(top: 12),
              child: chips(_more),
            ),
          ),
          const SizedBox(height: 24),
          Row(
            children: [
              Expanded(
                child: MornyeActionButton(
                  kind: MornyeActionKind.tonal,
                  label: tr('Cancel'),
                  onPressed: () => Navigator.pop(context),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: MornyeActionButton(
                  label: tr('Save'),
                  onPressed: valid ? () => Navigator.pop(context, text) : null,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
