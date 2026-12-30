import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/tags/tag_editor.dart';
import '../../core/theme/mornye_text_theme.dart';
import '../../core/tr.dart';
import '../../data/models/track.dart';
import '../../third_party/mornye/action_button.dart';
import '../../third_party/mornye/album_artwork_match.dart' show artworkYear;
import '../../third_party/mornye/glass_sheet.dart';
import '../../third_party/mornye/library_rows.dart';
import '../../third_party/mornye/settings_rows.dart';
import '../extensions/extension_models.dart';
import '../extensions/metadata_sources.dart';
import '../playback/analysis/audio_analysis.dart' show AnalysisRequest;
import 'cover_file.dart';
import 'scan/scan_controller.dart';
import 'song_files.dart';
import 'song_tools.dart';

/// The tags that can be looked up, in the groups they are chosen by.
enum EnrichField {
  cover('Cover Art'),
  album('Album, Album Artist'),
  numbers('Track & Disc Number'),
  date('Release date'),
  genre('Genre');

  const EnrichField(this._label);

  final String _label;
  String get label => tr(_label);
}

/// What a look-up would change about [track].
class EnrichProposal {
  EnrichProposal(this.track, {this.coverUrl, this.fields = const {}});

  /// Compares [found] with [track]. With [onlyMissing], what the song already
  /// says stays.
  factory EnrichProposal.of(
    Track track,
    ExtensionTrackResult found, {
    required Set<EnrichField> wanted,
    required bool onlyMissing,
  }) {
    String raw(String key) {
      final value = found.raw[key];
      return value == null || value == 0 ? '' : '$value'.trim();
    }

    final fields = <TagField, String>{};
    void offer(EnrichField group, TagField field, String? now, String value) {
      if (!wanted.contains(group) || value.isEmpty || value == now) return;
      if (onlyMissing && (now ?? '').isNotEmpty) return;
      fields[field] = value;
    }

    offer(EnrichField.album, TagField.album, track.album, found.album);
    offer(
      EnrichField.album,
      TagField.albumArtist,
      track.albumArtist,
      raw('album_artist'),
    );
    offer(
      EnrichField.numbers,
      TagField.trackNumber,
      track.trackNumber?.toString(),
      raw('track_number'),
    );
    offer(
      EnrichField.numbers,
      TagField.discNumber,
      track.discNumber?.toString(),
      raw('disc_number'),
    );
    offer(
      EnrichField.date,
      TagField.year,
      track.year?.toString(),
      artworkYear(found.releaseDate)?.toString() ?? '',
    );
    offer(EnrichField.genre, TagField.genre, track.genre, raw('genre'));
    final cover = found.coverUrl;
    return EnrichProposal(
      track,
      fields: fields,
      coverUrl:
          wanted.contains(EnrichField.cover) &&
              cover.startsWith('http') &&
              (!onlyMissing || track.artPath == null)
          ? cover
          : null,
    );
  }

  final Track track;
  final String? coverUrl;
  final Map<TagField, String> fields;

  bool get isEmpty => fields.isEmpty && coverUrl == null;

  /// `Album: Nevermind`, one line for each change.
  String get inWords => [
    if (coverUrl != null) tr('Cover Art'),
    for (final MapEntry(:key, :value) in fields.entries)
      '${tr(switch (key) {
        TagField.album => 'Album',
        TagField.albumArtist => 'Album artist',
        TagField.trackNumber => 'Track number',
        TagField.discNumber => 'Disc #',
        TagField.year => 'Release date',
        _ => 'Genre',
      })}: $value',
  ].join('\n');
}

/// Looks up the tags of [tracks] through the extensions, shows what would
/// change, and writes what the listener agrees to into the files.
Future<void> reEnrichSongs(
  BuildContext context,
  WidgetRef ref,
  List<Track> tracks,
) async {
  // Read now: the row that opened this may be gone by the time it ends.
  final messenger = ScaffoldMessenger.of(context);
  final navigator = Navigator.of(context, rootNavigator: true);
  final lookup = ref.read(metadataLookupProvider);
  final files = ref.read(songFilesProvider);
  if (ref.read(scanControllerProvider) is ScanRunning) {
    return tellAbout(
      messenger,
      tr('Wait for the Library scan to finish, then try again.'),
    );
  }
  if (lookup.sources.isEmpty) {
    return tellAbout(
      messenger,
      tr('Enable a metadata extension to look up artwork.'),
    );
  }
  final songs = tracks.where(SongFiles.canChange).toList();
  if (songs.isEmpty) return tellAbout(messenger, tr('No songs to re-enrich.'));

  final choice =
      await _showSheet<({bool onlyMissing, Set<EnrichField> wanted})>(
        context,
        (_) => const _FieldSheet(),
      );
  if (choice == null || !navigator.mounted) return;

  final proposals = <EnrichProposal>[];
  final looked = await runThroughSongs(
    navigator.context,
    title: tr('Searching metadata online...'),
    songs: songs,
    work: (song) => AnalysisRequest(() async {
      final ExtensionTrackResult? found;
      try {
        found = await lookup.song(song);
      } on Object {
        throw SongFileException(tr('No results found online for this song'));
      }
      if (found == null) return;
      final proposal = EnrichProposal.of(
        song,
        found,
        wanted: choice.wanted,
        onlyMissing: choice.onlyMissing,
      );
      if (!proposal.isEmpty) proposals.add(proposal);
    }(), () {}),
  );
  if (!navigator.mounted) return;
  if (proposals.isEmpty) {
    return tellAbout(
      messenger,
      looked.failure ??
          tr('No metadata changes were found for the selected songs.'),
    );
  }

  final agreed = await _showSheet<List<EnrichProposal>>(
    navigator.context,
    (_) => _ReviewSheet(proposals: proposals),
  );
  if (agreed == null || agreed.isEmpty) return;
  final bySong = {for (final one in agreed) one.track.uri: one};
  final chosen = [for (final one in agreed) one.track];
  if (!await mayChangeSongs(messenger, files, chosen)) return;
  if (!navigator.mounted) return;
  final written = await runThroughSongs(
    navigator.context,
    title: tr('Re-enriching metadata...'),
    songs: chosen,
    work: (song) => AnalysisRequest(() async {
      final proposal = bySong[song.uri]!;
      final url = proposal.coverUrl;
      final cover = url == null ? null : await loadFullCover(cover: url);
      final edit = TagEdit(fields: proposal.fields, cover: cover);
      if (edit.isEmpty) {
        throw SongFileException(tr('The cover did not load.'));
      }
      await files.change(song, edit);
    }(), () {}),
  );
  tellAbout(
    messenger,
    written.failure ??
        (written.done == chosen.length
            ? tr('Metadata re-enriched successfully')
            : '${tr('Metadata re-enriched successfully')} '
                  '(${written.done}/${chosen.length})'),
  );
}

/// Re-enriches every song in the library.
Future<void> reEnrichLibrary(BuildContext context, WidgetRef ref) async {
  final tracks = await ref.read(libraryRepositoryProvider).tracks();
  if (context.mounted) await reEnrichSongs(context, ref, tracks);
}

Future<T?> _showSheet<T>(BuildContext context, WidgetBuilder builder) {
  final theme = Theme.of(context);
  return showMornyeGlassSheet<T>(
    context,
    builder: (context) => Theme(
      data: theme,
      child: MornyeType(child: builder(context)),
    ),
  );
}

class _FieldSheet extends StatefulWidget {
  const _FieldSheet();

  @override
  State<_FieldSheet> createState() => _FieldSheetState();
}

class _FieldSheetState extends State<_FieldSheet> {
  bool _onlyMissing = true;
  final _wanted = {...EnrichField.values};

  @override
  Widget build(BuildContext context) => MornyeSheetFrame(
    title: tr('Re-enrich'),
    subtitle: tr(
      'Look up and fill in metadata for every song in your Library, then '
      'review the changes',
    ),
    child: SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SettingsGroup(
            children: [
              SettingsChoiceItem(
                title: tr('Fill missing tags'),
                subtitle: tr(
                  'Keep existing values and fill only fields that are empty',
                ),
                selected: _onlyMissing,
                onTap: () => setState(() => _onlyMissing = true),
              ),
              SettingsChoiceItem(
                title: tr('Update selected tags'),
                subtitle: tr(
                  'Choose which existing values may be replaced by online '
                  'metadata',
                ),
                selected: !_onlyMissing,
                onTap: () => setState(() => _onlyMissing = false),
              ),
            ],
          ),
          SettingsSectionHeader(tr('Tags to update')),
          SettingsGroup(
            children: [
              for (final field in EnrichField.values)
                SettingsSwitchItem(
                  title: tr(field.label),
                  value: _wanted.contains(field),
                  onChanged: (on) => setState(
                    () => on ? _wanted.add(field) : _wanted.remove(field),
                  ),
                ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: MornyeActionButton(
              label: tr('Review changes'),
              onPressed: _wanted.isEmpty
                  ? null
                  : () =>
                        Navigator.of(context)
                            .pop((onlyMissing: _onlyMissing, wanted: _wanted)),
            ),
          ),
        ],
      ),
    ),
  );
}

class _ReviewSheet extends StatefulWidget {
  const _ReviewSheet({required this.proposals});

  final List<EnrichProposal> proposals;

  @override
  State<_ReviewSheet> createState() => _ReviewSheetState();
}

class _ReviewSheetState extends State<_ReviewSheet> {
  late final _agreed = {...widget.proposals};

  @override
  Widget build(BuildContext context) => MornyeScrollableSheet(
    builder: (context, controller) => MornyeSheetFrame(
      title: tr('Review metadata changes'),
      subtitle: tr('{selected} of {total} changes selected', {
        'selected': _agreed.length,
        'total': widget.proposals.length,
      }),
      child: Column(
        children: [
          Expanded(
            child: ListView.builder(
              controller: controller,
              itemCount: widget.proposals.length,
              itemBuilder: (context, index) {
                final proposal = widget.proposals[index];
                final agreed = _agreed.contains(proposal);
                return SettingsItem(
                  leading: MornyeSelectionCircle(checked: agreed),
                  title: proposal.track.title,
                  subtitle:
                      '${proposal.track.displayArtist}\n${proposal.inWords}',
                  showChevron: false,
                  onTap: () => setState(
                    () => agreed
                        ? _agreed.remove(proposal)
                        : _agreed.add(proposal),
                  ),
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: MornyeActionButton(
              label: tr('Apply changes'),
              onPressed: _agreed.isEmpty
                  ? null
                  : () => Navigator.of(context).pop([
                      for (final proposal in widget.proposals)
                        if (_agreed.contains(proposal)) proposal,
                    ]),
            ),
          ),
        ],
      ),
    ),
  );
}
