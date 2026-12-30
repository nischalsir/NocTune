// Mornye's page of repositories
// (lib/screens/repo/repositories_screen.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune's settings pages
// and dialogs, with the built-in repository shown first.

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/tr.dart';
import '../../core/widgets/noc_dialog.dart';
import '../../core/widgets/pill_button.dart';
import '../../third_party/mornye/material/look_icon.dart';
import '../../third_party/mornye/settings_rows.dart';
import '../settings/settings_actions.dart';
import '../settings/settings_page_frame.dart';
import 'extension_actions.dart';
import 'extension_controller.dart';
import 'extension_repositories.dart';

/// Removes [repository] once the listener agrees.
Future<void> confirmRemoveRepository(
  BuildContext context,
  WidgetRef ref,
  ExtensionRepository repository,
) async {
  final confirmed = await confirmSetting(
    context,
    title: tr('Remove repository'),
    message: [
      tr('{repository} and its extensions leave the Extension Repo.', {
        'repository': repository.title,
      }),
      tr('Extensions you installed from it stay, but get no more updates.'),
    ],
    confirm: tr('Remove'),
  );
  if (!confirmed) return;
  await ref.read(extensionRepositoriesProvider.notifier).remove(repository.url);
}

/// Where extensions come from: the built-in repository and the user's own.
class ExtensionRepositoriesPage extends ConsumerWidget {
  const ExtensionRepositoriesPage({super.key});

  static String _count(int count) => extensionCount(count);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repositories = ref.watch(extensionRepositoriesProvider);
    return SettingsPageFrame(
      title: tr('Repositories'),
      onRefresh: ref.read(extensionRepositoriesProvider.notifier).refresh,
      children: [
        SettingsGroup(
          children: [
            SettingsItem(
              icon: CupertinoIcons.square_stack_3d_up,
              title: tr('Built-in repository'),
              subtitle: _count(kPreinstalledMornyeExtensions.length),
            ),
            for (final repository in repositories)
              Builder(
                key: ValueKey(repository.url),
                builder: (context) {
                  final theme = Theme.of(context);
                  final error = repository.error;
                  final extensions = repository.extensions;
                  return SettingsItem(
                    icon: CupertinoIcons.square_stack_3d_up,
                    title: repository.title,
                    subtitle: repository.url,
                    footer: error == null && extensions == null
                        ? null
                        : Text(
                            error ?? _count(extensions!.length),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: error == null
                                  ? theme.colorScheme.onSurfaceVariant
                                  : theme.colorScheme.error,
                            ),
                          ),
                    trailing: IconButton(
                      tooltip: tr('Remove {repository}', {
                        'repository': repository.title,
                      }),
                      icon: LookIcon(
                        CupertinoIcons.minus_circle,
                        color: theme.colorScheme.error,
                      ),
                      onPressed: () =>
                          confirmRemoveRepository(context, ref, repository),
                    ),
                  );
                },
              ),
          ],
        ),
        const SizedBox(height: 16),
        SettingsGroup(
          children: [
            Builder(
              builder: (context) => SettingsItem(
                icon: CupertinoIcons.add,
                title: tr('Add repository'),
                showChevron: false,
                onTap: () async {
                  final name = await showNocDialog<String>(
                    context,
                    builder: (_) => const _AddRepositoryDialog(),
                  );
                  if (name != null && context.mounted) {
                    showSettingsMessage(
                      context,
                      tr('{name} added', {'name': name}),
                    );
                  }
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        SettingsInfoCard(
          tone: SettingsInfoTone.warning,
          message: tr(
            'NocTune does not check what is in a repository you add. Only '
            'add one from somebody you trust.',
          ),
        ),
      ],
    );
  }
}

/// Asks for the link of a repository. It stays open while the repository is
/// read, and says why one couldn't be added.
class _AddRepositoryDialog extends ConsumerStatefulWidget {
  const _AddRepositoryDialog();

  @override
  ConsumerState<_AddRepositoryDialog> createState() =>
      _AddRepositoryDialogState();
}

class _AddRepositoryDialogState extends ConsumerState<_AddRepositoryDialog> {
  final _address = TextEditingController();
  bool _adding = false;
  String? _error;

  @override
  void dispose() {
    _address.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_adding) return;
    final address = _address.text.trim();
    if (address.isEmpty) {
      setState(() => _error = tr('Enter the repository address first'));
      return;
    }
    setState(() {
      _adding = true;
      _error = null;
    });
    String? error;
    try {
      await ref.read(extensionRepositoriesProvider.notifier).add(address);
    } on RepositoryException catch (e) {
      error = e.message;
    }
    if (!mounted) return;
    if (error == null) {
      Navigator.of(context)
          .pop(ref.read(extensionRepositoriesProvider).last.title);
      return;
    }
    setState(() {
      _adding = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) => NocDialogCard(
    title: tr('Add repository'),
    actions: [
      PillButton(
        label: _adding ? tr('Adding…') : tr('Add'),
        filled: true,
        onTap: _adding ? null : _submit,
      ),
      PillButton(label: tr('Cancel'), onTap: () => Navigator.of(context).pop()),
    ],
    children: [
      Text(
        tr(
          'Enter the address of a GitHub repository with a registry.json file, '
          'or of the file itself.',
        ),
        style: Theme.of(context).textTheme.bodyMedium,
      ),
      const SizedBox(height: 12),
      TextField(
        controller: _address,
        autofocus: true,
        autocorrect: false,
        enabled: !_adding,
        keyboardType: TextInputType.url,
        decoration: InputDecoration(
          hintText: 'https://github.com/user/repo',
          errorText: _error,
          errorMaxLines: 3,
        ),
        onChanged: (_) {
          if (_error != null) setState(() => _error = null);
        },
        onSubmitted: (_) => _submit(),
      ),
    ],
  );
}
