import 'package:flutter/cupertino.dart' show CupertinoButton, CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/audio_format.dart';
import '../../core/tr.dart';
import '../../third_party/mornye/action_button.dart';
import '../../third_party/mornye/glass_sheet.dart';
import '../../third_party/mornye/material/look_icon.dart';
import '../home/home_shelves.dart' show homeInset;
import 'library_view.dart';

/// Lets the listener choose which songs, or albums, are listed.
Future<void> showLibraryFilter(BuildContext context) {
  final theme = Theme.of(context);
  return showMornyeGlassSheet<void>(
    context,
    builder: (_) => Theme(data: theme, child: const _FilterSheet()),
  );
}

class _FilterSheet extends ConsumerStatefulWidget {
  const _FilterSheet();

  @override
  ConsumerState<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends ConsumerState<_FilterSheet> {
  late var _filter = ref.read(libraryViewProvider).filter;

  Widget _choices<T extends Object>(
    String title,
    Map<T, String> choices,
    T? selected,
    ValueChanged<T?> onSelected,
  ) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: Theme.of(context).textTheme.titleSmall
              ?.copyWith(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            MornyeChoiceChip(
              label: tr('All'),
              selected: selected == null,
              exclusive: true,
              onSelected: () => onSelected(null),
            ),
            for (final MapEntry(key: value, value: label) in choices.entries)
              MornyeChoiceChip(
                label: label,
                selected: value == selected,
                exclusive: true,
                onSelected: () => onSelected(value),
              ),
          ],
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final codecs = {
      for (final track in ref.watch(allTracksProvider).value ?? const [])
        ?track.codec as String?,
    }.toList()..sort();
    return MornyeSheetFrame(
      title: tr('Filter'),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _choices(
                    tr('Quality'),
                    {
                      for (final value in QualityFilter.values)
                        value: value.label,
                    },
                    _filter.quality,
                    (value) => setState(
                      () => _filter = LibraryFilter(
                        quality: value,
                        format: _filter.format,
                        metadata: _filter.metadata,
                      ),
                    ),
                  ),
                  if (codecs.isNotEmpty)
                    _choices(
                      tr('Format'),
                      {for (final codec in codecs) codec: codecLabel(codec)},
                      _filter.format,
                      (value) => setState(
                        () => _filter = LibraryFilter(
                          quality: _filter.quality,
                          format: value,
                          metadata: _filter.metadata,
                        ),
                      ),
                    ),
                  _choices(
                    tr('Details'),
                    {
                      for (final value in MetadataFilter.values)
                        value: value.label,
                    },
                    _filter.metadata,
                    (value) => setState(
                      () => _filter = LibraryFilter(
                        quality: _filter.quality,
                        format: _filter.format,
                        metadata: value,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
            child: Row(
              children: [
                if (_filter.count > 0) ...[
                  Expanded(
                    child: MornyeActionButton(
                      label: tr('Reset'),
                      kind: MornyeActionKind.tonal,
                      onPressed: () =>
                          setState(() => _filter = const LibraryFilter()),
                    ),
                  ),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: MornyeActionButton(
                    label: tr('Apply'),
                    kind: MornyeActionKind.prominent,
                    onPressed: () {
                      ref
                          .read(libraryViewProvider.notifier)
                          .change((view) => view.copyWith(filter: _filter));
                      Navigator.of(context).pop();
                    },
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The line over a list: how many there are, how they are sorted, and what
/// narrows them down.
class LibraryListBar extends ConsumerWidget {
  const LibraryListBar({
    super.key,
    required this.count,
    required this.sort,
    required this.onSort,
    this.filter = true,
    this.grid,
    this.onGrid,
  });

  final String count;

  /// The name of the current order.
  final String sort;
  final VoidCallback onSort;

  /// Offers the library's filter.
  final bool filter;

  /// Whether the list shows covers, when it can show either.
  final bool? grid;
  final VoidCallback? onGrid;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final filters = ref.watch(
      libraryViewProvider.select((v) => v.filter.count),
    );

    Widget button(
      IconData icon,
      String tooltip,
      VoidCallback onPressed, {
      String? label,
      int badge = 0,
    }) => Tooltip(
      message: tooltip,
      excludeFromSemantics: true,
      child: Semantics(
        label: tooltip,
        excludeSemantics: true,
        button: true,
        onTap: onPressed,
        child: CupertinoButton(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          minimumSize: const Size.square(44),
          onPressed: onPressed,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Badge(
                isLabelVisible: badge > 0,
                label: Text('$badge'),
                backgroundColor: colors.primary,
                textColor: colors.onPrimary,
                child: LookIcon(icon, size: 20, color: colors.primary),
              ),
              if (label != null) ...[
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colors.primary,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );

    return Padding(
      // The buttons bring 8 of their own.
      padding: const EdgeInsetsDirectional.fromSTEB(homeInset, 4, homeInset - 8, 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              count,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
          Flexible(
            flex: 2,
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: button(
                CupertinoIcons.arrow_up_arrow_down,
                tr('Sort: {sort}', {'sort': sort}),
                onSort,
                label: sort,
              ),
            ),
          ),
          if (filter)
            button(
              CupertinoIcons.line_horizontal_3_decrease,
              tr('Filter'),
              () => showLibraryFilter(context),
              badge: filters,
            ),
          if (grid case final grid?)
            button(
              grid
                  ? CupertinoIcons.list_bullet
                  : CupertinoIcons.square_grid_2x2,
              grid ? tr('Show as list') : tr('Show as grid'),
              onGrid!,
            ),
        ],
      ),
    );
  }
}
