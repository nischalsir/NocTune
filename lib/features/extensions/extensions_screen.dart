// Mornye's Extensions settings (lib/screens/settings/extensions_page.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune's own extensions.

import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart'
    show CupertinoActivityIndicator, CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/tr.dart';
import '../../core/widgets/noc_dialog.dart';
import '../../core/widgets/pill_button.dart';
import '../../third_party/mornye/extension_row.dart';
import '../../third_party/mornye/settings_rows.dart';
import '../../third_party/mornye/switch.dart';
import '../search/search_screen.dart';
import '../settings/settings_page_frame.dart';
import 'extension_actions.dart';
import 'extension_controller.dart';
import 'extension_detail_page.dart';
import 'extension_health.dart';
import 'extension_models.dart';
import 'extension_priority_page.dart';
import 'extension_provider_icon.dart';
import 'extension_repo_screen.dart';
import 'extension_repositories.dart';
import 'extension_repositories_page.dart';

/// Manages the extension packages (`.spotiflac-ext`, `.sflx`, `.mornye-ext`)
/// on the device: which are on, in what order they are asked, and how more
/// are added.
class ExtensionsScreen extends ConsumerStatefulWidget {
  const ExtensionsScreen({super.key});

  @override
  ConsumerState<ExtensionsScreen> createState() => _ExtensionsScreenState();
}

enum _Task { file, address, scan, update }

class _ExtensionsScreenState extends ConsumerState<ExtensionsScreen> {
  _Task? _task;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(
        ref.read(extensionControllerProvider.notifier).checkForUpdates(),
      );
      // Also those that are turned on while the page is open.
      ref.listenManual(
        extensionControllerProvider.select((state) => state.extensions),
        (_, extensions) {
          final health = ref.read(extensionHealthProvider.notifier);
          for (final extension in extensions) {
            if (extension.enabled) unawaited(health.check(extension));
          }
        },
        fireImmediately: true,
      );
    });
  }

  /// Runs [work], one at a time, and shows what it returns.
  Future<void> _run(
    BuildContext context,
    _Task task,
    String failure,
    Future<String> Function(ExtensionController controller) work,
  ) async {
    if (_task != null) return;
    setState(() => _task = task);
    String message;
    try {
      message = await work(ref.read(extensionControllerProvider.notifier));
    } on Exception catch (error) {
      message = '$failure: ${extensionError(error)}';
    }
    if (mounted) setState(() => _task = null);
    if (context.mounted) showSettingsMessage(context, message);
  }

  Future<void> _installFiles(BuildContext context) async {
    final picked = await FilePicker.pickFiles(type: FileType.any);
    if (picked.isEmpty || !context.mounted) return;
    final paths = [
      for (final file in picked)
        if (file.path case final path?
            when const [
              '.mornye-ext',
              '.spotiflac-ext',
              '.sflx',
            ].any(file.name.toLowerCase().endsWith))
          path,
    ];
    if (paths.length < picked.length) {
      showSettingsMessage(
        context,
        tr('Please select .mornye-ext, .spotiflac-ext or .sflx files'),
      );
      return;
    }
    await _run(context, _Task.file, tr('Failed to install extension'), (
      controller,
    ) async {
      var installed = 0;
      Exception? failure;
      for (final path in paths) {
        try {
          await controller.installFile(path);
          installed++;
        } on Exception catch (error) {
          failure ??= error;
        }
      }
      if (installed == 0) throw failure!;
      if (failure != null) {
        return tr('Installed {installed} of {paths} extensions', {
          'installed': installed,
          'paths': paths.length,
        });
      }
      return installed == 1
          ? tr('Extension installed successfully')
          : tr('{installed} extensions installed successfully', {
              'installed': installed,
            });
    });
  }

  Future<void> _installFromAddress(BuildContext context) async {
    final url = await showNocDialog<String>(
      context,
      builder: (_) => const _AddressDialog(),
    );
    if (url == null || !context.mounted) return;
    await _run(context, _Task.address, tr("Couldn't install from there"), (
      controller,
    ) async {
      final before = _count;
      await controller.installFromUrl(url);
      final added = _count - before;
      return added > 1
          ? tr('{added} extensions installed successfully', {'added': added})
          : tr('Extension installed successfully');
    });
  }

  int get _count => ref.read(extensionControllerProvider).extensions.length;

  Future<void> _scan(BuildContext context) => _run(
    context,
    _Task.scan,
    tr("Couldn't search this device"),
    (controller) async {
      final added = await controller.discoverOnDevice();
      return switch (added) {
        > 1 => tr('{added} extensions installed successfully', {
          'added': added,
        }),
        1 => tr('Extension installed successfully'),
        _ => tr('No new extension files found on this device'),
      };
    },
  );

  Future<void> _updateAll(BuildContext context) => _run(
    context,
    _Task.update,
    tr("Couldn't update extensions"),
    (controller) async {
      final available = await controller.checkForUpdates();
      await controller.updateFromRegistry();
      final left = ref
          .read(extensionControllerProvider)
          .extensions
          .where((extension) => extension.hasUpdate)
          .length;
      final updated = available - left;
      return available == 0
          ? tr('No updates found')
          : left == 0
          ? tr(
              '{count, plural, =1{1 extension updated} other{{count} extensions updated}}',
              {'count': updated},
            )
          : tr(
              'Updated {updated} of {available} extensions. Check your '
              'connection and try again.',
              {'updated': updated, 'available': available},
            );
    },
  );

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(extensionControllerProvider);
    final extensions = state.extensions;
    final updates = extensions.where((e) => e.hasUpdate).length;
    final repositories = ref.watch(extensionRepositoriesProvider).length;

    return SettingsPageFrame(
      title: tr('Extensions'),
      children: [
        SettingsSectionHeader(tr('Provider Priority')),
        SettingsGroup(
          dividerIndent: 52,
          children: [
            Builder(
              builder: (context) => Opacity(
                opacity: extensions.length > 1 ? 1 : .5,
                child: SettingsItem(
                  icon: CupertinoIcons.arrow_up_arrow_down,
                  title: tr('Provider Priority'),
                  subtitle: extensions.length > 1
                      ? tr('Set the order extensions are asked in')
                      : tr('Needs two extensions or more'),
                  onTap: extensions.length > 1
                      ? () => openSettingsPage(
                          context,
                          const ExtensionPriorityPage(),
                        )
                      : null,
                ),
              ),
            ),
            const _SearchProviderItem(),
          ],
        ),
        SettingsSectionHeader(tr('Installed Extensions')),
        if (extensions.isEmpty)
          state.loading
              ? const Padding(
                  padding: EdgeInsets.all(32),
                  child: CupertinoActivityIndicator(),
                )
              : SettingsInfoCard(
                  icon: CupertinoIcons.square_grid_2x2,
                  title: tr('No extensions installed'),
                  message: tr(
                    'Install one from the Extension Repo, or from a file.',
                  ),
                )
        else
          SettingsGroup(
            dividerIndent: 16 + extensionAvatarSize + 16,
            children: [
              for (final extension in extensions)
                _InstalledRow(key: ValueKey(extension.id), extension),
            ],
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
          child: SettingsSearchTarget(
            label: tr('Install Extension'),
            child: Builder(
              builder: (context) => PillButton(
                icon: CupertinoIcons.add,
                label: _task == _Task.file
                    ? tr('Installing...')
                    : tr('Install Extension'),
                onTap: _task == null ? () => _installFiles(context) : null,
              ),
            ),
          ),
        ),
        Builder(
          builder: (context) => SettingsGroup(
            dividerIndent: 52,
            children: [
              SettingsItem(
                icon: CupertinoIcons.square_grid_2x2,
                title: tr('Extension Repo'),
                subtitle: tr('Browse every extension and what it brings'),
                onTap: () =>
                    openSettingsPage(context, const ExtensionRepoScreen()),
              ),
              SettingsItem(
                icon: CupertinoIcons.square_stack_3d_up,
                title: tr('Repositories'),
                subtitle: repositories == 0
                    ? tr('Where extensions come from')
                    : tr('The built-in one and {repositories} more', {
                        'repositories': repositories,
                      }),
                onTap: () => openSettingsPage(
                  context,
                  const ExtensionRepositoriesPage(),
                ),
              ),
              SettingsItem(
                icon: CupertinoIcons.link,
                title: tr('Install from an address'),
                subtitle: tr('A repository or a link to an extension file'),
                showChevron: false,
                busy: _task == _Task.address,
                onTap: () => _installFromAddress(context),
              ),
              SettingsItem(
                icon: CupertinoIcons.folder,
                title: tr('Search this device'),
                subtitle: tr(
                  'Finds extension files in Download, Documents and '
                  'Music',
                ),
                showChevron: false,
                busy: _task == _Task.scan,
                onTap: () => _scan(context),
              ),
              SettingsItem(
                icon: CupertinoIcons.arrow_2_circlepath,
                title: tr('Update extensions'),
                subtitle: switch (updates) {
                  0 => tr('Looks for newer versions and gets them'),
                  1 => tr('1 update available'),
                  _ => tr('{updates} updates available', {'updates': updates}),
                },
                showChevron: false,
                busy: _task == _Task.update,
                onTap: () => _updateAll(context),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        SettingsInfoCard(
          tone: SettingsInfoTone.warning,
          message: tr(
            'Extensions can add new metadata and download providers. Only '
            'install extensions from trusted sources.',
          ),
        ),
      ],
    );
  }
}

class _InstalledRow extends ConsumerWidget {
  const _InstalledRow(this.extension, {super.key});

  final InstalledExtension extension;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = Theme.of(context).colorScheme;
    final failed = extension.status == 'error';
    final health = !extension.enabled
        ? null
        : ref.watch(
            extensionHealthProvider.select((all) => all[extension.id]?.status),
          );
    return ExtensionRow(
      avatar: ExtensionProviderIcon(
        extensionId: extension.id,
        iconPath: extension.iconPath,
        size: extensionAvatarSize,
      ),
      title: extension.displayName,
      subtitle: Text.rich(
        failed
            ? TextSpan(
                text: extension.errorMessage ?? tr('Error loading extension'),
              )
            : TextSpan(
                text: 'v${extension.version}',
                children: [
                  if (extension.hasUpdate)
                    TextSpan(
                      text: tr(' · Update available'),
                      style: TextStyle(color: colors.primary),
                    ),
                  if (health != null)
                    TextSpan(
                      text: ' · ${health.label}',
                      style: TextStyle(color: health.color(context)),
                    ),
                ],
              ),
        style: Theme.of(context).textTheme.bodySmall
            ?.copyWith(color: failed ? colors.error : colors.onSurfaceVariant),
      ),
      trailing: ExtensionSwitch(extension),
      onTap: () => openSettingsPage(
        context,
        ExtensionDetailPage(extensionId: extension.id),
      ),
    );
  }
}

/// Turns [extension] on or off. One that didn't load can't be turned.
class ExtensionSwitch extends ConsumerWidget {
  const ExtensionSwitch(this.extension, {super.key});

  final InstalledExtension extension;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Semantics(
    label: extension.displayName,
    child: MornyeSwitch(
      value: extension.enabled,
      onChanged: extension.status == 'error'
          ? null
          : (enabled) => setExtensionEnabled(context, extension, enabled),
    ),
  );
}

/// Which extension the Search tab asks: the same choice its own menu makes.
class _SearchProviderItem extends ConsumerWidget {
  const _SearchProviderItem();

  static const _automatic = '';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final extensions = ref.watch(
      extensionControllerProvider.select((s) => s.enabledSearchExtensions),
    );
    final saved = ref.watch(selectedSearchProviderIdProvider);
    final names = {
      for (final extension in extensions) extension.id: extension.displayName,
      if (!extensions.any((e) => e.id == 'ytmusic-spotiflac') ||
          saved == kSearchYtMusicOnline)
        kSearchYtMusicOnline: tr('YouTube Music (Online)'),
      kSearchLibraryOnly: tr('Library only'),
    };
    final automatic =
        names[automaticSearchSource(
          extensions,
          onlineSupported: ref.watch(extensionChannelProvider).isSupported,
        )]!;
    // One that was turned off or removed since leaves the choice to NocTune.
    final selected = names.containsKey(saved) ? saved! : _automatic;
    return SettingsItem(
      icon: CupertinoIcons.search,
      title: tr('Search Provider'),
      subtitle:
          names[selected] ?? tr('Auto ({automatic})', {'automatic': automatic}),
      onTap: () async {
        final search = ref.read(selectedSearchProviderIdProvider.notifier);
        final chosen = await showSettingsChoices<String>(
          context,
          title: tr('Search Provider'),
          selected: selected,
          choices: [
            (
              value: _automatic,
              icon: CupertinoIcons.sparkles,
              title: tr('Auto'),
              subtitle: automatic,
            ),
            for (final MapEntry(key: id, value: name) in names.entries)
              (
                value: id,
                icon: id == kSearchLibraryOnly
                    ? CupertinoIcons.music_albums
                    : CupertinoIcons.square_grid_2x2,
                title: name,
                subtitle: id == kSearchLibraryOnly
                    ? tr('Songs on this device, nothing online')
                    : null,
              ),
          ],
        );
        if (chosen == null) return;
        await (chosen == _automatic
            ? search.selectAutomatic()
            : search.select(chosen));
      },
    );
  }
}

/// Asks for the address of a repository or an extension file.
class _AddressDialog extends StatefulWidget {
  const _AddressDialog();

  @override
  State<_AddressDialog> createState() => _AddressDialogState();
}

class _AddressDialogState extends State<_AddressDialog> {
  final _address = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _address.dispose();
    super.dispose();
  }

  void _submit() {
    final text = _address.text.trim();
    final uri = Uri.tryParse(text);
    if (uri == null ||
        !(uri.isScheme('https') || uri.isScheme('http')) ||
        uri.host.isEmpty) {
      setState(
        () => _error = text.isEmpty
            ? tr('Enter the address first')
            : tr('Paste the full link, starting with https://'),
      );
      return;
    }
    Navigator.of(context).pop(text);
  }

  @override
  Widget build(BuildContext context) => NocDialogCard(
    title: tr('Install from an address'),
    actions: [
      PillButton(label: tr('Install'), filled: true, onTap: _submit),
      PillButton(label: tr('Cancel'), onTap: () => Navigator.of(context).pop()),
    ],
    children: [
      Text(
        tr(
          'Enter the address of an extension repository, or a direct link to an '
          'extension file.',
        ),
        style: Theme.of(context).textTheme.bodyMedium,
      ),
      const SizedBox(height: 12),
      TextField(
        controller: _address,
        autofocus: true,
        autocorrect: false,
        keyboardType: TextInputType.url,
        decoration: InputDecoration(hintText: 'https://…', errorText: _error),
        onChanged: (_) {
          if (_error != null) setState(() => _error = null);
        },
        onSubmitted: (_) => _submit(),
      ),
    ],
  );
}
