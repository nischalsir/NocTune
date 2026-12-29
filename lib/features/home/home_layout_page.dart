// The page where Home is arranged, as Mornye's glass style draws it
// (lib/screens/settings/home_layout_page.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune's sections.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/widgets/noc_dialog.dart';
import '../../core/widgets/pill_button.dart';
import '../../third_party/mornye/home_layout.dart';
import '../../third_party/mornye/switch.dart';
import '../settings/settings_controller.dart';
import '../settings/settings_page_frame.dart';
import 'recommended_page.dart';

({String title, String about}) _describe(HomePart part) => switch (part) {
  HomePart.topPicks => (
    title: 'Top Picks for You',
    about: "Today's mixes and albums from your Library, as cards",
  ),
  HomePart.recentlyPlayed => (
    title: 'Recently Played',
    about: 'Albums you played lately, or the song to go on with',
  ),
  HomePart.quickPlay => (
    title: 'Quick play',
    about: 'Songs you play most, one tap from playing',
  ),
  HomePart.pins => (
    title: 'Pinned',
    about: 'What you pinned from your Library, such as an album or playlist',
  ),
  HomePart.recentlyAdded => (
    title: 'Recently added',
    about: 'The newest songs in your Library',
  ),
  HomePart.recommended => (
    title: 'Recommended for You',
    about: 'The way to songs from the internet picked for you',
  ),
};

/// Where the listener arranges Home: which sections show and in what order.
/// Every change applies at once and is kept.
class HomeLayoutPage extends ConsumerWidget {
  const HomeLayoutPage({super.key});

  Future<void> _reset(BuildContext context, WidgetRef ref) async {
    final confirmed = await showNocDialog<bool>(
      context,
      builder: (context) => NocDialogCard(
        title: 'Reset Home?',
        actions: [
          PillButton(
            label: 'Reset',
            destructive: true,
            onTap: () => Navigator.of(context).pop(true),
          ),
          PillButton(
            label: 'Cancel',
            onTap: () => Navigator.of(context).pop(false),
          ),
        ],
        children: [
          Text(
            'Every section shows again, in its first order.',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ],
      ),
    );
    if (confirmed ?? false) {
      ref.read(settingsProvider.notifier).setHomeLayout(const HomeLayout());
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final layout = ref.watch(settingsProvider.select((s) => s.homeLayout));
    final online = ref.watch(hasRecommendationsProvider);
    // One that can't show on this device isn't offered.
    final parts = [
      for (final part in layout.parts)
        if (part != HomePart.recommended || online) part,
    ];
    void change(HomeLayout layout) =>
        ref.read(settingsProvider.notifier).setHomeLayout(layout);

    return SettingsPageFrame(
      title: 'Edit Home',
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
            // In the page's own type scale, which starts below it.
            child: Builder(
              builder: (context) => Text(
                'Drag to reorder. A section with nothing to show stays off '
                'Home.',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          sliver: SliverReorderableList(
            itemCount: parts.length,
            onReorderStart: (_) => HapticFeedback.selectionClick(),
            onReorderItem: (from, to) {
              final moved = [...parts];
              moved.insert(to, moved.removeAt(from));
              change(layout.withOrder(moved));
            },
            // The row being dragged lifts off the list.
            proxyDecorator: (child, _, animation) => AnimatedBuilder(
              animation: animation,
              builder: (context, child) => Transform.scale(
                scale: 1 + 0.03 * Curves.easeOut.transform(animation.value),
                child: child,
              ),
              child: child,
            ),
            itemBuilder: (context, index) {
              final part = parts[index];
              return _PartRow(
                key: ValueKey(part),
                part: part,
                index: index,
                last: index == parts.length - 1,
                shown: layout.shows(part),
                onShown: (visible) => change(layout.withVisible(part, visible)),
              );
            },
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
            child: _Rounded(
              first: true,
              last: true,
              child: InkWell(
                onTap: layout.isDefault ? null : () => _reset(context, ref),
                child: Opacity(
                  opacity: layout.isDefault ? 0.4 : 1,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Builder(
                      builder: (context) => Text(
                        'Reset Home',
                        style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// A section as one row of the list: its switch, and a handle to drag it by.
/// A long press anywhere on the row drags it too.
class _PartRow extends StatelessWidget {
  const _PartRow({
    super.key,
    required this.part,
    required this.index,
    required this.last,
    required this.shown,
    required this.onShown,
  });

  final HomePart part;
  final int index;
  final bool last;
  final bool shown;
  final ValueChanged<bool> onShown;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final (:title, :about) = _describe(part);
    return Padding(
      padding: EdgeInsets.only(bottom: last ? 0 : 2),
      child: _Rounded(
        first: index == 0,
        last: last,
        child: ReorderableDelayedDragStartListener(
          index: index,
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 10, 4, 10),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: text.bodyLarge?.copyWith(
                          // A hidden section reads as set aside.
                          color: shown
                              ? colors.onSurface
                              : colors.onSurfaceVariant,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      Text(
                        about,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: text.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                MornyeSwitch(value: shown, onChanged: onShown),
                ReorderableDragStartListener(
                  index: index,
                  child: SizedBox.square(
                    dimension: 48,
                    child: Icon(
                      Icons.drag_handle,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A row of a connected group, round where the group ends.
class _Rounded extends StatelessWidget {
  const _Rounded({
    required this.first,
    required this.last,
    required this.child,
  });

  final bool first;
  final bool last;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    const end = Radius.circular(28);
    const joint = Radius.circular(6);
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainer,
      borderRadius: BorderRadius.vertical(
        top: first ? end : joint,
        bottom: last ? end : joint,
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }
}
