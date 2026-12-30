import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/tr.dart';
import '../../data/models/track.dart';
import '../../third_party/mornye/motion.dart';
import '../../third_party/mornye/selection_panel.dart';
import '../playback/analysis/audio_analysis.dart';
import 'collection_actions.dart';
import 'delete_track.dart';
import 'playlist_dialogs.dart';
import 'song_tools.dart';

/// The songs, or playlists, picked on one page, by id.
class LibrarySelection extends ChangeNotifier {
  bool get active => _active;
  bool _active = false;

  /// In the order they were picked.
  Set<int> get ids => _ids;
  Set<int> _ids = const {};

  void start([int? id]) {
    _active = true;
    _ids = {?id};
    notifyListeners();
  }

  void toggle(int id) {
    _ids = _ids.contains(id) ? ({..._ids}..remove(id)) : {..._ids, id};
    notifyListeners();
  }

  void set(Iterable<int> ids) {
    _ids = ids.toSet();
    notifyListeners();
  }

  void stop() {
    _active = false;
    _ids = const {};
    notifyListeners();
  }
}

/// Shows the panel for [selection] over the tab bar while it is active, above
/// [child]. Back ends the selection before it leaves the page.
class SelectionHost extends StatefulWidget {
  const SelectionHost({
    super.key,
    required this.selection,
    required this.all,
    required this.hint,
    required this.actions,
    required this.child,
  });

  final LibrarySelection selection;

  /// The ids of everything the page lists.
  final List<int> all;
  final String hint;
  final List<SelectionAction> Function(Set<int> ids) actions;
  final Widget child;

  @override
  State<SelectionHost> createState() => _SelectionHostState();
}

class _SelectionHostState extends State<SelectionHost>
    with SingleTickerProviderStateMixin {
  final _portal = OverlayPortalController();
  late final _slide = AnimationController(
    vsync: this,
    duration: MornyeMotion.standard.duration,
    reverseDuration: MornyeMotion.fast.duration,
  )..addStatusListener(_hidden);
  bool _wasActive = false;

  @override
  void initState() {
    super.initState();
    widget.selection.addListener(_changed);
  }

  @override
  void didUpdateWidget(SelectionHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selection == widget.selection) return;
    oldWidget.selection.removeListener(_changed);
    widget.selection.addListener(_changed);
  }

  @override
  void dispose() {
    widget.selection.removeListener(_changed);
    _slide.dispose();
    super.dispose();
  }

  void _hidden(AnimationStatus status) {
    if (status.isDismissed && _portal.isShowing) _portal.hide();
  }

  void _changed() {
    final active = widget.selection.active;
    if (active != _wasActive) {
      final still = MediaQuery.disableAnimationsOf(context);
      if (active) {
        _portal.show();
        still ? _slide.value = 1 : _slide.forward();
      } else {
        still ? _slide.value = 0 : _slide.reverse();
      }
      _wasActive = active;
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final selection = widget.selection;
    return PopScope(
      canPop: !selection.active,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) selection.stop();
      },
      child: OverlayPortal(
        controller: _portal,
        overlayLocation: OverlayChildLocation.rootOverlay,
        overlayChildBuilder: (_) {
          // What the page no longer lists, such as a deleted song, is no
          // longer selected.
          final ids = selection.ids.intersection(widget.all.toSet());
          final all = ids.length == widget.all.length && ids.isNotEmpty;
          return Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: IgnorePointer(
              ignoring: !selection.active,
              child: SlideTransition(
                position: _slide.drive(
                  Tween(
                    begin: const Offset(0, 1.1),
                    end: Offset.zero,
                  ).chain(CurveTween(curve: MornyeMotion.standard.curve)),
                ),
                child: MornyeSelectionPanel(
                  count: ids.length,
                  allSelected: all,
                  hint: all ? tr('Everything is selected') : widget.hint,
                  onClose: selection.stop,
                  onToggleAll: () => selection.set(all ? const [] : widget.all),
                  actions: widget.actions(ids),
                ),
              ),
            ),
          );
        },
        child: widget.child,
      ),
    );
  }
}

/// A [SelectionHost] for songs: [tracks] are those the page lists, and
/// [playlistId] the playlist they can be taken out of.
class SongSelectionHost extends ConsumerWidget {
  const SongSelectionHost({
    super.key,
    required this.selection,
    required this.tracks,
    this.playlistId,
    required this.child,
  });

  final LibrarySelection selection;
  final List<Track> tracks;
  final int? playlistId;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) => SelectionHost(
    selection: selection,
    all: [for (final track in tracks) track.id],
    hint: tr('Tap songs to select'),
    actions: (ids) {
      // In the page's order, however they were picked.
      final chosen = [
        for (final track in tracks)
          if (ids.contains(track.id)) track,
      ];
      final repository = ref.read(libraryRepositoryProvider);
      final playlistId = this.playlistId;
      final liked =
          chosen.isNotEmpty && chosen.every((track) => track.isFavorite);
      SelectionAction action(
        IconData icon,
        String label,
        VoidCallback run, {
        bool destructive = false,
      }) => (
        icon: icon,
        label: label,
        destructive: destructive,
        onPressed: () {
          selection.stop();
          run();
        },
      );
      return [
        action(
          CupertinoIcons.play_fill,
          tr('Play'),
          () => playCollection(ref, chosen),
        ),
        action(
          CupertinoIcons.music_note_list,
          tr('Play next'),
          () => playCollectionNext(context, ref, chosen),
        ),
        action(
          CupertinoIcons.text_badge_plus,
          tr('Add to queue'),
          () => queueCollection(context, ref, chosen),
        ),
        action(
          CupertinoIcons.text_badge_plus,
          tr('Add to playlist'),
          () => showAddTracksToPlaylist(context, ref, chosen),
        ),
        action(
          liked ? CupertinoIcons.heart_slash : CupertinoIcons.heart,
          liked ? tr('Unfavourite') : tr('Favourite'),
          () async {
            for (final track in chosen) {
              await repository.setFavorite(track.id, favorite: !liked);
            }
          },
        ),
        if (playlistId != null)
          action(CupertinoIcons.minus_circle, tr('Remove'), () async {
            for (final track in chosen) {
              await repository.removeFromPlaylist(playlistId, track.id);
            }
          }),
        if (chosen.any(AudioAnalysisService.supports))
          action(
            CupertinoIcons.wrench,
            tr('File tools'),
            () => showSongTools(context, ref, chosen),
          ),
        action(
          CupertinoIcons.delete,
          tr('Delete from device'),
          () => deleteTracks(context, ref, chosen),
          destructive: true,
        ),
      ];
    },
    child: child,
  );
}
