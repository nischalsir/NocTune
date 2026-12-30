// From Mornye (lib/widgets/extension_row.dart and the store's rows in
// lib/screens/repo_tab.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder. Changed for NocTune:
// only the phone's glass style; the group around a row draws its lines.

import 'package:flutter/cupertino.dart'
    show CupertinoActivityIndicator, CupertinoIcons;
import 'package:flutter/material.dart';

import '../../core/tr.dart';
import '../spotiflac/mornye_theme.dart';
import 'material/look_icon.dart';

/// How large an extension's icon is in a row.
const extensionAvatarSize = 44.0;

/// A row for one extension: its icon, name and description, and a control at
/// the end.
class ExtensionRow extends StatelessWidget {
  const ExtensionRow({
    super.key,
    required this.avatar,
    required this.title,
    required this.subtitle,
    this.trailing,
    this.trailingWidth,
    this.onTap,
  });

  /// Narrowest title, at the default text size, that a [trailing] beside the
  /// text may leave.
  static const _minTitleWidth = 140.0;

  final Widget avatar;
  final String title;
  final Widget subtitle;
  final Widget? trailing;

  /// The widest [trailing] of the list. When set, [trailing] moves under the
  /// subtitle where it would leave the title too narrow, on every row alike.
  final double? trailingWidth;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final trailing = this.trailing;
    final trailingWidth = this.trailingWidth;

    Widget content({required bool below}) => Row(
      crossAxisAlignment: below
          ? CrossAxisAlignment.start
          : CrossAxisAlignment.center,
      children: [
        avatar,
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                style: theme.textTheme.bodyLarge?.copyWith(
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 2),
              subtitle,
              if (below && trailing != null) ...[
                const SizedBox(height: 8),
                trailing,
              ],
            ],
          ),
        ),
        if (!below && trailing != null) ...[
          const SizedBox(width: 12),
          trailing,
        ],
      ],
    );

    return InkWell(
      onTap: onTap,
      splashColor: theme.colorScheme.primary.withValues(alpha: .12),
      highlightColor: MornyeTheme.controlFill(context),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: trailing == null || trailingWidth == null
            ? content(below: false)
            : LayoutBuilder(
                builder: (context, constraints) => content(
                  below:
                      constraints.maxWidth -
                          extensionAvatarSize -
                          16 -
                          trailingWidth -
                          12 <
                      MediaQuery.textScalerOf(context).scale(_minTitleWidth),
                ),
              ),
      ),
    );
  }
}

/// The end of a row in the store: a small capsule that installs or updates,
/// or a quiet Installed, with the version under it.
class ExtensionStoreAction extends StatelessWidget {
  const ExtensionStoreAction({
    super.key,
    required this.name,
    required this.version,
    required this.installed,
    required this.hasUpdate,
    required this.busy,
    required this.onPressed,
  });

  final String name;
  final String version;
  final bool installed;
  final bool hasUpdate;
  final bool busy;

  /// Installs or updates it.
  final VoidCallback onPressed;

  /// The room the widest of these takes.
  static double width(BuildContext context) {
    final painter = TextPainter(
      text: TextSpan(
        text: tr('Installed'),
        style: Theme.of(context).textTheme.labelLarge,
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final width = painter.width + 24 + 32;
    painter.dispose();
    return width;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    if (busy) {
      return const Padding(
        padding: EdgeInsets.symmetric(horizontal: 24, vertical: 8),
        child: CupertinoActivityIndicator(),
      );
    }
    final label = hasUpdate ? tr('Update') : tr('Install');
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (installed && !hasUpdate)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              LookIcon(
                CupertinoIcons.check_mark,
                size: 13,
                color: colors.onSurfaceVariant,
              ),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  tr('Installed'),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          )
        else
          Semantics(
            button: true,
            label: '$label $name',
            onTap: onPressed,
            excludeSemantics: true,
            child: FilledButton(
              onPressed: onPressed,
              style: FilledButton.styleFrom(
                shape: const StadiumBorder(),
                backgroundColor: MornyeTheme.controlFill(context),
                foregroundColor: colors.primary,
                elevation: 0,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                minimumSize: const Size(72, 30),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                textStyle: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              child: Text(label),
            ),
          ),
        const SizedBox(height: 3),
        Text(
          'v$version',
          style: theme.textTheme.labelSmall?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}
