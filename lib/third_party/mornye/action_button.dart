// From Mornye (lib/widgets/app_action_button.dart and
// lib/widgets/app_choice_chip.dart), https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder. Changed for NocTune:
// only the phone's glass look, and the glass answers a finger as the round
// buttons do.

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_look.dart';
import '../spotiflac/mornye_chrome.dart';
import '../spotiflac/mornye_theme.dart';
import '../spotiflac/runtime_profile_provider.dart';
import 'glass_press.dart';
import 'material/look_icon.dart';

/// How a [MornyeActionButton] is filled.
enum MornyeActionKind {
  /// The main action: filled with the accent.
  prominent,

  /// Another action, inside a group or a sheet: a soft fill.
  tonal,

  /// Another action, on a page: glass over what is behind it.
  glass,

  /// Deletes something: filled with red.
  destructive,
}

/// A wide button with a word, and an icon before it if given.
class MornyeActionButton extends ConsumerWidget {
  const MornyeActionButton({
    super.key,
    required this.onPressed,
    required this.label,
    this.icon,
    this.kind = MornyeActionKind.prominent,
  });

  final VoidCallback? onPressed;
  final String label;
  final IconData? icon;
  final MornyeActionKind kind;

  Widget _material(ColorScheme scheme) {
    final child = FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(label, maxLines: 1),
    );
    final icon = this.icon == null ? null : LookIcon(this.icon, size: 20);
    return switch (kind) {
      MornyeActionKind.prominent || MornyeActionKind.destructive =>
        FilledButton.icon(
          onPressed: onPressed,
          icon: icon,
          label: child,
          style: FilledButton.styleFrom(
            minimumSize: const Size(48, 48),
            backgroundColor: kind == MornyeActionKind.destructive
                ? scheme.error
                : null,
            foregroundColor: kind == MornyeActionKind.destructive
                ? scheme.onError
                : null,
          ),
        ),
      MornyeActionKind.tonal || MornyeActionKind.glass =>
        FilledButton.tonalIcon(
          onPressed: onPressed,
          icon: icon,
          label: child,
          style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
        ),
    };
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    if (context.isMaterialLook) return _material(scheme);
    final fill = switch (kind) {
      MornyeActionKind.prominent => scheme.primary,
      MornyeActionKind.destructive =>
        scheme.brightness == Brightness.dark
            ? CupertinoColors.systemRed.darkColor
            : CupertinoColors.systemRed.highContrastColor,
      MornyeActionKind.tonal => MornyeTheme.controlFill(context),
      MornyeActionKind.glass => null,
    };
    final foreground = onPressed == null
        ? scheme.onSurfaceVariant.withValues(alpha: 0.5)
        : switch (kind) {
            MornyeActionKind.prominent => scheme.onPrimary,
            MornyeActionKind.destructive => Colors.white,
            _ => scheme.primary,
          };
    final action = CupertinoButton(
      minimumSize: const Size.square(48),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      borderRadius: BorderRadius.circular(28),
      color: fill,
      disabledColor: kind == MornyeActionKind.glass
          ? Colors.transparent
          : MornyeTheme.controlFill(context, enabled: false),
      onPressed: onPressed,
      child: IconTheme(
        data: IconThemeData(color: foreground, size: 20),
        // Shrinks rather than overflowing when the text is very large.
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[LookIcon(icon), const SizedBox(width: 8)],
              Text(
                label,
                maxLines: 1,
                style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                  color: foreground,
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -0.41,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return MornyeGlassPress(
      radius: 28,
      child: kind == MornyeActionKind.glass
          ? MornyeGlass.navigation(
              radius: 28,
              blurEnabled: ref.watch(mornyeBlurEnabledProvider),
              child: action,
            )
          : action,
    );
  }
}

/// One of a few choices next to each other.
class MornyeChoiceChip extends StatelessWidget {
  const MornyeChoiceChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onSelected,
    this.leading,
    this.exclusive = true,
  });

  final String label;
  final bool selected;
  final VoidCallback? onSelected;
  final Widget? leading;

  /// False where several can be chosen.
  final bool exclusive;

  @override
  Widget build(BuildContext context) {
    if (context.isMaterialLook) {
      return Semantics(
        inMutuallyExclusiveGroup: exclusive,
        child: FilterChip(
          avatar: leading,
          label: Text(label),
          selected: selected,
          onSelected: onSelected == null ? null : (_) => onSelected!(),
        ),
      );
    }
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      selected: selected,
      inMutuallyExclusiveGroup: exclusive,
      child: CupertinoButton(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        borderRadius: BorderRadius.circular(24),
        color: selected
            ? scheme.primary.withValues(alpha: 0.12)
            : MornyeTheme.controlFill(context),
        disabledColor: MornyeTheme.controlFill(context, enabled: false),
        onPressed: onSelected,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (leading != null) ...[leading!, const SizedBox(width: 8)],
            Text(
              label,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: onSelected == null
                    ? scheme.onSurfaceVariant
                    : selected
                    ? scheme.primary
                    : scheme.onSurface,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
