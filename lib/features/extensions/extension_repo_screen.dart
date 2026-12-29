// Mornye's extension store (lib/screens/repo_tab.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune's own extensions.

import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/widgets/empty_state.dart';
import '../../core/widgets/pill_button.dart';
import '../../third_party/mornye/extension_row.dart';
import '../../third_party/mornye/settings_rows.dart';
import '../../third_party/spotiflac/mornye_chrome.dart';
import '../home/home_shelves.dart';
import '../settings/settings_page_frame.dart';
import 'extension_actions.dart';
import 'extension_controller.dart';
import 'extension_detail_page.dart';
import 'extension_models.dart';
import 'extension_provider_icon.dart';
import 'extension_repositories.dart';
import 'extension_repositories_page.dart';
import 'extensions_screen.dart';

enum _Category {
  all('All'),
  metadata('Metadata'),
  download('Download'),
  lyrics('Lyrics');

  const _Category(this.label);

  final String label;

  bool holds(InstalledExtension extension) => switch (this) {
    all => true,
    metadata => extension.hasMetadataProvider || extension.hasCustomSearch,
    download => extension.hasDownloadProvider,
    lyrics => extension.hasLyricsProvider,
  };
}

/// Every extension there is to have: the installed ones, with updates, the
/// built-in ones that were removed, and those of the user's repositories. The
/// Repo tab.
class ExtensionRepoScreen extends ConsumerStatefulWidget {
  const ExtensionRepoScreen({super.key});

  @override
  ConsumerState<ExtensionRepoScreen> createState() =>
      _ExtensionRepoScreenState();
}

class _ExtensionRepoScreenState extends ConsumerState<ExtensionRepoScreen> {
  final _search = TextEditingController();
  final _busy = <String>{};
  var _category = _Category.all;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_refresh());
    });
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _refresh() =>
      ref.read(extensionControllerProvider.notifier).checkForUpdates();

  Future<void> _get(BuildContext context, InstalledExtension extension) async {
    setState(() => _busy.add(extension.id));
    await installOrUpdateExtension(context, extension);
    if (mounted) setState(() => _busy.remove(extension.id));
  }

  @override
  Widget build(BuildContext context) {
    final installed = ref.watch(
      extensionControllerProvider.select((state) => state.extensions),
    );
    final installedIds = {for (final extension in installed) extension.id};
    final query = _search.text.trim().toLowerCase();
    final shown = [
      for (final extension in [
        ...installed,
        ...removedBuiltIns(installed),
        for (final (extension: offered, repository: _) in ref.watch(
          offeredExtensionsProvider,
        ))
          if (!installedIds.contains(offered.id)) offered.preview,
      ])
        if (_category.holds(extension) &&
            (extension.displayName.toLowerCase().contains(query) ||
                extension.description.toLowerCase().contains(query)))
          extension,
    ];

    return SettingsPageFrame(
      title: 'Extension Repo',
      onRefresh: _refresh,
      actions: [
        Builder(
          builder: (context) => HomeRoundButton(
            CupertinoIcons.square_stack_3d_up,
            label: 'Repositories',
            onTap: () =>
                openSettingsPage(context, const ExtensionRepositoriesPage()),
            blurBackdrop: true,
          ),
        ),
        // Opened from the page it leads to, back does the same.
        if (!Navigator.of(context).canPop())
          HomeRoundButton(
            CupertinoIcons.slider_horizontal_3,
            label: 'Manage extensions',
            onTap: () => openSettingsPage(context, const ExtensionsScreen()),
            blurBackdrop: true,
          ),
      ],
      slivers: [
        if (shown.isEmpty)
          SliverFillRemaining(
            hasScrollBody: false,
            child: EmptyState(
              icon: Icons.extension_outlined,
              title: 'No extensions found',
              message: 'Try another word or category.',
              action: PillButton(
                label: 'Clear filters',
                onTap: () => setState(() {
                  _search.clear();
                  _category = _Category.all;
                }),
              ),
            ),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            sliver: SliverList.separated(
              itemCount: shown.length,
              separatorBuilder: (context, _) => Divider(
                height: 1,
                thickness: .5,
                indent: 16 + extensionAvatarSize + 16,
                endIndent: 16,
                color: Theme.of(context).colorScheme.outlineVariant,
              ),
              itemBuilder: (context, index) {
                final extension = shown[index];
                return Material(
                  key: ValueKey(extension.id),
                  type: MaterialType.transparency,
                  child: _StoreRow(
                    extension: extension,
                    installed: installedIds.contains(extension.id),
                    busy: _busy.contains(extension.id),
                    onGet: () => _get(context, extension),
                  ),
                );
              },
            ),
          ),
      ],
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: SettingsSearchField(
            controller: _search,
            hint: 'Search extensions...',
            onChanged: (_) => setState(() {}),
          ),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            spacing: 8,
            children: [
              for (final category in _Category.values)
                MornyeFilterChip(
                  label: category.label,
                  selected: category == _category,
                  onTap: () => setState(() => _category = category),
                ),
            ],
          ),
        ),
        if (shown.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
            child: Builder(
              builder: (context) => Text(
                '${shown.length} extension${shown.length == 1 ? '' : 's'}',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _StoreRow extends StatelessWidget {
  const _StoreRow({
    required this.extension,
    required this.installed,
    required this.busy,
    required this.onGet,
  });

  final InstalledExtension extension;
  final bool installed;
  final bool busy;
  final VoidCallback onGet;

  @override
  Widget build(BuildContext context) => ExtensionRow(
    avatar: ExtensionProviderIcon(
      extensionId: extension.id,
      iconPath: extension.iconPath,
      size: extensionAvatarSize,
    ),
    title: extension.displayName,
    subtitle: Text(
      extension.description,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: Theme.of(context).textTheme.bodySmall
          ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
    ),
    trailingWidth: ExtensionStoreAction.width(context),
    trailing: ExtensionStoreAction(
      name: extension.displayName,
      version: extension.hasUpdate
          ? extension.latestVersion
          : extension.version,
      installed: installed,
      hasUpdate: extension.hasUpdate,
      busy: busy,
      onPressed: onGet,
    ),
    onTap: () => openSettingsPage(
      context,
      ExtensionDetailPage(extensionId: extension.id),
    ),
  );
}
