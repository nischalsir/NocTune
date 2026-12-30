// From Mornye (lib/models/home_shortcut.dart and lib/screens/home_tab_intro.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune: its
// own pages.

import 'dart:async';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/kept_options.dart';
import '../../core/tr.dart';
import '../../third_party/mornye/context_menu.dart';
import '../../third_party/mornye/material/cover_kick.dart';
import '../../third_party/mornye/material/expressive_pressable.dart';
import '../../third_party/mornye/material/look_icon.dart';
import '../../third_party/mornye/material/material_layer.dart';
import '../../third_party/mornye/material/steady_page_route.dart';
import '../equalizer/equalizer_screen.dart';
import '../extensions/extension_downloads_screen.dart';
import '../library/collection_actions.dart';
import '../library/collection_screen.dart';

import '../library/wishlist.dart';
import '../settings/pages/statistics_page.dart';
import 'home_pins.dart';
import 'home_pins_shelf.dart';

/// An action the Material Home can offer under Top Picks. The settings store
/// the value's name, so renaming one drops it from saved choices.
enum HomeShortcut {
  shuffle(Icons.shuffle),
  equalizer(Icons.graphic_eq),
  listeningStats(Icons.insights),
  loved(Icons.favorite_border),
  wishlist(Icons.add_circle_outline),
  downloads(Icons.download_outlined);

  const HomeShortcut(this.icon);

  final IconData icon;

  /// The most shortcuts Home shows.
  static const slotCount = 4;

  /// Stands in the saved names for a slot the person emptied.
  static const removedName = 'none';

  static const defaults = [shuffle, equalizer, listeningStats, loved];

  String get label => switch (this) {
    shuffle => tr('Shuffle library'),
    equalizer => tr('Equalizer'),
    listeningStats => tr('Listening statistics'),
    loved => tr('Favourites'),
    wishlist => tr('Wishlist'),
    downloads => tr('Downloads'),
  };

  /// The shortcuts named in [names], in order: [slotCount] of them, less one
  /// for each [removedName]. Unknown names and repeats give way to the first
  /// defaults not chosen yet.
  static List<HomeShortcut> resolve(List<String> names) {
    final chosen = <HomeShortcut>[];
    var slots = slotCount;
    for (final name in names) {
      if (chosen.length == slots) break;
      if (name == removedName) {
        slots--;
        continue;
      }
      final shortcut = values.asNameMap()[name];
      if (shortcut != null && !chosen.contains(shortcut)) chosen.add(shortcut);
    }
    for (final shortcut in [...defaults, ...values]) {
      if (chosen.length == slots) break;
      if (!chosen.contains(shortcut)) chosen.add(shortcut);
    }
    return chosen;
  }

  /// [shortcuts] as settings store them: their names, then [removedName]
  /// for each slot left empty.
  static List<String> names(List<HomeShortcut> shortcuts) => [
    for (final shortcut in shortcuts.take(slotCount)) shortcut.name,
    for (var slot = shortcuts.length; slot < slotCount; slot++) removedName,
  ];

  /// [current] with [picked] in [slot]. A shortcut already on Home trades
  /// places with the one it replaces, so picking also reorders.
  static List<HomeShortcut> place(
    List<HomeShortcut> current,
    int slot,
    HomeShortcut picked,
  ) {
    final next = [...current];
    final previous = next.indexOf(picked);
    if (previous >= 0) next[previous] = next[slot];
    next[slot] = picked;
    return next;
  }
}

/// The shortcuts on Home, by name, one after the other.
const homeShortcutsOption = KeptOption('home_shortcuts', '');

final homeShortcutsProvider = Provider<List<HomeShortcut>>((ref) {
  final saved = ref.watch(
    keptOptionsProvider.select((options) => options.of(homeShortcutsOption)),
  );
  return HomeShortcut.resolve(saved.isEmpty ? const [] : saved.split(','));
});

/// The shortcuts, then the pins, as one row of quiet pills that scrolls
/// sideways from the page margin to the screen's edges.
class HomeShortcutPills extends ConsumerWidget {
  const HomeShortcutPills({
    super.key,
    required this.inset,
    required this.showPins,
  });

  final double inset;
  final bool showPins;

  void _keep(WidgetRef ref, List<HomeShortcut> shortcuts) => ref
      .read(keptOptionsProvider.notifier)
      .set(homeShortcutsOption, HomeShortcut.names(shortcuts).join(','));

  void _open(BuildContext context, WidgetRef ref, HomeShortcut shortcut) {
    final page = switch (shortcut) {
      HomeShortcut.shuffle => null,
      HomeShortcut.equalizer => const EqualizerScreen(),
      HomeShortcut.listeningStats => const StatisticsPage(),
      HomeShortcut.loved => const FavouritesScreen(),
      HomeShortcut.wishlist => const WishlistPage(),
      HomeShortcut.downloads => const ExtensionDownloadsScreen(),
    };
    if (page != null) {
      Navigator.of(context).push(SteadyPageRoute<void>(builder: (_) => page));
      return;
    }
    CoverKick.maybeOf(context)?.kick(context);
    unawaited(ref.read(audioHandlerProvider).shuffleLibrary?.call());
  }

  /// "Add shortcut", while a slot is empty and a shortcut is left to add.
  LibraryAction? _add(
    BuildContext context,
    WidgetRef ref,
    List<HomeShortcut> shortcuts,
  ) {
    if (shortcuts.length >= HomeShortcut.slotCount) return null;
    return libraryAction(Icons.add, tr('Add shortcut'), () async {
      final picked = await _choose(context, tr('Add shortcut'), [
        for (final shortcut in HomeShortcut.values)
          if (!shortcuts.contains(shortcut)) shortcut,
      ]);
      if (picked != null) _keep(ref, [...shortcuts, picked]);
    });
  }

  void _menu(
    BuildContext context,
    WidgetRef ref,
    List<HomeShortcut> shortcuts,
    int slot,
  ) => showLibraryMenu(
    context,
    groups: [
      [
        libraryAction(Icons.swap_horiz, tr('Change shortcut'), () async {
          final picked = await _choose(
            context,
            tr('Change shortcut'),
            HomeShortcut.values,
            subtitle: tr(
              'A shortcut already on Home swaps places with this one',
            ),
            selected: shortcuts[slot],
          );
          if (picked == null) return;
          _keep(ref, HomeShortcut.place(shortcuts, slot, picked));
        }),
        ?_add(context, ref, shortcuts),
        libraryAction(
          Icons.remove_circle_outline,
          tr('Remove shortcut'),
          () => _keep(ref, [...shortcuts]..removeAt(slot)),
        ),
      ],
      [
        if (!listEquals(shortcuts, HomeShortcut.defaults))
          libraryAction(
            Icons.restart_alt,
            tr('Reset shortcuts'),
            () => _keep(ref, HomeShortcut.defaults),
          ),
      ],
    ],
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shortcuts = ref.watch(homeShortcutsProvider);
    final pills = [
      for (final (index, shortcut) in shortcuts.indexed)
        HomePill(
          key: ValueKey(shortcut),
          label: shortcut.label,
          icon: shortcut.icon,
          onTap: () => _open(context, ref, shortcut),
          onMenu: (pill) => _menu(pill, ref, shortcuts, index),
        ),
      if (showPins)
        for (final pin in ref.watch(homePinsProvider))
          HomePinPill(
            key: ValueKey(pin),
            pin: pin,
            // The way back to a shortcut once the last one was removed.
            more: (pill) => [?_add(pill, ref, shortcuts)],
          ),
    ];
    return SingleChildScrollView(
      key: const ValueKey('home-shortcut-pills'),
      scrollDirection: Axis.horizontal,
      padding: EdgeInsets.symmetric(horizontal: inset),
      child: Row(spacing: context.tokens.gapSm, children: pills),
    );
  }
}

Future<HomeShortcut?> _choose(
  BuildContext context,
  String title,
  List<HomeShortcut> choices, {
  String? subtitle,
  HomeShortcut? selected,
}) => showMornyeContextMenu<HomeShortcut>(
  context: context,
  builder: (menu) => MornyeContextMenu(
    dense: true,
    groups: [
      [
        for (final choice in choices)
          MornyeMenuAction(
            icon: choice == selected ? Icons.check : choice.icon,
            label: choice.label,
            subtitle: choice == selected ? subtitle : null,
            onPressed: () => Navigator.of(menu).pop(choice),
          ),
      ],
    ],
  ),
);

/// One pill of the row: an accent glyph or a small cover, and a name.
class HomePill extends StatelessWidget {
  const HomePill({
    super.key,
    required this.label,
    required this.onTap,
    required this.onMenu,
    this.icon,
    this.leading,
  });

  final String label;
  final IconData? icon;

  /// Stands in for the glyph: a pin's cover.
  final Widget? leading;
  final VoidCallback onTap;

  /// Opens the menu out of the pill.
  final ValueChanged<BuildContext> onMenu;

  /// A pin's cover inside the pill.
  static const thumbnailSize = 32.0;

  /// The widest a pill grows before its name ends in an ellipsis.
  static const _maxWidth = 240.0;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final tokens = context.tokens;
    final leading = this.leading;
    return Semantics(
      button: true,
      child: ExpressivePressable(
        color: colorScheme.surfaceContainerLow,
        shape: const StadiumBorder(),
        onTap: onTap,
        onLongPress: () => onMenu(context),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: tokens.minTouchTarget,
            maxWidth: _maxWidth,
          ),
          child: Padding(
            // A cover sits as far from the ends as from the top and bottom; a
            // glyph gets the pill's usual side padding.
            padding: EdgeInsetsDirectional.fromSTEB(
              leading == null ? tokens.gapLg : tokens.gapSm,
              0,
              tokens.gapLg + tokens.gapXs,
              0,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                // The glyph takes the accent, as an assist chip's.
                leading ?? LookIcon(icon, size: 20, color: colorScheme.primary),
                SizedBox(width: leading == null ? tokens.gapSm : 10),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      color: colorScheme.onSurface,
                      fontWeight: FontWeight.w600,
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
