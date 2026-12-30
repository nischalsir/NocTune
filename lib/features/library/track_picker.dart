import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/theme/noc_palette.dart';
import '../../core/tr.dart';
import '../../core/widgets/empty_state.dart';
import '../../core/widgets/noc_backdrop.dart';
import '../../core/widgets/pill_button.dart';
import '../../core/widgets/song_artwork.dart';
import '../../data/models/track.dart';
import '../../third_party/mornye/material/look_icon.dart';
import '../../third_party/mornye/material/steady_page_route.dart';
import '../home/home_shelves.dart';

/// Lets the user tick tracks from the whole library, with a search to narrow
/// it down. Returns the ids they chose, in the order they ticked them, or
/// null if they backed out. Tracks in [alreadyIn] are shown as added and
/// cannot be ticked.
Future<List<int>?> showTrackPicker(
  BuildContext context, {
  required Set<int> alreadyIn,
}) => Navigator.of(context, rootNavigator: true).push<List<int>>(
  SteadyPageRoute(
    fullscreenDialog: true,
    builder: (_) => _TrackPicker(alreadyIn: alreadyIn),
  ),
);

class _TrackPicker extends ConsumerStatefulWidget {
  const _TrackPicker({required this.alreadyIn});

  final Set<int> alreadyIn;

  @override
  ConsumerState<_TrackPicker> createState() => _TrackPickerState();
}

class _TrackPickerState extends ConsumerState<_TrackPicker> {
  // Kept in the order ticked, which is the order they will be added in.
  final _chosen = <int>{};
  String _query = '';

  bool _matches(Track track) {
    final query = _query.trim().toLowerCase();
    if (query.isEmpty) return true;
    return track.title.toLowerCase().contains(query) ||
        track.displayArtist.toLowerCase().contains(query) ||
        track.displayAlbum.toLowerCase().contains(query);
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.noc;
    final text = Theme.of(context).textTheme;
    final all = ref.watch(allTracksProvider);

    return NocBackdrop(
      child: Material(
        type: MaterialType.transparency,
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                child: Row(
                  children: [
                    HomeRoundButton(
                      CupertinoIcons.xmark,
                      label: tr('Close'),
                      onTap: () => Navigator.of(context).pop(),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        tr('Add tracks'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: text.titleLarge,
                      ),
                    ),
                    PillButton(
                      label: _chosen.isEmpty
                          ? tr('Add')
                          : tr('Add {chosen}', {'chosen': _chosen.length}),
                      filled: true,
                      onTap: _chosen.isEmpty
                          ? null
                          : () => Navigator.of(context).pop(_chosen.toList()),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: DecoratedBox(
                  decoration: ShapeDecoration(
                    color: palette.glass,
                    shape: StadiumBorder(
                      side: BorderSide(color: palette.glassBorder),
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 9,
                    ),
                    child: Row(
                      children: [
                        LookIcon(
                          CupertinoIcons.search,
                          size: 20,
                          color: palette.textSecondary,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            onChanged: (value) =>
                                setState(() => _query = value),
                            textInputAction: TextInputAction.search,
                            style: text.bodyMedium,
                            decoration: InputDecoration.collapsed(
                              hintText: tr('Search tracks, artists, albums…'),
                              hintStyle: text.bodyMedium?.copyWith(
                                color: palette.textSecondary,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              Expanded(
                child: all.when(
                  loading: () =>
                      const Center(child: CircularProgressIndicator()),
                  error: (_, _) => EmptyState(
                    icon: CupertinoIcons.exclamationmark_circle,
                    title: tr("Couldn't load your library"),
                    message: tr(
                      'Something went wrong while reading it. Close the app and open '
                      'it again.',
                    ),
                  ),
                  data: (tracks) {
                    final shown = tracks.where(_matches).toList();
                    if (shown.isEmpty) {
                      return EmptyState(
                        icon: CupertinoIcons.music_note,
                        title: tr('No matches'),
                        message: tr('Nothing in your library matches that.'),
                      );
                    }
                    return ListView.builder(
                      itemCount: shown.length,
                      itemExtent: 64,
                      itemBuilder: (context, index) {
                        final track = shown[index];
                        final added = widget.alreadyIn.contains(track.id);
                        return _PickerRow(
                          track: track,
                          added: added,
                          chosen: _chosen.contains(track.id),
                          onTap: added
                              ? null
                              : () => setState(() {
                                  if (!_chosen.remove(track.id)) {
                                    _chosen.add(track.id);
                                  }
                                }),
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PickerRow extends StatelessWidget {
  const _PickerRow({
    required this.track,
    required this.added,
    required this.chosen,
    required this.onTap,
  });

  final Track track;

  /// Already in the collection, so it cannot be ticked.
  final bool added;
  final bool chosen;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.noc;
    final text = Theme.of(context).textTheme;
    return Semantics(
      checked: chosen || added,
      enabled: !added,
      child: InkWell(
        onTap: onTap,
        child: Opacity(
          opacity: added ? 0.5 : 1,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Row(
              children: [
                SongArtwork(track, size: 48),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        track.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: text.titleSmall,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${track.displayArtist} · ${track.displayAlbum}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: text.bodySmall,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                if (added)
                  Text(tr('Added'), style: text.bodySmall)
                else
                  LookIcon(
                    chosen
                        ? CupertinoIcons.checkmark_circle_fill
                        : CupertinoIcons.circle,
                    color: chosen ? palette.accent : palette.textTertiary,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
