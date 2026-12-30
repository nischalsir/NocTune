import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/noc_palette.dart';
import '../../core/tr.dart';
import '../../core/widgets/artwork.dart';
import '../../third_party/mornye/material/look_icon.dart';
import '../home/home_shelves.dart' show homeInset;
import 'library_page.dart';
import 'library_tiles.dart';

typedef ReorderItem = ({
  int id,
  String? artPath,
  String title,
  String subtitle,
});

/// Lets the listener drag the songs of a playlist, or the playlists, into an
/// order of their own. It is kept only once they say so.
class ReorderPage extends StatefulWidget {
  const ReorderPage({super.key, required this.items, required this.onSave});

  final List<ReorderItem> items;

  /// Given the ids in their new order.
  final Future<void> Function(List<int> ids) onSave;

  @override
  State<ReorderPage> createState() => _ReorderPageState();
}

class _ReorderPageState extends State<ReorderPage> {
  late final _items = [...widget.items];

  Future<void> _save(BuildContext _) async {
    final navigator = Navigator.of(context);
    await widget.onSave([for (final item in _items) item.id]);
    if (navigator.mounted) navigator.pop();
  }

  @override
  Widget build(BuildContext context) => LibraryPage(
    title: tr('Edit order'),
    actions: [
      (
        icon: CupertinoIcons.check_mark,
        label: tr('Save order'),
        onPressed: _save,
      ),
    ],
    slivers: (context) => [
      SliverReorderableList(
        itemCount: _items.length,
        onReorderStart: (_) => HapticFeedback.selectionClick(),
        onReorderItem: (from, to) =>
            setState(() => _items.insert(to, _items.removeAt(from))),
        // The dragged row is drawn over the others, on a ground of its own.
        proxyDecorator: (child, _, _) =>
            Material(color: context.noc.glassSolid, child: child),
        itemBuilder: (context, index) {
          final item = _items[index];
          return Row(
            key: ValueKey(item.id),
            children: [
              Expanded(
                child: ReorderableDelayedDragStartListener(
                  index: index,
                  child: CollectionRow(
                    cover: item.artPath == null
                        ? const CollectionIcon(CupertinoIcons.music_note_list)
                        : Artwork(
                            path: item.artPath,
                            size: CollectionRow.coverSize,
                            radius: 8,
                          ),
                    title: item.title,
                    subtitle: item.subtitle,
                    chevron: false,
                  ),
                ),
              ),
              ReorderableDragStartListener(
                index: index,
                child: Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(4, 16, homeInset, 16),
                  child: LookIcon(
                    CupertinoIcons.line_horizontal_3,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    ],
  );
}
