// Mornye's provider order (lib/screens/settings/provider_priority_list_page.dart
// and lib/widgets/reorderable_priority_item.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune, which keeps one
// order for everything extensions do.

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/tr.dart';
import '../../third_party/mornye/material/look_icon.dart';
import '../../third_party/mornye/settings_rows.dart';
import '../home/home_shelves.dart';
import '../settings/settings_actions.dart';
import '../settings/settings_page_frame.dart';
import 'extension_actions.dart';
import 'extension_controller.dart';
import 'extension_models.dart';
import 'extension_provider_icon.dart';

/// Puts the extensions in the order they are asked in.
class ExtensionPriorityPage extends ConsumerStatefulWidget {
  const ExtensionPriorityPage({super.key});

  @override
  ConsumerState<ExtensionPriorityPage> createState() =>
      _ExtensionPriorityPageState();
}

class _ExtensionPriorityPageState extends ConsumerState<ExtensionPriorityPage> {
  late List<InstalledExtension> _saved = ref
      .read(extensionControllerProvider)
      .extensions;
  late List<InstalledExtension> _order = _saved;

  Future<void> _save(BuildContext context) async {
    final order = _order;
    String message;
    try {
      await ref.read(extensionControllerProvider.notifier).setPriority([
        for (final extension in order) extension.id,
      ]);
      message = tr('Provider priority saved');
      if (mounted) setState(() => _saved = order);
    } on Exception catch (error) {
      message = tr("Couldn't save the order: {extensionError}", {
        'extensionError': extensionError(error),
      });
    }
    if (context.mounted) showSettingsMessage(context, message);
  }

  @override
  Widget build(BuildContext context) {
    final changed = !listEquals(_order, _saved);
    return PopScope(
      canPop: !changed,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final navigator = Navigator.of(context);
        final discard = await confirmSetting(
          context,
          title: tr('Discard Changes?'),
          message: [
            tr('You have unsaved changes. Do you want to discard them?'),
          ],
          confirm: tr('Discard'),
        );
        if (discard && mounted) navigator.pop();
      },
      child: SettingsPageFrame(
        title: tr('Provider Priority'),
        actions: [
          if (changed)
            Builder(
              builder: (context) => HomeRoundButton(
                CupertinoIcons.check_mark,
                label: tr('Save'),
                onTap: () => _save(context),
                blurBackdrop: true,
              ),
            ),
        ],
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
              // In the page's own type scale, which starts below it.
              child: Builder(
                builder: (context) => Text(
                  tr(
                    'Drag to reorder. Search, downloads and lyrics ask the '
                    'extensions from top to bottom.',
                  ),
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            sliver: SliverReorderableList(
              itemCount: _order.length,
              onReorderStart: (_) => HapticFeedback.selectionClick(),
              onReorderItem: (from, to) => setState(() {
                _order = [..._order];
                _order.insert(to, _order.removeAt(from));
              }),
              // The row being dragged lifts off the list.
              proxyDecorator: (child, _, animation) => AnimatedBuilder(
                animation: animation,
                builder: (context, child) => Transform.scale(
                  scale: 1 + 0.03 * Curves.easeOut.transform(animation.value),
                  child: child,
                ),
                child: child,
              ),
              itemBuilder: (context, index) => _PriorityRow(
                key: ValueKey(_order[index].id),
                extension: _order[index],
                index: index,
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.only(top: 8),
              child: SettingsInfoCard(
                message: tr('Extensions that are turned off are passed over.'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A numbered row, dragged by its handle or by a long press anywhere on it.
class _PriorityRow extends StatelessWidget {
  const _PriorityRow({super.key, required this.extension, required this.index});

  final InstalledExtension extension;
  final int index;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final first = index == 0;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: colors.surfaceContainer,
        borderRadius: BorderRadius.circular(16),
        child: ReorderableDelayedDragStartListener(
          index: index,
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 6, 4, 6),
            child: Row(
              children: [
                Container(
                  width: 28,
                  height: 28,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: first
                        ? colors.primary.withValues(alpha: .2)
                        : colors.surfaceContainerHighest,
                    shape: BoxShape.circle,
                  ),
                  child: Text(
                    '${index + 1}',
                    textScaler: TextScaler.noScaling,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: first ? colors.primary : colors.onSurfaceVariant,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                ExtensionProviderIcon(
                  extensionId: extension.id,
                  iconPath: extension.iconPath,
                  size: 32,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        extension.displayName,
                        style: theme.textTheme.bodyLarge?.copyWith(
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      Text(
                        extension.enabled
                            ? tr('Extension')
                            : tr('Extension · Off'),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                ReorderableDragStartListener(
                  index: index,
                  child: SizedBox.square(
                    dimension: 48,
                    child: LookIcon(
                      CupertinoIcons.line_horizontal_3,
                      color: colors.onSurfaceVariant,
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
