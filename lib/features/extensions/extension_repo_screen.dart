// Mornye's extension store (lib/screens/repo_tab.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune's own extensions.

import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_look.dart';
import '../../core/tr.dart';
import '../../core/widgets/empty_state.dart';
import '../../core/widgets/pill_button.dart';
import '../../third_party/mornye/extension_row.dart';
import '../../third_party/mornye/settings_rows.dart';
import '../../third_party/spotiflac/mornye_chrome.dart';
import '../home/home_shelves.dart';
import '../profile/profile_avatar.dart';
import '../settings/settings_page_frame.dart';
import 'extension_actions.dart';
import 'extension_controller.dart';
import 'extension_detail_page.dart';
import 'extension_models.dart';
import 'extension_provider_icon.dart';
import 'extension_repositories.dart';
import 'extension_repositories_page.dart';
import 'shelf/shelf_page.dart';

enum _Category {
  all('All'),
  metadata('Metadata'),
  download('Download'),
  lyrics('Lyrics');

  const _Category(this._label);

  final String _label;
  String get label => tr(_label);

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
class ExtensionRepoScreen extends StatelessWidget {
  const ExtensionRepoScreen({super.key, this.onOpenSettings});

  /// Given to the tab, whose title ends with the profile picture as those of
  /// the other tabs do.
  final VoidCallback? onOpenSettings;

  @override
  Widget build(BuildContext context) => context.isMaterialLook
      ? ShelfPage(onOpenSettings: onOpenSettings)
      : _GlassRepo(onOpenSettings: onOpenSettings);
}

class _GlassRepo extends ConsumerStatefulWidget {
  const _GlassRepo({this.onOpenSettings});

  final VoidCallback? onOpenSettings;

  @override
  ConsumerState<_GlassRepo> createState() => _GlassRepoState();
}

class _GlassRepoState extends ConsumerState<_GlassRepo> {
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

    final repositories = Builder(
      builder: (context) => HomeRoundButton(
        CupertinoIcons.link,
        label: tr('Repositories'),
        onTap: () =>
            openSettingsPage(context, const ExtensionRepositoriesPage()),
        blurBackdrop: true,
      ),
    );
    return SettingsPageFrame(
      title: tr('Extension Repo'),
      onRefresh: _refresh,
      header: switch (widget.onOpenSettings) {
        final open? => Builder(
          builder: (context) => _titleRow(context, repositories, open),
        ),
        null => null,
      },
      actions: [if (widget.onOpenSettings == null) repositories],
      slivers: [
        if (shown.isEmpty)
          SliverFillRemaining(
            hasScrollBody: false,
            child: EmptyState(
              icon: CupertinoIcons.square_grid_2x2,
              title: tr('No extensions found'),
              message: tr('Try another word or category.'),
              action: PillButton(
                label: tr('Clear filters'),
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
            hint: tr('Search extensions...'),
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
                extensionCount(shown.length),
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

Widget _titleRow(
  BuildContext context,
  Widget repositories,
  VoidCallback onOpenSettings,
) => Padding(
  // The picture has 6 of its own around it.
  padding: EdgeInsetsDirectional.fromSTEB(
    homeInset,
    MediaQuery.paddingOf(context).top + 6,
    homeInset - 6,
    8,
  ),
  child: ConstrainedBox(
    constraints: const BoxConstraints(minHeight: 56),
    child: Row(
      children: [
        Expanded(
          child: Semantics(
            header: true,
            // Smaller where the language needs more room.
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                tr('Extension Repo'),
                key: const ValueKey('repo-title'),
                maxLines: 1,
                style: Theme.of(context).textTheme.headlineMedium
                    ?.copyWith(letterSpacing: -0.7),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        repositories,
        const SizedBox(width: 6),
        HomeProfileButton(onTap: onOpenSettings),
      ],
    ),
  ),
);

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
