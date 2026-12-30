// The fields and their look are from Mornye
// (lib/screens/track_metadata_edit_sheet.dart,
// lib/widgets/metadata_text_field.dart), https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune:
// NocTune's own tag writer, a cover from a picture on the phone, and no
// looking up of tags or lyrics online.

import 'dart:io';
import 'dart:isolate';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons, CupertinoTextField;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/tags/tag_editor.dart';
import '../../core/theme/mornye_text_theme.dart';
import '../../core/tr.dart';
import '../../core/widgets/artwork.dart';
import '../../data/models/track.dart';
import '../../third_party/mornye/action_button.dart';
import '../../third_party/mornye/glass_sheet.dart';
import '../lyrics/lyrics_source.dart';
import '../settings/settings_actions.dart';
import 'cover_file.dart';
import 'scan/library_sources.dart';
import 'song_files.dart';

/// Lets the user change what [track]'s file says of the song.
Future<void> editSongInfo(
  BuildContext context,
  WidgetRef ref,
  Track track,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final container = ProviderScope.containerOf(context, listen: false);
  final Map<TagField, String> written;
  try {
    written = await readSongInfo(track.uri);
  } on Exception catch (error) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            error is TagException
                ? error.message
                : tr("This song's file can't be read."),
          ),
        ),
      );
    return;
  }
  if (!context.mounted) return;
  final saved = await showSongInfoSheet(
    context,
    track: track,
    written: written,
    files: container.read(songFilesProvider),
  );
  if (saved != true) return;
  container.invalidate(lyricsProvider);
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(tr('Song info saved'))));
}

/// The sheet with [track]'s info, of which the file has [written]. True once
/// changes are saved.
Future<bool?> showSongInfoSheet(
  BuildContext context, {
  required Track track,
  required Map<TagField, String> written,
  required SongFiles files,
}) {
  final theme = Theme.of(context);
  return showMornyeGlassSheet<bool>(
    context,
    builder: (_) => Theme(
      data: theme,
      child: MornyeType(
        child: MornyeScrollableSheet(
          builder: (context, controller) => MornyeSheetFrame(
            title: tr('Edit song info'),
            subtitle: track.fileName,
            child: SongInfoForm(
              track: track,
              written: written,
              files: files,
              controller: controller,
            ),
          ),
        ),
      ),
    ),
  );
}

/// The tags in the file at [path].
Future<Map<TagField, String>> readSongInfo(String path) =>
    Isolate.run(() => readTagFields(path));

const _labels = {
  TagField.title: 'Title',
  TagField.artist: 'Artist',
  TagField.album: 'Album',
  TagField.albumArtist: 'Album artist',
  TagField.year: 'Year',
  TagField.genre: 'Genre',
  TagField.trackNumber: 'Track no.',
  TagField.discNumber: 'Disc no.',
  TagField.composer: 'Composer',
  TagField.lyrics: 'Lyrics',
};

class SongInfoForm extends StatefulWidget {
  const SongInfoForm({
    super.key,
    required this.track,
    required this.written,
    required this.files,
    required this.controller,
  });

  final Track track;

  /// What the file says now.
  final Map<TagField, String> written;
  final SongFiles files;
  final ScrollController controller;

  @override
  State<SongInfoForm> createState() => _SongInfoFormState();
}

class _SongInfoFormState extends State<SongInfoForm> {
  /// What each field held at first: the number of a track without its total.
  late final _before = {
    for (final field in _labels.keys)
      field: switch (field) {
        TagField.trackNumber || TagField.discNumber =>
          (widget.written[field] ?? '').split('/').first.trim(),
        _ => widget.written[field] ?? '',
      },
  };
  late final _fields = {
    for (final MapEntry(:key, :value) in _before.entries)
      key: TextEditingController(text: value)..addListener(_changed),
  };

  /// The chosen picture; empty to have none, null to leave it.
  Uint8List? _cover;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    for (final field in _fields.values) {
      field.dispose();
    }
    super.dispose();
  }

  void _changed() => setState(() {});

  TagEdit get _edit => TagEdit(
    fields: {
      for (final MapEntry(:key, value: field) in _fields.entries)
        if (_clean(key, field.text) case final text when text != _before[key])
          key: text,
    },
    cover: _cover,
  );

  static String _clean(TagField field, String text) => switch (field) {
    TagField.trackNumber ||
    TagField.discNumber => '${int.tryParse(text.trim()) ?? ''}',
    _ => text.trim(),
  };

  bool get _changes => _edit.fields.isNotEmpty || _cover != null;

  Future<void> _pickCover() async {
    final picked = await FilePicker.pickFile(type: FileType.image);
    final path = picked?.path;
    if (path == null) return;
    // What tags can hold, and not so large that every player is slow with it.
    final small = '$path.small';
    Uint8List? picture;
    try {
      final shrunk = await shrinkArtworkOnPlatform(path, small);
      picture = await File(shrunk ? small : path).readAsBytes();
      if (shrunk) await File(small).delete();
    } on IOException {
      picture = null;
    }
    if (!mounted) return;
    final usable =
        picture != null &&
        picture.isNotEmpty &&
        pictureFormat(picture).extension != 'webp';
    setState(() {
      if (usable) _cover = picture;
      _error = usable ? null : tr("That picture can't be used as a cover.");
    });
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    String? error;
    try {
      if (await widget.files.mayChange([widget.track])) {
        await widget.files.change(widget.track, _edit);
        if (mounted) Navigator.of(context).pop(true);
        return;
      }
    } on SongFileException catch (failed) {
      error = failed.message;
    }
    if (!mounted) return;
    setState(() {
      _saving = false;
      _error = error;
    });
  }

  Future<void> _mayLeave() async {
    if (_saving) return;
    final leave = await confirmSetting(
      context,
      title: tr('Discard changes?'),
      message: [tr("What you changed hasn't been saved.")],
      confirm: tr('Discard'),
    );
    if (leave && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    Widget field(TagField tag, {TextInputType? keyboard, int lines = 1}) {
      final digits = keyboard == TextInputType.number;
      return Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 4),
              child: ExcludeSemantics(
                child: Text(
                  tr(_labels[tag]!),
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.1,
                  ),
                ),
              ),
            ),
            Semantics(
              label: tr(_labels[tag]!),
              child: CupertinoTextField(
                controller: _fields[tag],
                enabled: !_saving,
                keyboardType: lines > 1 ? TextInputType.multiline : keyboard,
                inputFormatters: [
                  if (digits) ...[
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(4),
                  ],
                ],
                minLines: 1,
                maxLines: lines,
                cursorColor: colors.primary,
                style: theme.textTheme.bodyLarge,
                padding: const EdgeInsets.symmetric(
                  horizontal: 4,
                  vertical: 12,
                ),
                decoration: null,
              ),
            ),
            Divider(
              height: 0.5,
              thickness: 0.5,
              color: colors.onSurface.withValues(alpha: 0.15),
            ),
          ],
        ),
      );
    }

    final number = TextInputType.number;
    final hasCover = _cover == null
        ? widget.track.artPath != null
        : _cover!.isNotEmpty;
    return PopScope(
      canPop: !_changes && !_saving,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _mayLeave();
      },
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(
            child: SingleChildScrollView(
              controller: widget.controller,
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    spacing: 16,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: SizedBox.square(
                          dimension: 96,
                          child: _cover == null || _cover!.isEmpty
                              ? Artwork(
                                  path: _cover == null
                                      ? widget.track.artPath
                                      : null,
                                  size: 96,
                                  radius: 12,
                                )
                              : Image.memory(_cover!, fit: BoxFit.cover),
                        ),
                      ),
                      Expanded(
                        child: Column(
                          spacing: 8,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            MornyeActionButton(
                              icon: CupertinoIcons.photo,
                              label: hasCover
                                  ? tr('Change cover')
                                  : tr('Add cover'),
                              kind: MornyeActionKind.tonal,
                              onPressed: _saving ? null : _pickCover,
                            ),
                            if (hasCover)
                              MornyeActionButton(
                                label: tr('Remove cover'),
                                kind: MornyeActionKind.glass,
                                onPressed: _saving
                                    ? null
                                    : () =>
                                          setState(() => _cover = Uint8List(0)),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  field(TagField.title),
                  field(TagField.artist),
                  field(TagField.album),
                  field(TagField.albumArtist),
                  Row(
                    spacing: 16,
                    children: [
                      Expanded(
                        child: field(TagField.trackNumber, keyboard: number),
                      ),
                      Expanded(
                        child: field(TagField.discNumber, keyboard: number),
                      ),
                    ],
                  ),
                  field(TagField.year, keyboard: TextInputType.datetime),
                  field(TagField.genre),
                  field(TagField.composer),
                  field(TagField.lyrics, lines: 8),
                ],
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(
              24,
              8,
              24,
              16 + MediaQuery.viewInsetsOf(context).bottom,
            ),
            child: Column(
              spacing: 8,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_error case final error?)
                  Text(
                    error,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.error,
                    ),
                  ),
                MornyeActionButton(
                  icon: CupertinoIcons.checkmark,
                  label: _saving ? tr('Saving…') : tr('Save'),
                  onPressed: _saving || !_changes ? null : _save,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
