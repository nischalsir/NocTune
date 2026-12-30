import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

import '../../core/widgets/artwork.dart';
import '../../third_party/mornye/library_rows.dart';
import '../../third_party/mornye/material/look_icon.dart';
import '../../third_party/spotiflac/mornye_theme.dart';
import '../home/home_shelves.dart' show homeInset;

/// A row for a playlist, artist, genre or folder: its cover, its name and
/// what is in it.
class CollectionRow extends StatelessWidget {
  const CollectionRow({
    super.key,
    required this.cover,
    required this.title,
    this.subtitle,
    this.chevron = true,
    this.divider = false,
    this.selected,
    this.onTap,
    this.onMenu,
  });

  static const double coverSize = 56;

  final Widget cover;
  final String title;
  final String? subtitle;
  final bool chevron;

  /// A line under the row, from where its text starts.
  final bool divider;

  /// Whether the row is picked, while rows are being selected.
  final bool? selected;
  final VoidCallback? onTap;

  /// Given the row's own context when it is held.
  final ValueChanged<BuildContext>? onMenu;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final selected = this.selected;
    final onMenu = selected == null ? this.onMenu : null;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          selected: selected,
          button: onTap != null,
          child: InkWell(
            onTap: onTap,
            onLongPress: onMenu == null ? null : () => onMenu(context),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: homeInset,
                vertical: 8,
              ),
              child: Row(
                children: [
                  if (selected != null) ...[
                    MornyeSelectionCircle(checked: selected),
                    const SizedBox(width: 12),
                  ],
                  cover,
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyLarge,
                        ),
                        if (subtitle != null)
                          Text(
                            subtitle!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (chevron && selected == null) ...[
                    const SizedBox(width: 8),
                    LookIcon(
                      CupertinoIcons.forward,
                      size: 18,
                      color: colors.onSurfaceVariant.withValues(alpha: 0.6),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
        if (divider)
          const Divider(
            height: 1,
            indent: homeInset + coverSize + 16,
            endIndent: homeInset,
          ),
      ],
    );
  }
}

/// A tile the size and shape of a cover, with a glyph in its place.
class CollectionIcon extends StatelessWidget {
  const CollectionIcon(
    this.icon, {
    super.key,
    this.size = CollectionRow.coverSize,
    this.color,
  });

  final IconData icon;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: MornyeTheme.controlFill(context),
      borderRadius: BorderRadius.circular(8),
    ),
    child: LookIcon(
      icon,
      size: size * 0.43,
      color: color ?? Theme.of(context).colorScheme.onSurfaceVariant,
    ),
  );
}

/// As many columns of covers as fit at 160 wide, and never fewer than two.
class CoverGrid extends StatelessWidget {
  const CoverGrid({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
  });

  final int itemCount;
  final Widget Function(BuildContext context, int index, double width)
  itemBuilder;

  static const double _gap = 20;

  @override
  Widget build(BuildContext context) {
    final caption = MediaQuery.textScalerOf(context).scale(16) * 3.2 + 8;
    return SliverLayoutBuilder(
      builder: (context, constraints) {
        final room = constraints.crossAxisExtent - 2 * homeInset;
        final columns = (room / 160).floor().clamp(2, 8);
        final width = (room - (columns - 1) * _gap) / columns;
        return SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: homeInset),
          sliver: SliverGrid.builder(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              crossAxisSpacing: _gap,
              mainAxisSpacing: 16,
              mainAxisExtent: width + caption,
            ),
            itemCount: itemCount,
            itemBuilder: (context, index) => itemBuilder(context, index, width),
          ),
        );
      },
    );
  }
}

/// An album, or a song, as its cover with two lines under it.
class CoverTile extends StatelessWidget {
  const CoverTile({
    super.key,
    required this.artPath,
    required this.title,
    required this.subtitle,
    required this.size,
    this.cover,
    this.badge,
    this.isCurrent = false,
    this.selected,
    required this.onTap,
    this.onMenu,
  });

  static const double radius = 8;

  final String? artPath;
  final String title;
  final String subtitle;
  final double size;

  /// Drawn in place of the picture at [artPath].
  final Widget? cover;

  /// A word in the corner of the cover.
  final String? badge;
  final bool isCurrent;

  /// Whether the tile is picked, while tiles are being selected.
  final bool? selected;

  /// Both are given the tile's own context, which a page grows out of and a
  /// menu opens from.
  final ValueChanged<BuildContext> onTap;
  final ValueChanged<BuildContext>? onMenu;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final selected = this.selected;
    final onMenu = selected == null ? this.onMenu : null;
    return Semantics(
      button: true,
      selected: selected,
      label: subtitle.isEmpty ? title : '$title, $subtitle',
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(radius),
        onTap: () => onTap(context),
        onLongPress: onMenu == null ? null : () => onMenu(context),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Stack(
              children: [
                cover ?? Artwork(path: artPath, size: size, radius: radius),
                if (badge case final badge?)
                  PositionedDirectional(
                    start: 4,
                    top: 4,
                    child: Container(
                      constraints: BoxConstraints(maxWidth: size - 8),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: colors.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        badge,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                if (selected != null)
                  PositionedDirectional(
                    end: 8,
                    bottom: 8,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: colors.surface.withValues(alpha: 0.7),
                      ),
                      child: MornyeSelectionCircle(checked: selected),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: isCurrent ? colors.primary : colors.onSurface,
                fontWeight: FontWeight.w500,
              ),
            ),
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
