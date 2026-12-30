// From Mornye (lib/widgets/app_icon_setting.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder's parent. Changed for NocTune:
// the tiles draw NocTune's own icon.

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/tr.dart';
import '../glass_press.dart';
import '../material/look_icon.dart';
import '../motion.dart';
import '../opening/opening_beat.dart';
import '../settings_rows.dart';
import 'app_icon_provider.dart';
import 'app_icon_variant.dart';

/// The Appearance group "App icon": the launcher icons and "Match the app
/// color". Hidden where the icon cannot change.
class AppIconSetting extends ConsumerWidget {
  const AppIconSetting({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(appIconSupportedProvider).asData?.value != true) {
      return const SizedBox.shrink();
    }
    final settings = ref.watch(appIconProvider);
    final notifier = ref.read(appIconProvider.notifier);
    final theme = Theme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsSectionHeader(tr('App icon')),
        SettingsGroup(
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AppIconChoices(
                    selected: settings.icon,
                    onSelected: notifier.choose,
                  ),
                  const SizedBox(height: 12),
                  // Android swaps the launcher entry once the person leaves.
                  Text(
                    tr(
                      'The icon changes once you leave the app. Some home '
                      'screens then need it added again.',
                    ),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            SettingsSwitchItem(
              title: tr('Match the app color'),
              subtitle: tr('Uses the icon closest to the app’s color'),
              value: settings.matchAppColor,
              onChanged: notifier.setMatchAppColor,
            ),
          ],
        ),
      ],
    );
  }
}

/// The icon tiles in a grid that fits the group, the chosen one marked.
class AppIconChoices extends StatelessWidget {
  const AppIconChoices({
    super.key,
    required this.selected,
    required this.onSelected,
  });

  final AppIconVariant selected;
  final ValueChanged<AppIconVariant> onSelected;

  static const double _gap = 12;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      // Four to a row, as on a home screen; three when four would fall
      // under a 48 point target. The columns spread across the group.
      final width = constraints.maxWidth;
      var columns = 4;
      if ((width - (columns - 1) * _gap) / columns < 48) columns = 3;
      final size = ((width - (columns - 1) * _gap) / columns).clamp(48.0, 60.0);
      final spacing = columns * size >= width
          ? _gap
          : (width - columns * size) / (columns - 1);
      return Wrap(
        spacing: spacing,
        runSpacing: _gap,
        children: [
          for (final icon in AppIconVariant.values)
            AppIconTile(
              key: ValueKey('app-icon-${icon.id}'),
              icon: icon,
              size: size,
              selected: icon == selected,
              onTap: () => onSelected(icon),
            ),
        ],
      );
    },
  );
}

/// One launcher icon, drawn from its colours.
class AppIconTile extends StatelessWidget {
  const AppIconTile({
    super.key,
    required this.icon,
    required this.size,
    required this.selected,
    required this.onTap,
  });

  final AppIconVariant icon;
  final double size;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final still = MediaQuery.disableAnimationsOf(context);
    // On a light page a hairline keeps the white tile's edge.
    final side =
        icon == AppIconVariant.white && scheme.brightness == Brightness.light
        ? BorderSide(color: scheme.outlineVariant)
        : BorderSide.none;
    return Semantics(
      button: true,
      selected: selected,
      label: icon.label,
      onTap: onTap,
      excludeSemantics: true,
      child: Tooltip(
        message: icon.label,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            // The tile gives under the finger, as the swatches above it.
            MornyeGlassPress(
              radius: size * .225,
              child: GestureDetector(
                onTap: onTap,
                child: ClipPath(
                  clipper: ShapeBorderClipper(shape: _shape(BorderSide.none)),
                  child: DecoratedBox(
                    position: DecorationPosition.foreground,
                    decoration: ShapeDecoration(shape: _shape(side)),
                    child: CustomPaint(
                      size: Size.square(size),
                      painter: _IconPainter(icon),
                    ),
                  ),
                ),
              ),
            ),
            // A check on a white disc in the corner, so the chosen icon stays
            // in view.
            PositionedDirectional(
              end: size * 0.05,
              bottom: size * 0.05,
              child: IgnorePointer(
                child: AnimatedOpacity(
                  opacity: selected ? 1 : 0,
                  duration: still ? Duration.zero : MornyeMotion.fast.duration,
                  curve: MornyeMotion.fast.curve,
                  child: AnimatedScale(
                    scale: selected ? 1 : 0.6,
                    duration: still
                        ? Duration.zero
                        : MornyeMotion.fast.duration,
                    curve: MornyeMotion.fast.curve,
                    child: Container(
                      padding: const EdgeInsets.all(1),
                      decoration: const BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                      ),
                      child: LookIcon(
                        CupertinoIcons.check_mark_circled_solid,
                        size: 18,
                        color: scheme.primary,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  ShapeBorder _shape(BorderSide side) => RoundedSuperellipseBorder(
    borderRadius: BorderRadius.circular(size * 0.225),
    side: side,
  );
}

class _IconPainter extends CustomPainter {
  const _IconPainter(this.icon);

  final AppIconVariant icon;

  @override
  void paint(Canvas canvas, Size size) {
    final tile = RRect.fromRectAndRadius(Offset.zero & size, Radius.zero);
    OpeningMark(icon)
      ..paintTile(canvas, tile, 1)
      ..paint(canvas, size.center(Offset.zero), size.height * .5, 1, (
        left: 0,
        right: 0,
        middle: 0,
      ));
  }

  @override
  bool shouldRepaint(_IconPainter old) => old.icon != icon;
}
