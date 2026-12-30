import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/tr.dart';
import '../../third_party/mornye/material/look_icon.dart';
import '../../third_party/mornye/material/track_card.dart';
import '../../third_party/mornye/switch.dart';
import '../settings/settings_page_frame.dart';
import 'library_view.dart';

/// Moves the section at [from] of the [listed] ones to [to].
void moveLibrarySection(
  WidgetRef ref,
  List<LibrarySection> listed,
  int from,
  int to,
) {
  final moved = [...listed];
  moved.insert(to, moved.removeAt(from));
  ref
      .read(libraryViewProvider.notifier)
      .change(
        (view) => view.copyWith(
          order: [
            ...moved,
            // One this device doesn't offer keeps to the end.
            for (final section in view.order)
              if (!moved.contains(section)) section,
          ],
        ),
      );
}

/// Shows or hides [section]; the last one of [listed] still shown stays.
void toggleLibrarySection(
  WidgetRef ref,
  List<LibrarySection> listed,
  LibrarySection section,
) => ref.read(libraryViewProvider.notifier).change((view) {
  final hidden = {...view.hidden};
  if (!hidden.remove(section)) hidden.add(section);
  return listed.every(hidden.contains) ? view : view.copyWith(hidden: hidden);
});

/// Where the listener picks the Library's pages and their order. Every change
/// applies at once and is kept.
class LibrarySectionsPage extends ConsumerWidget {
  const LibrarySectionsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (order, hidden) = ref.watch(
      libraryViewProvider.select((view) => (view.order, view.hidden)),
    );
    final listed = [
      for (final section in order)
        // Downloads open from the Library's title bar.
        if (section != LibrarySection.downloads) section,
    ];
    return SettingsPageFrame(
      title: tr('Edit sections'),
      slivers: [
        SliverReorderableList(
          itemCount: listed.length,
          onReorderStart: (_) => HapticFeedback.selectionClick(),
          onReorderItem: (from, to) =>
              moveLibrarySection(ref, listed, from, to),
          // The row being dragged lifts off the list.
          proxyDecorator: (child, _, animation) => AnimatedBuilder(
            animation: animation,
            builder: (context, child) => Transform.scale(
              scale: 1 + 0.03 * Curves.easeOut.transform(animation.value),
              child: child,
            ),
            child: Material(type: MaterialType.transparency, child: child),
          ),
          itemBuilder: (context, index) {
            final section = listed[index];
            void toggle() => toggleLibrarySection(ref, listed, section);
            return ReorderableDelayedDragStartListener(
              key: ValueKey(section),
              index: index,
              child: TrackCardSegment.at(
                index: index,
                count: listed.length,
                child: TrackCard(
                  dense: true,
                  leading: LookIcon(section.icon),
                  title: section.label,
                  subtitle: const SizedBox.shrink(),
                  onTap: toggle,
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      MornyeSwitch(
                        value: !hidden.contains(section),
                        onChanged: (_) => toggle(),
                      ),
                      ReorderableDragStartListener(
                        index: index,
                        child: SizedBox.square(
                          dimension: 48,
                          child: LookIcon(
                            CupertinoIcons.line_horizontal_3,
                            color: Theme.of(context)
                                .colorScheme
                                .onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}
