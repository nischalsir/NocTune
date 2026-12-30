// From Mornye (lib/widgets/mornye_library_sections.dart and
// lib/widgets/album_detail_header.dart), https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder. Changed for NocTune:
// only the phone's layout, with NocTune's words and profile picture.

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/tr.dart';
import '../spotiflac/mornye_chrome.dart';
import '../spotiflac/runtime_profile_provider.dart';
import 'context_menu.dart';
import 'glass_press.dart';
import 'material/look_icon.dart';
import 'motion.dart';

/// A button of a [MornyeActionCapsule]. [onPressed] is given the button's
/// own context, for a menu to open from.
typedef MornyeCapsuleAction = ({
  IconData icon,
  String label,
  void Function(BuildContext button) onPressed,
});

/// Toolbar buttons sharing one glass capsule, level with the round button
/// that goes back. A single one is round.
class MornyeActionCapsule extends ConsumerWidget {
  const MornyeActionCapsule({super.key, required this.actions});

  final List<MornyeCapsuleAction> actions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return MornyeGlassPress(
      radius: 22,
      child: MornyeGlass.navigation(
        radius: 22,
        tintColor: dark ? Colors.black : Colors.white,
        tintOpacity: dark ? 0.45 : 0.55,
        blurEnabled: ref.watch(mornyeBlurEnabledProvider),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: actions.length > 1 ? 2 : 0),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final action in actions)
                // The capsule is not round, so a button's menu has no round
                // drop: it presses the glyph back instead.
                MornyeMenuReturn(
                  child: Builder(
                    builder: (button) => Tooltip(
                      message: action.label,
                      excludeFromSemantics: true,
                      child: Semantics(
                        label: action.label,
                        child: CupertinoButton(
                          padding: EdgeInsets.zero,
                          minimumSize: const Size.square(44),
                          onPressed: () => action.onPressed(button),
                          child: LookIcon(
                            action.icon,
                            size: 22,
                            color: colors.onSurface,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The library title's trailing controls: Search and Edit in one glass
/// capsule beside the [profile] picture, and one accent Done button while
/// the rows are edited. [swap] runs from 0 at rest to 1 while editing.
class MornyeLibraryHeaderControls extends StatelessWidget {
  const MornyeLibraryHeaderControls({
    super.key,
    required this.swap,
    required this.editing,
    required this.onSearch,
    required this.onEdit,
    required this.onDone,
    required this.profile,
  });

  /// The capsule of two 44 pt symbols, a 6 pt gap and the 56 pt picture.
  static const double width = 154;

  final Animation<double> swap;
  final bool editing;
  final VoidCallback onSearch;
  final VoidCallback onEdit;
  final VoidCallback onDone;
  final Widget profile;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final rest = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        MornyeActionCapsule(
          actions: [
            (
              icon: CupertinoIcons.search,
              label: tr('Search the library'),
              onPressed: (_) => onSearch(),
            ),
            (
              icon: CupertinoIcons.list_bullet,
              label: tr('Edit sections'),
              onPressed: (_) => onEdit(),
            ),
          ],
        ),
        const SizedBox(width: 6),
        profile,
      ],
    );
    // In the picture's place, as large as the picture.
    final done = Tooltip(
      message: tr('Done'),
      child: SizedBox.square(
        dimension: 56,
        child: Center(
          child: SizedBox.square(
            dimension: 44,
            child: MornyeGlassPress(
              radius: 22,
              child: CupertinoButton(
                padding: EdgeInsets.zero,
                minimumSize: const Size.square(44),
                borderRadius: BorderRadius.circular(22),
                color: colors.primary,
                onPressed: onDone,
                child: LookIcon(
                  CupertinoIcons.check_mark,
                  size: 22,
                  color: colors.onPrimary,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return AnimatedBuilder(
      animation: swap,
      builder: (context, _) {
        // The glass morph spring passes its target a little: scale follows
        // it, opacity stops at the ends.
        final t = swap.value;
        final shown = t.clamp(0.0, 1.0);
        final end = AlignmentDirectional.centerEnd.resolve(
          Directionality.of(context),
        );
        return Stack(
          alignment: AlignmentDirectional.centerEnd,
          children: [
            if (shown < 1)
              KeyedSubtree(
                key: const ValueKey('rest'),
                child: IgnorePointer(
                  ignoring: editing,
                  child: ExcludeSemantics(
                    excluding: editing,
                    child: Opacity(
                      opacity: 1 - shown,
                      child: Transform.scale(
                        scale: 1 - 0.15 * t,
                        alignment: end,
                        child: rest,
                      ),
                    ),
                  ),
                ),
              ),
            if (shown > 0)
              KeyedSubtree(
                key: const ValueKey('done'),
                child: IgnorePointer(
                  ignoring: !editing,
                  child: ExcludeSemantics(
                    excluding: !editing,
                    child: Opacity(
                      opacity: shown,
                      child: Transform.scale(
                        scale: 0.6 + 0.4 * t,
                        // Still a picture while the spring passes its end.
                        filterQuality: t != 1 ? FilterQuality.low : null,
                        child: done,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// One row of the library's first page. While [edit] runs toward 1 a
/// selection circle slides in before the icon and the chevron gives way to
/// a drag handle.
class MornyeLibrarySectionRow extends StatelessWidget {
  const MornyeLibrarySectionRow({
    super.key,
    this.index = 0,
    required this.icon,
    required this.label,
    required this.edit,
    required this.editing,
    required this.onOpen,
    this.checked = true,
    this.onToggle,
    this.badge = 0,
    this.editable = true,
    this.onMoveUp,
    this.onMoveDown,
  });

  /// Space before the icon, inside the row, so a dragged row has a margin.
  static const double padding = 12;

  static const double _iconSize = 26;
  static const double _titleGap = 13;
  static const double _rowHeight = 51;
  static const double _labelSize = 17;
  static const double _circleGap = 16;

  final int index;
  final IconData icon;
  final String label;
  final Animation<double> edit;

  /// Whether the rows are being edited; [edit] may still be on its way.
  final bool editing;
  final VoidCallback? onOpen;

  /// Whether the section shows outside editing.
  final bool checked;
  final VoidCallback? onToggle;

  /// A count shown before the chevron when above zero.
  final int badge;

  /// A row that is not a section, such as an action, leaves while editing.
  final bool editable;
  final VoidCallback? onMoveUp;
  final VoidCallback? onMoveDown;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return AnimatedBuilder(
      animation: edit,
      builder: (context, _) {
        final t = edit.value.clamp(0.0, 1.0);
        // An unchecked section is listed only while editing.
        final presence = editable ? (checked ? 1.0 : t) : 1 - t;
        if (presence == 0) return const SizedBox.shrink();
        final slot = editable ? t : 0.0;
        final tile = ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: padding),
          minTileHeight: _rowHeight,
          minVerticalPadding: 8,
          minLeadingWidth: _iconSize,
          horizontalTitleGap: _titleGap,
          leading: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Sits past the leading edge and slides in as the slot opens.
              Align(
                alignment: AlignmentDirectional.centerEnd,
                widthFactor: slot,
                child: Opacity(
                  opacity: slot,
                  child: Padding(
                    padding: const EdgeInsetsDirectional.only(end: _circleGap),
                    child: MornyeSelectionCircle(checked: checked),
                  ),
                ),
              ),
              LookIcon(icon, color: colors.onSurface, size: _iconSize),
            ],
          ),
          title: Text(
            label,
            style: Theme.of(context).textTheme.bodyLarge
                ?.copyWith(fontSize: _labelSize),
          ),
          trailing: editable
              ? SizedBox(
                  height: 44,
                  child: Stack(
                    alignment: AlignmentDirectional.centerEnd,
                    children: [
                      Opacity(
                        opacity: 1 - slot,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (badge > 0) ...[
                              Badge(
                                label: Text('$badge'),
                                backgroundColor: colors.primary,
                                textColor: colors.onPrimary,
                              ),
                              const SizedBox(width: 8),
                            ],
                            LookIcon(
                              CupertinoIcons.forward,
                              size: 18,
                              color: colors.onSurfaceVariant.withValues(
                                alpha: 0.6,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Opacity(
                        opacity: slot,
                        child: ExcludeSemantics(
                          child: ReorderableDragStartListener(
                            index: index,
                            enabled: editing,
                            child: SizedBox.square(
                              dimension: 44,
                              child: Align(
                                alignment: AlignmentDirectional.centerEnd,
                                child: LookIcon(
                                  CupertinoIcons.line_horizontal_3,
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                )
              : null,
          onTap: editing ? onToggle : onOpen,
        );
        final row = Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Material(
              type: MaterialType.transparency,
              child: editable
                  ? ReorderableDelayedDragStartListener(
                      index: index,
                      enabled: editing,
                      child: Semantics(
                        checked: editing ? checked : null,
                        customSemanticsActions: editing
                            ? {
                                CustomSemanticsAction(label: tr('Move up')):
                                    ?onMoveUp,
                                CustomSemanticsAction(label: tr('Move down')):
                                    ?onMoveDown,
                              }
                            : null,
                        child: tile,
                      ),
                    )
                  : tile,
            ),
            // Starts under the label, wherever the label sits.
            Divider(
              height: 1,
              indent:
                  padding +
                  _iconSize +
                  _titleGap +
                  (MornyeSelectionCircle.size + _circleGap) * slot,
              endIndent: padding,
            ),
          ],
        );
        return ClipRect(
          child: Align(
            alignment: AlignmentDirectional.topStart,
            heightFactor: presence,
            child: Opacity(opacity: presence, child: row),
          ),
        );
      },
    );
  }
}

/// A filled accent circle with a check, or an empty ring.
class MornyeSelectionCircle extends StatelessWidget {
  const MornyeSelectionCircle({super.key, required this.checked});

  static const double size = 24;

  final bool checked;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return TweenAnimationBuilder<double>(
      tween: Tween(end: checked ? 1 : 0),
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : MornyeMotion.fast.duration,
      curve: MornyeMotion.fast.curve,
      builder: (context, value, _) {
        final fill = value.clamp(0.0, 1.0);
        return Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: colors.primary.withValues(alpha: fill),
            border: Border.all(
              color: Color.lerp(colors.outline, colors.primary, fill)!,
              width: 1.5,
            ),
          ),
          child: fill == 0
              ? null
              : Opacity(
                  opacity: fill,
                  child: Transform.scale(
                    scale: 0.5 + 0.5 * value,
                    child: LookIcon(
                      CupertinoIcons.check_mark,
                      size: 14,
                      color: colors.onPrimary,
                    ),
                  ),
                ),
        );
      },
    );
  }
}
