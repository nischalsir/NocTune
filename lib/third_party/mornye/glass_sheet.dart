// From Mornye (lib/widgets/app_bottom_sheet.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder. Changed for NocTune:
// only the phone's glass sheet, whose handle keeps its shape.

import 'package:flutter/cupertino.dart'
    show CupertinoDynamicColor, kCupertinoModalBarrierColor;
import 'package:flutter/material.dart';

import '../../core/theme/app_look.dart';
import '../spotiflac/mornye_chrome.dart';
import 'material/material_popups.dart';
import 'motion.dart';

/// Opens a sheet of glass from the bottom of the screen, over everything.
Future<T?> showMornyeGlassSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
}) {
  if (context.isMaterialLook) {
    return showMaterialSheet(context, builder: builder);
  }
  final still = MediaQuery.disableAnimationsOf(context);
  return showModalBottomSheet<T>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    elevation: 0,
    barrierColor: CupertinoDynamicColor.resolve(
      kCupertinoModalBarrierColor,
      context,
    ),
    sheetAnimationStyle: still
        ? AnimationStyle.noAnimation
        : AnimationStyle(
            duration: MornyeMotion.standard.duration,
            curve: MornyeMotion.standard.curve,
            reverseDuration: MornyeMotion.fast.duration,
            reverseCurve: MornyeMotion.fast.leaving,
          ),
    // It can cover the screen, so its glass is the blur, not the lens.
    builder: (context) => MornyeGlassPanel.overlay(
      refracts: false,
      child: Builder(builder: builder),
    ),
  );
}

/// A sheet's handle, title and a line under it, above [child].
class MornyeSheetFrame extends StatelessWidget {
  const MornyeSheetFrame({
    super.key,
    required this.title,
    this.subtitle,
    required this.child,
  });

  final String title;
  final String? subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final secondary = theme.colorScheme.onSurfaceVariant;
    return SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              margin: const EdgeInsets.only(top: 12, bottom: 8),
              decoration: BoxDecoration(
                color: secondary.withValues(alpha: 0.4),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(24, 16, 24, subtitle == null ? 8 : 4),
            child: Semantics(
              header: true,
              child: Text(
                title,
                style: context.isMaterialLook
                    ? theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      )
                    : theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
              ),
            ),
          ),
          if (subtitle != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
              child: Text(
                subtitle!,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(color: secondary),
              ),
            ),
          Flexible(child: child),
        ],
      ),
    );
  }
}

/// For a sheet longer than the screen: opens at most of its height and grows
/// with a drag up, or closes with one down.
class MornyeScrollableSheet extends StatelessWidget {
  const MornyeScrollableSheet({super.key, required this.builder});

  final ScrollableWidgetBuilder builder;

  @override
  Widget build(BuildContext context) => DraggableScrollableSheet(
    expand: false,
    initialChildSize: 0.85,
    minChildSize: 0.5,
    maxChildSize: 0.95,
    snap: true,
    snapSizes: const [0.85],
    builder: builder,
  );
}
