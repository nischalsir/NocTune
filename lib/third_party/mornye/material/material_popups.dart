// From Mornye (lib/widgets/app_bottom_sheet.dart, app_alert_dialog.dart and
// song_action_sheet.dart), https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder. Changed for NocTune: the Material
// sheet is Flutter's own on Mornye's spring, and menus keep NocTune's actions.

import 'package:flutter/material.dart';

import '../context_menu.dart';
import '../motion.dart';
import '../settings_rows.dart';
import 'look_icon.dart';
import 'material_springs.dart';

/// Opens a Material sheet from the bottom of the screen, over everything.
Future<T?> showMaterialSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  Color? backgroundColor,
  bool dismissible = true,
}) {
  final motion = MaterialMotion.surface(context);
  return showModalBottomSheet<T>(
    context: context,
    backgroundColor: backgroundColor,
    useRootNavigator: true,
    isScrollControlled: true,
    isDismissible: dismissible,
    enableDrag: dismissible,
    useSafeArea: true,
    clipBehavior: Clip.antiAlias,
    sheetAnimationStyle: MediaQuery.disableAnimationsOf(context)
        ? AnimationStyle.noAnimation
        : AnimationStyle(
            duration: motion.duration,
            curve: motion.curve,
            reverseDuration: MotionPace.duration(
              const Duration(milliseconds: 200),
            ),
            reverseCurve: Easing.standardAccelerate.flipped,
          ),
    builder: builder,
  );
}

/// A sheet's handle.
class MaterialSheetHandle extends StatelessWidget {
  const MaterialSheetHandle({super.key});

  @override
  Widget build(BuildContext context) => Center(
    child: Container(
      width: 40,
      height: 4,
      margin: const EdgeInsets.only(top: 12, bottom: 8),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.onSurfaceVariant
            .withValues(alpha: 0.4),
        borderRadius: BorderRadius.circular(2),
      ),
    ),
  );
}

/// Scales a dialog in on the spatial spring while it fades in, and lets it go
/// with a short fade.
Widget materialDialogTransition(
  BuildContext context,
  Animation<double> animation,
  Widget child,
) {
  final scale = MaterialMotion.spatial(context);
  return DualTransitionBuilder(
    animation: animation,
    forwardBuilder: (context, animation, child) => FadeTransition(
      opacity: animation.drive(
        CurveTween(curve: const Interval(0, 0.4, curve: Curves.easeOutCubic)),
      ),
      child: ScaleTransition(
        scale: animation.drive(
          Tween<double>(
            begin: 0.85,
            end: 1,
          ).chain(CurveTween(curve: scale.curve)),
        ),
        child: child,
      ),
    ),
    reverseBuilder: (context, animation, child) => FadeTransition(
      opacity: animation.drive(
        Tween<double>(
          begin: 1,
          end: 0,
        ).chain(CurveTween(curve: Easing.standardAccelerate)),
      ),
      child: child,
    ),
    child: child,
  );
}

/// A menu as a sheet: what it is about, its shortcuts as a row of buttons,
/// and its actions in groups of joined rows.
class MaterialMenuSheet extends StatelessWidget {
  const MaterialMenuSheet({
    super.key,
    required this.quickActions,
    required this.groups,
  });

  final List<MornyeMenuAction> quickActions;
  final List<List<MornyeMenuAction>> groups;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        if (quickActions.isNotEmpty)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: [
              for (final action in quickActions)
                Expanded(child: _shortcut(context, action)),
            ],
          ),
        for (final group in groups)
          if (group.isNotEmpty)
            SettingsGroup(
              margin: EdgeInsets.zero,
              children: [for (final action in group) _row(context, action)],
            ),
      ],
    ),
  );

  Widget _shortcut(BuildContext context, MornyeMenuAction action) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      key: action.key,
      children: [
        IconButton.filledTonal(
          isSelected: action.selected,
          tooltip: action.label,
          onPressed: action.onPressed,
          style: IconButton.styleFrom(minimumSize: const Size(56, 48)),
          icon: action.leading ?? LookIcon(action.icon),
        ),
        const SizedBox(height: 4),
        ExcludeSemantics(
          child: Text(
            action.label,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.labelMedium
                ?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ),
      ],
    );
  }

  Widget _row(BuildContext context, MornyeMenuAction action) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final color = action.destructive ? scheme.error : null;
    return ListTile(
      key: action.key,
      enabled: action.onPressed != null,
      selected: action.selected,
      onTap: action.onPressed,
      iconColor: color ?? scheme.onSurfaceVariant,
      textColor: color,
      leading:
          action.leading ??
          (action.icon == null ? null : LookIcon(action.icon)),
      title: Text(action.label),
      subtitle: action.subtitle == null ? null : Text(action.subtitle!),
      trailing: action.disclosure
          ? const Icon(Icons.chevron_right_rounded)
          : null,
    );
  }
}
