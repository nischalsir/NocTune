// After Mornye (lib/widgets/settings_group.dart, SettingsSegmentedChoice),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder. Changed for NocTune:
// the connected button group is drawn here rather than by
// material_3_expressive.

import 'package:flutter/material.dart';

import 'material_press.dart';
import 'material_springs.dart';

/// A few choices side by side as one group of joined buttons: the chosen one
/// is a filled pill, and the others keep tight corners where they meet.
class MaterialSegmentedChoice extends StatelessWidget {
  const MaterialSegmentedChoice({
    super.key,
    required this.labels,
    required this.selectedIndex,
    required this.onChanged,
  });

  final List<String> labels;
  final int selectedIndex;
  final ValueChanged<int> onChanged;

  static const _height = 48.0;
  static const _end = Radius.circular(_height / 2);
  static const _inner = Radius.circular(8);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final style = Theme.of(context).textTheme.labelLarge!;
    final shape = MaterialMotion.spatialFast(context);
    final color = MaterialMotion.effects(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        spacing: 2,
        children: [
          for (final (index, label) in labels.indexed)
            Expanded(
              child: MergeSemantics(
                child: Semantics(
                  button: true,
                  selected: index == selectedIndex,
                  inMutuallyExclusiveGroup: true,
                  child: MaterialPressGive(
                    builder: (context, onHighlightChanged) {
                      final chosen = index == selectedIndex;
                      final radius = BorderRadiusDirectional.horizontal(
                        start: chosen || index == 0 ? _end : _inner,
                        end: chosen || index == labels.length - 1
                            ? _end
                            : _inner,
                      ).resolve(Directionality.of(context));
                      // The spring passes its end; a corner can't.
                      return TweenAnimationBuilder<BorderRadius?>(
                        tween: BorderRadiusTween(end: radius),
                        duration: shape.duration,
                        curve: Curves.easeOutCubic,
                        builder: (context, radius, _) => TweenAnimationBuilder(
                          tween: ColorTween(
                            end: chosen
                                ? scheme.primary
                                : scheme.surfaceContainerHighest,
                          ),
                          duration: color.duration,
                          curve: color.curve,
                          builder: (context, fill, _) => Material(
                            color: fill,
                            borderRadius: radius,
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              onTap: () => onChanged(index),
                              onHighlightChanged: onHighlightChanged,
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  minHeight: _height,
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 6,
                                  ),
                                  child: Center(
                                    child: Text(
                                      label,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: style.copyWith(
                                        color: chosen
                                            ? scheme.onPrimary
                                            : scheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
