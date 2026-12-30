import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/tr.dart';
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

/// Asks how the songs are ordered. [apply] runs the change, for a page that
/// shows it its own way.
Future<void> chooseSongSort(
  BuildContext context,
  WidgetRef ref, {
  void Function(VoidCallback change)? apply,
}) async {
  final chosen = await showSettingsChoices<TrackOrder>(
    context,
    title: tr('Sort songs'),
    selected: ref.read(trackOrderProvider),
    choices: [
      for (final (:order, :label, :icon) in songSorts)
        (value: order, icon: icon, title: tr(label), subtitle: null),
    ],
  );
  if (chosen == null) return;
  void change() => ref.read(trackOrderProvider.notifier).set(chosen);
  apply == null ? change() : apply(change);
}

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
          title: tr('Songs'),
          searchHint: tr('Search songs'),
          onSearch: (query) => setState(() => _query = query),
          actions: [
            if (tracks.isNotEmpty)
              (
                icon: CupertinoIcons.list_bullet,
                label: tr('Select songs'),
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
                      title: tr('No matches'),
                      message: tr(
                        'Nothing in your library matches "{query}".',
                        {'query': _query},
                      ),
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
                  .map((sort) => tr(sort.label))
                  .firstOrNull;
              return [
                if (tracks.isNotEmpty)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: homeInset,
                      ),
                      child: MornyeActionButton(
                        icon: CupertinoIcons.shuffle,
                        label: tr('Shuffle'),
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
                      onSort: () => chooseSongSort(context, ref),
                      grid: grid,
                      onGrid: () => ref
                          .read(libraryViewProvider.notifier)
                          .change((view) => view.copyWith(songsGrid: !grid)),
                    ),
                  ),
                if (tracks.isEmpty && filters > 0)
                  LibraryEmpty(
                    icon: CupertinoIcons.line_horizontal_3_decrease,
                    title: tr('No songs match the filter'),
                    message: tr(
                      'Change the filter to see more of your library.',
                    ),
                  )
                else if (tracks.isEmpty)
                  LibraryEmpty(
                    icon: CupertinoIcons.music_note,
                    title: tr('No music yet'),
                    message: tr('Add music to see your songs here.'),
                    action: AddMusicActions(),
                  )
                else
                  for (final (:label, :first, tracks: some) in songSections(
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
List<({String? label, int first, List<Track> tracks})> songSections(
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
