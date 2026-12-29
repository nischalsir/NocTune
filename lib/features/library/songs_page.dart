import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/widgets/first_entrance.dart';
import '../../data/models/track.dart';
import '../../third_party/mornye/action_button.dart';
import '../../third_party/mornye/settings_rows.dart';
import '../home/home_shelves.dart' show homeInset;
import 'collection_actions.dart';
import 'library_page.dart';
import 'library_selection.dart';
import 'library_view.dart';
import 'scan/add_music_actions.dart';
import 'song_filter.dart';
import 'song_rows.dart';

/// Every song in the library: shuffled with one tap, sorted, filtered and
/// searched, as rows under headings or as covers.
class SongsPage extends ConsumerStatefulWidget {
  const SongsPage({super.key});

  @override
  ConsumerState<SongsPage> createState() => _SongsPageState();
}

class _SongsPageState extends ConsumerState<SongsPage> {
  final _selection = LibrarySelection();
  String _query = '';

  @override
  void dispose() {
    _selection.dispose();
    super.dispose();
  }

  Future<void> _sort(BuildContext context, TrackOrder order) async {
    final chosen = await showSettingsChoices<TrackOrder>(
      context,
      title: 'Sort songs',
      selected: order,
      choices: [
        for (final (:order, :label, :icon) in songSorts)
          (value: order, icon: icon, title: label, subtitle: null),
      ],
    );
    if (chosen != null) ref.read(trackOrderProvider.notifier).set(chosen);
  }

  @override
  Widget build(BuildContext context) {
    final order = ref.watch(trackOrderProvider);
    final (grid, filters) = ref.watch(
      libraryViewProvider.select((view) => (view.songsGrid, view.filter.count)),
    );
    final value = ref.watch(filteredTracksProvider);
    final tracks = value.value ?? const <Track>[];
    final found = _query.isEmpty
        ? null
        : ref.watch(searchResultsProvider(_query));
    final now = DateTime.now();
    String? sectionOf(Track track) =>
        grid ? null : trackSection(track, order.sort, now);

    return SongSelectionHost(
      selection: _selection,
      tracks: found?.value ?? tracks,
      child: EntranceScope(
        id: 'library-tracks',
        child: LibraryPage(
          title: 'Songs',
          searchHint: 'Search songs',
          onSearch: (query) => setState(() => _query = query),
          actions: [
            if (tracks.isNotEmpty)
              (
                icon: CupertinoIcons.checkmark_circle,
                label: 'Select songs',
                onPressed: (_) => _selection.start(),
              ),
          ],
          labelAt: found != null || tracks.isEmpty
              ? null
              : (fraction) =>
                    sectionOf(tracks[(fraction * (tracks.length - 1)).round()]),
          slivers: (context) {
            if (found != null) {
              return librarySlivers(
                found,
                (found) => [
                  if (found.isEmpty)
                    LibraryEmpty(
                      icon: CupertinoIcons.search,
                      title: 'No matches',
                      message: 'Nothing in your library matches "$_query".',
                    )
                  else
                    SongRows(
                      tracks: found,
                      selection: _selection,
                      playButtons: true,
                    ),
                ],
              );
            }
            return librarySlivers(value, (tracks) {
              final label = songSorts
                  .where((sort) => sort.order == order)
                  .firstOrNull
                  ?.label;
              return [
                if (tracks.isNotEmpty)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: homeInset,
                      ),
                      child: MornyeActionButton(
                        icon: CupertinoIcons.shuffle,
                        label: 'Shuffle',
                        kind: MornyeActionKind.tonal,
                        onPressed: () =>
                            playCollection(ref, tracks, shuffled: true),
                      ),
                    ),
                  ),
                if (tracks.isNotEmpty || filters > 0)
                  SliverToBoxAdapter(
                    child: LibraryListBar(
                      count: songCount(tracks.length),
                      sort: label ?? order.sort.label,
                      onSort: () => _sort(context, order),
                      grid: grid,
                      onGrid: () => ref
                          .read(libraryViewProvider.notifier)
                          .change((view) => view.copyWith(songsGrid: !grid)),
                    ),
                  ),
                if (tracks.isEmpty && filters > 0)
                  const LibraryEmpty(
                    icon: CupertinoIcons.line_horizontal_3_decrease,
                    title: 'No songs match the filter',
                    message: 'Change the filter to see more of your library.',
                  )
                else if (tracks.isEmpty)
                  const LibraryEmpty(
                    icon: CupertinoIcons.music_note,
                    title: 'No music yet',
                    message: 'Add music to see your songs here.',
                    action: AddMusicActions(),
                  )
                else
                  for (final (:label, :first, tracks: some) in _sections(
                    tracks,
                    sectionOf,
                  ))
                    if (label == null)
                      SongRows(
                        tracks: some,
                        selection: _selection,
                        playButtons: true,
                        grid: grid,
                      )
                    else
                      SliverMainAxisGroup(
                        slivers: [
                          PinnedHeaderSliver(child: LibraryHeading(label)),
                          SongRows(
                            tracks: some,
                            queue: tracks,
                            first: first,
                            selection: _selection,
                            playButtons: true,
                          ),
                        ],
                      ),
              ];
            });
          },
        ),
      ),
    );
  }
}

/// [tracks] cut where the heading over them changes.
List<({String? label, int first, List<Track> tracks})> _sections(
  List<Track> tracks,
  String? Function(Track track) sectionOf,
) {
  final sections = <({String? label, int first, List<Track> tracks})>[];
  var first = 0;
  for (var i = 1; i <= tracks.length; i++) {
    final label = sectionOf(tracks[first]);
    if (i < tracks.length && sectionOf(tracks[i]) == label) continue;
    sections.add((
      label: label,
      first: first,
      tracks: tracks.sublist(first, i),
    ));
    first = i;
  }
  return sections;
}
