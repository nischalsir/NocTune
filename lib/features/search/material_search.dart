// From Mornye (lib/screens/home_tab_feed.dart, lib/screens/home_tab_recent.dart,
// lib/screens/home_tab_widgets.dart and
// lib/screens/home_tab_search_results.dart), https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune: its own sources
// and searches, each part a widget of its own.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/kept_options.dart';
import '../../core/tr.dart';
import '../../third_party/mornye/context_menu.dart';
import '../../third_party/mornye/decorative_phase.dart';
import '../../third_party/mornye/material/app_icon_button.dart';
import '../../third_party/mornye/material/arriving_row.dart';
import '../../third_party/mornye/material/choice_group.dart';
import '../../third_party/mornye/material/connected_rows.dart';
import '../../third_party/mornye/material/glyph_swap.dart';
import '../../third_party/mornye/material/leaving_rows.dart';
import '../../third_party/mornye/material/library_pill.dart';
import '../../third_party/mornye/material/material_layer.dart';
import '../../third_party/mornye/material/on_screen_listener.dart';
import '../../third_party/mornye/material/page_state.dart';
import '../../third_party/mornye/material/result_rows.dart';
import '../../third_party/mornye/onboarding/onboarding_shapes.dart';
import '../extensions/extension_models.dart';
import '../extensions/extension_provider_icon.dart';
import '../settings/settings_actions.dart' show confirmSetting;
import 'feed/explore.dart';
import 'search_history.dart';
import 'search_screen.dart' show SearchCategory;

/// What a search is narrowed to, in one row whose chosen fill travels.
class SearchCategoryPills extends StatelessWidget {
  const SearchCategoryPills({
    super.key,
    required this.selected,
    required this.onSelected,
  });

  final SearchCategory selected;
  final ValueChanged<SearchCategory> onSelected;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    // Each pill has 4 of its own at its sides.
    padding: const EdgeInsets.symmetric(horizontal: 12),
    child: AppChoiceChipGroup(
      child: Row(
        children: [
          for (final category in SearchCategory.values)
            LibraryPill(
              key: ValueKey('search-category-${category.name}'),
              label: category.label,
              selection: category == selected ? 1 : 0,
              selected: category == selected,
              onTap: () => onSelected(category),
            ),
        ],
      ),
    ),
  );
}

/// The last searches in one connected run; one that is taken out closes up
/// where it stood.
class RecentSearchRows extends ConsumerStatefulWidget {
  const RecentSearchRows({super.key, required this.onSearch});

  final ValueChanged<String> onSearch;

  @override
  ConsumerState<RecentSearchRows> createState() => _RecentSearchRowsState();
}

class _RecentSearchRowsState extends ConsumerState<RecentSearchRows> {
  final _leaving = LeavingRows<String>();

  Future<void> _clear() async {
    final clear = await confirmSetting(
      context,
      title: tr('Clear all'),
      message: [tr("Clear your recent searches? This can't be undone.")],
      confirm: tr('Clear all'),
    );
    if (clear && mounted) ref.read(searchHistoryProvider.notifier).clear();
  }

  @override
  Widget build(BuildContext context) {
    final searches = ref.watch(searchHistoryProvider);
    final slots = _leaving.slots(
      searches,
      animate: searches.isNotEmpty && moveListRows(context),
    );
    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(
          child: PlainResultHeading(
            tr('Recent'),
            first: true,
            action: searches.isEmpty ? null : tr('Clear all'),
            onAction: _clear,
          ),
        ),
        if (searches.isEmpty)
          // One boxed row where the searches would run.
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: PageState(
                inline: true,
                icon: Icons.history,
                title: tr('No recent searches'),
              ),
            ),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.only(bottom: 8),
            sliver: SliverList.builder(
              itemCount: slots.length,
              findChildIndexCallback: (key) => _leaving.slotOf(slots, key),
              itemBuilder: (context, slot) {
                final search = slots[slot];
                if (_leaving.liveIndex(slot) == null) {
                  return LeavingRow.gone(
                    _leaving,
                    search,
                    onGone: () => setState(() => _leaving.gone(search)),
                  );
                }
                return LeavingRow.live(
                  _leaving,
                  search,
                  ConnectedGroupRow(
                    index: slot,
                    count: slots.length,
                    pressable: true,
                    child: _row(context, search),
                  ),
                  slot: slot,
                );
              },
            ),
          ),
      ],
    );
  }

  Widget _row(BuildContext context, String search) {
    final theme = Theme.of(context);
    final quiet = theme.colorScheme.onSurfaceVariant;
    return InkWell(
      onTap: () => widget.onSearch(search),
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 4, 4, 4),
        child: Row(
          children: [
            AppIcon(Icons.history, color: quiet),
            const SizedBox(width: 16),
            Expanded(
              child: Text(
                search,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyLarge?.copyWith(
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            AppIconButton(
              icon: AppIcon(Icons.close, size: 20, color: quiet),
              tooltip: tr('Remove {label}', {'label': search}),
              onPressed: () =>
                  ref.read(searchHistoryProvider.notifier).remove(search),
            ),
          ],
        ),
      ),
    );
  }
}

/// Changes which extension fills the page, at the end of the resting search
/// field. Its flower turns while the page is read.
class FeedSourceButton extends ConsumerWidget {
  const FeedSourceButton({super.key});

  Future<void> _choose(
    BuildContext context,
    WidgetRef ref,
    List<InstalledExtension> sources,
    InstalledExtension current,
  ) async {
    final options = ref.read(keptOptionsProvider.notifier);
    final chosen = await showMornyeContextMenu<String>(
      context: context,
      builder: (menu) => MornyeContextMenu(
        dense: true,
        groups: [
          [
            for (final source in sources)
              MornyeMenuAction(
                key: ValueKey('search-feed-${source.id}'),
                icon: null,
                leading: ExtensionProviderIcon(
                  extensionId: source.id,
                  iconPath: source.iconPath,
                  size: 22,
                ),
                label: source.displayName,
                selected: source.id == current.id,
                onPressed: () => Navigator.of(menu).pop(source.id),
              ),
          ],
        ],
      ),
    );
    if (chosen == null || chosen == current.id) return;
    unawaited(HapticFeedback.selectionClick());
    options.set(searchFeedSource, chosen);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sources = ref.watch(feedSourcesProvider);
    final current = ref.watch(feedSourceProvider);
    if (sources.length < 2 || current == null) return const SizedBox.shrink();
    final busy = ref.watch(
      exploreProvider.select((s) => s.isLoading && s.sections.isEmpty),
    );
    return MornyeMenuReturn(
      child: Builder(
        builder: (button) => IconButton(
          key: const ValueKey('search-feed-source'),
          tooltip: tr('Home feed provider'),
          padding: const EdgeInsets.all(4),
          onPressed: () => _choose(button, ref, sources, current),
          icon: _TurningBadge(
            turning: busy,
            color: Theme.of(context).colorScheme.tertiaryContainer,
            child: GlyphSwap(
              value: current.id,
              child: ExtensionProviderIcon(
                extensionId: current.id,
                iconPath: current.iconPath,
                size: 20,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A flower behind an extension's icon. It turns while the extension looks,
/// and runs out to an upright petal when it is done.
class _TurningBadge extends StatefulWidget {
  const _TurningBadge({
    required this.turning,
    required this.color,
    required this.child,
  });

  final bool turning;
  final Color color;
  final Widget child;

  @override
  State<_TurningBadge> createState() => _TurningBadgeState();
}

class _TurningBadgeState extends State<_TurningBadge>
    with SingleTickerProviderStateMixin {
  // Only the short ease out needs its own ticker. Loading can last as long
  // as the request, so the turn shares the decorative clock.
  late final _turn = DecorativePhase(const Duration(milliseconds: 4200))
    ..addListener(_rotate);
  late final _angle = AnimationController(vsync: this);
  double _offset = 0;
  bool _visible = true;
  bool _enabled = false;

  void _rotate() => _angle.value = (_offset + _turn.value) % 1;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _enabled =
        TickerMode.valuesOf(context).enabled &&
        !MediaQuery.disableAnimationsOf(context);
    _follow();
  }

  @override
  void didUpdateWidget(_TurningBadge oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.turning != widget.turning) _follow();
  }

  void _follow() {
    if (!_enabled || !_visible) {
      _turn.stop();
      _angle.value = 0;
    } else if (widget.turning) {
      if (_turn.isRunning) return;
      _angle.stop();
      _offset = _angle.value - _turn.value;
      _turn.start();
    } else if (_turn.isRunning) {
      _turn.stop();
      // Twelve petals: the next one is never far.
      final next = ((_angle.value * 12).floor() + 2) / 12;
      unawaited(
        _angle.animateTo(
          math.min(1, next),
          duration: MotionPace.duration(const Duration(milliseconds: 520)),
          curve: Curves.easeOutCubic,
        ),
      );
    }
  }

  @override
  void dispose() {
    _turn.dispose();
    _angle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => OnScreenListener(
    onChanged: (visible) {
      _visible = visible;
      _follow();
    },
    child: SizedBox.square(
      dimension: 40,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned.fill(
            child: RepaintBoundary(
              child: RotationTransition(
                turns: _angle,
                child: CustomPaint(painter: _FlowerPainter(widget.color)),
              ),
            ),
          ),
          widget.child,
        ],
      ),
    ),
  );
}

class _FlowerPainter extends CustomPainter {
  const _FlowerPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final middle = size.width / 2;
    canvas.drawPath(
      placePath(SoftShape.cookie12.path, middle, middle, middle, 0),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_FlowerPainter old) => old.color != color;
}
