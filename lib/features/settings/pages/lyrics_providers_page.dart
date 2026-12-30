// From Mornye (lib/screens/settings/lyrics_provider_priority_page.dart,
// lib/widgets/priority_settings_scaffold.dart and
// lib/widgets/reorderable_priority_item.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune: it lists the
// extensions that have lyrics and LRCLIB.

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/tr.dart';
import '../../../third_party/mornye/material/look_icon.dart';
import '../../../third_party/mornye/settings_rows.dart';
import '../../../third_party/mornye/switch.dart';
import '../../extensions/extension_provider_icon.dart';
import '../../home/home_shelves.dart';
import '../../lyrics/lyrics_providers.dart';
import '../../lyrics/lyrics_settings.dart';
import '../settings_actions.dart';
import '../settings_page_frame.dart';

/// Which lyrics providers are asked, and in what order.
class LyricsProvidersPage extends ConsumerStatefulWidget {
  const LyricsProvidersPage({super.key});

  @override
  ConsumerState<LyricsProvidersPage> createState() =>
      _LyricsProvidersPageState();
}

class _LyricsProvidersPageState extends ConsumerState<LyricsProvidersPage> {
  late List<LyricsProviderEntry> _saved = ref.read(
    lyricsProvidersInOrderProvider,
  );
  late List<LyricsProviderEntry> _enabled = [
    for (final provider in _saved)
      if (provider.enabled) provider,
  ];
  late List<LyricsProviderEntry> _disabled = [
    for (final provider in _saved)
      if (!provider.enabled) provider,
  ];

  List<LyricsProviderEntry> get _order => [..._enabled, ..._disabled];

  void _turn(BuildContext context, LyricsProviderEntry provider) {
    if (provider.enabled && _enabled.length == 1) {
      showSettingsMessage(
        context,
        tr('At least one provider must remain enabled'),
      );
      return;
    }
    final turned = provider.turned(on: !provider.enabled);
    setState(() {
      _enabled = [
        for (final other in _enabled)
          if (other != provider) other,
        if (turned.enabled) turned,
      ];
      _disabled = [
        for (final other in _disabled)
          if (other != provider) other,
        if (!turned.enabled) turned,
      ];
    });
  }

  void _save(BuildContext context) {
    ref
        .read(lyricsSettingsProvider.notifier)
        .set(LyricsSettings.providers, encodeLyricsProviders(_order));
    setState(() => _saved = _order);
    showSettingsMessage(context, tr('Lyrics provider priority saved'));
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
          message: [tr('You have unsaved changes that will be lost.')],
          confirm: tr('Discard'),
        );
        if (discard && mounted) navigator.pop();
      },
      child: SettingsPageFrame(
        title: tr('Lyrics Provider Priority'),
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
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
              // In the page's own type scale, which starts below it.
              child: Builder(
                builder: (context) => Text(
                  tr(
                    'Enable, disable and reorder lyrics sources. Providers are tried top-to-bottom until lyrics are found.',
                  ),
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: SettingsSectionHeader(
              tr('Enabled ({count})', {'count': _enabled.length}),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            sliver: SliverReorderableList(
              itemCount: _enabled.length,
              onReorderStart: (_) => HapticFeedback.selectionClick(),
              onReorderItem: (from, to) => setState(() {
                _enabled = [..._enabled];
                _enabled.insert(to, _enabled.removeAt(from));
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
              itemBuilder: (context, index) => _ProviderRow(
                key: ValueKey(_enabled[index].id),
                provider: _enabled[index],
                index: index,
                onToggle: () => _turn(context, _enabled[index]),
              ),
            ),
          ),
          if (_disabled.isNotEmpty) ...[
            SliverToBoxAdapter(
              child: SettingsSectionHeader(
                tr('Disabled ({count})', {'count': _disabled.length}),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: SliverList.list(
                children: [
                  for (final provider in _disabled)
                    Builder(
                      builder: (context) => _ProviderRow(
                        key: ValueKey(provider.id),
                        provider: provider,
                        onToggle: () => _turn(context, provider),
                      ),
                    ),
                ],
              ),
            ),
          ],
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(top: 8),
              child: SettingsInfoCard(
                message: tr('At least one provider must remain enabled.'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A provider with its switch: numbered and dragged while it is asked, dimmed
/// while it is not.
class _ProviderRow extends StatelessWidget {
  const _ProviderRow({
    super.key,
    required this.provider,
    this.index,
    required this.onToggle,
  });

  final LyricsProviderEntry provider;

  /// Its place in the order; null while it is off.
  final int? index;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final index = this.index;
    final first = index == 0;
    final row = Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 6, 4, 6),
      child: Row(
        children: [
          Container(
            width: 28,
            height: 28,
            alignment: Alignment.center,
            decoration: index == null
                ? null
                : BoxDecoration(
                    color: first
                        ? colors.primary.withValues(alpha: .2)
                        : colors.surfaceContainerHighest,
                    shape: BoxShape.circle,
                  ),
            child: index == null
                ? null
                : Text(
                    '${index + 1}',
                    textScaler: TextScaler.noScaling,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: first ? colors.primary : colors.onSurfaceVariant,
                    ),
                  ),
          ),
          const SizedBox(width: 12),
          if (provider.id == kLrcLib)
            LookIcon(CupertinoIcons.quote_bubble, size: 32, color: colors.primary)
          else
            ExtensionProviderIcon(
              extensionId: provider.id,
              iconPath: provider.iconPath,
              size: 32,
            ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  provider.name,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    fontWeight: FontWeight.w500,
                  ),
                ),
                Text(
                  tr(
                    provider.id == kLrcLib
                        ? 'Open-source synced lyrics database'
                        : 'Extension provider',
                  ),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Semantics(
            label: provider.name,
            child: MornyeSwitch(
              value: provider.enabled,
              onChanged: (_) => onToggle(),
            ),
          ),
          if (index == null)
            const SizedBox(width: 12, height: 48)
          else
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
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Opacity(
        opacity: index == null ? .6 : 1,
        child: Material(
          color: colors.surfaceContainer,
          borderRadius: BorderRadius.circular(16),
          child: index == null
              ? row
              : ReorderableDelayedDragStartListener(index: index, child: row),
        ),
      ),
    );
  }
}
