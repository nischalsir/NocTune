// From Mornye (lib/screens/repo/shelf/shelf_repositories.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune's own extensions.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../third_party/mornye/settings_rows.dart';
import '../../../core/tr.dart';
import '../../../third_party/mornye/material/app_icon_button.dart';
import '../../../third_party/mornye/material/loading_shape.dart';
import '../../../third_party/mornye/material/material_layer.dart';
import '../../../third_party/mornye/material/material_popups.dart';
import '../extension_actions.dart';
import '../extension_controller.dart';
import '../extension_repositories.dart';
import '../extension_repositories_page.dart' show confirmRemoveRepository;
import 'shelf_parts.dart';

/// The places extensions come from, in a sheet, or a dialog on a computer.
Future<void> showShelfRepositories(
  BuildContext context,
) => showMaterialSheet<void>(
  context,
  builder: (context) => SingleChildScrollView(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const MaterialSheetHandle(),
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 12),
          child: Semantics(
            header: true,
            child: Text(
              tr('Repositories'),
              style: Theme.of(context).textTheme.headlineSmall
                  ?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -.4),
            ),
          ),
        ),
        const SettingsGroupOnSheet(child: _Repositories()),
      ],
    ),
  ),
);

class _Repositories extends ConsumerWidget {
  const _Repositories();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repositories = ref.watch(extensionRepositoriesProvider);
    final motion = AppMotion.surface(context);
    final list = Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: ShelfGroup(
        children: [
          const _Repository(),
          for (final repository in repositories)
            _Repository(
              key: ValueKey('repository-${repository.url}'),
              repository: repository,
            ),
        ],
      ),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // The sheet closes the gap of a removed one. A size cannot take a
          // duration of zero.
          if (motion.duration == Duration.zero)
            list
          else
            AnimatedSize(
              duration: motion.duration,
              curve: motion.curve,
              alignment: Alignment.topCenter,
              child: list,
            ),
          RepositoryField(onAdded: () => Navigator.of(context).pop()),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 12, 8, 0),
            child: Text(
              tr(
                'NocTune does not check what is in a repository you add. Only '
                'add one from somebody you trust.',
              ),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// One repository: a few of its icons, its name and how much it offers.
class _Repository extends ConsumerWidget {
  const _Repository({super.key, this.repository});

  /// Null for the built-in one, which always stays.
  final ExtensionRepository? repository;

  static const _icon = 36.0, _step = 16.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final repository = this.repository;
    final offered = repository == null
        ? [for (final builtIn in kPreinstalledMornyeExtensions) builtIn.id]
        : [
            for (final extension in repository.extensions ?? const [])
              extension.id as String,
          ];
    final icons = offered.take(3).toList();
    final name = repository?.title ?? tr('Built-in repository');
    final error = repository?.error;
    final ground = settingsGroupColor(context);
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 14, 8, 14),
      child: Row(
        children: [
          if (icons.isNotEmpty)
            SizedBox(
              width: _icon + _step * (icons.length - 1) + 4,
              height: _icon + 4,
              child: Stack(
                children: [
                  for (final (index, id) in icons.indexed.toList().reversed)
                    PositionedDirectional(
                      start: index * _step,
                      top: 0,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: ground,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(2),
                          child: ShelfIconBox(id, size: _icon),
                        ),
                      ),
                    ),
                ],
              ),
            )
          else
            Icon(Icons.link, color: scheme.onSurfaceVariant),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontSize: 16.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (repository != null)
                  Text(
                    repository.url,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                if (error != null ||
                    repository == null ||
                    repository.extensions != null)
                  Text(
                    error ?? extensionCount(offered.length),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: error == null
                          ? scheme.onSurfaceVariant
                          : scheme.error,
                    ),
                  ),
              ],
            ),
          ),
          if (repository != null)
            AppIconButton(
              icon: const Icon(Icons.delete_outline),
              color: scheme.onSurfaceVariant,
              tooltip: tr('Remove {repository}', {'repository': name}),
              onPressed: () =>
                  confirmRemoveRepository(context, ref, repository),
            ),
        ],
      ),
    );
  }
}

/// Takes the address of a repository and adds it. Says under itself why one
/// could not be added.
class RepositoryField extends ConsumerStatefulWidget {
  const RepositoryField({super.key, this.onAdded});

  final VoidCallback? onAdded;

  @override
  ConsumerState<RepositoryField> createState() => _RepositoryFieldState();
}

class _RepositoryFieldState extends ConsumerState<RepositoryField> {
  final _controller = TextEditingController();
  String? _error;
  bool _adding = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_adding) return;
    final url = _controller.text.trim();
    if (url.isEmpty) {
      setState(() => _error = tr('Enter the repository address first'));
      return;
    }
    setState(() {
      _error = null;
      _adding = true;
    });
    String? error;
    try {
      await ref.read(extensionRepositoriesProvider.notifier).add(url);
    } on RepositoryException catch (e) {
      error = e.message;
    }
    if (!mounted) return;
    setState(() {
      _error = error;
      _adding = false;
    });
    if (error != null) return;
    _controller.clear();
    FocusManager.instance.primaryFocus?.unfocus();
    widget.onAdded?.call();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final height = 58.0;
    const round = BorderRadius.all(Radius.circular(20));
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          spacing: 8,
          children: [
            Expanded(
              child: TextField(
                key: const ValueKey('repository-url-field'),
                controller: _controller,
                enabled: !_adding,
                keyboardType: TextInputType.url,
                textInputAction: TextInputAction.done,
                autocorrect: false,
                onChanged: (_) {
                  // The error was about the address as it was.
                  if (_error != null) setState(() => _error = null);
                },
                onSubmitted: (_) => unawaited(_submit()),
                decoration: InputDecoration(
                  hintText: tr('https://github.com/user/repo'),
                  prefixIcon: const Icon(Icons.link),
                  filled: true,
                  fillColor: scheme.surfaceContainerHighest,
                  constraints: BoxConstraints(minHeight: height),
                  border: const OutlineInputBorder(
                    borderRadius: round,
                    borderSide: BorderSide.none,
                  ),
                  enabledBorder: const OutlineInputBorder(
                    borderRadius: round,
                    borderSide: BorderSide.none,
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: round,
                    borderSide: BorderSide(color: scheme.primary, width: 2),
                  ),
                ),
              ),
            ),
            if (_adding)
              SizedBox(
                width: 72,
                height: height,
                child: Center(
                  child: AppLoadingIndicator(size: 32, color: scheme.primary),
                ),
              )
            else
              ShelfButton(
                key: const ValueKey('repository-add'),
                label: tr('Add'),
                large: true,
                height: height,
                onPressed: () => unawaited(_submit()),
              ),
          ],
        ),
        if (_error case final error?)
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
            child: Semantics(
              liveRegion: true,
              child: Text(
                error,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.error,
                ),
              ),
            ),
          ),
      ],
    );
  }
}
