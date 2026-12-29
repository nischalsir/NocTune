// Mornye's page of an installed extension
// (lib/screens/settings/extension_detail_page.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune's own extensions.

import 'dart:async';

import 'package:flutter/cupertino.dart'
    show CupertinoActivityIndicator, CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/widgets/noc_dialog.dart';
import '../../core/widgets/pill_button.dart';
import '../../third_party/mornye/service_health.dart';
import '../../third_party/mornye/settings_rows.dart';
import '../settings/settings_page_frame.dart';
import 'extension_actions.dart';
import 'extension_controller.dart';
import 'extension_health.dart';
import 'extension_models.dart';
import 'extension_provider_icon.dart';
import 'extension_repositories.dart';
import 'extensions_screen.dart' show ExtensionSwitch;

/// Everything about one extension: what it is and brings, its own settings,
/// and updating, installing and removing it.
class ExtensionDetailPage extends ConsumerStatefulWidget {
  const ExtensionDetailPage({super.key, required this.extensionId});

  final String extensionId;

  @override
  ConsumerState<ExtensionDetailPage> createState() =>
      _ExtensionDetailPageState();
}

class _ExtensionDetailPageState extends ConsumerState<ExtensionDetailPage> {
  bool _busy = false;

  /// The extension last seen, kept on the page while it leaves after Remove.
  InstalledExtension? _lastSeen;

  Future<void> _get(BuildContext context, InstalledExtension extension) async {
    setState(() => _busy = true);
    await installOrUpdateExtension(context, extension);
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _remove(
    BuildContext context,
    InstalledExtension extension,
  ) async {
    final navigator = Navigator.of(context);
    if (await confirmRemoveExtension(context, extension) && mounted) {
      navigator.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final installed = ref.watch(
      extensionControllerProvider.select(
        (state) => state.extensions
            .where((extension) => extension.id == widget.extensionId)
            .firstOrNull,
      ),
    );
    final offered = ref
        .watch(offeredExtensionsProvider)
        .where((offered) => offered.extension.id == widget.extensionId)
        .firstOrNull;
    // What can be installed from here.
    final available =
        kPreinstalledMornyeExtensions
            .where((extension) => extension.id == widget.extensionId)
            .firstOrNull ??
        offered?.extension.preview;
    final extension = _lastSeen =
        installed ??
        _lastSeen ??
        available ??
        InstalledExtension(
          id: widget.extensionId,
          name: widget.extensionId,
          displayName: widget.extensionId,
          version: '0',
          enabled: false,
          status: 'error',
        );

    return SettingsPageFrame(
      title: extension.displayName,
      children: [
        _Overview(
          extension,
          installed: installed != null,
          repository: offered?.repository,
        ),
        const SizedBox(height: 8),
        if (installed != null)
          SettingsGroup(
            children: [
              Builder(
                builder: (context) => SettingsItem(
                  icon: CupertinoIcons.arrow_2_circlepath,
                  title: installed.hasUpdate
                      ? 'Update to v${installed.latestVersion}'
                      : 'Check for an update',
                  showChevron: false,
                  busy: _busy,
                  onTap: () => _get(context, installed),
                ),
              ),
            ],
          )
        else if (available != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Builder(
              builder: (context) => PillButton(
                icon: CupertinoIcons.arrow_down_to_line,
                label: _busy ? 'Installing...' : 'Install',
                filled: true,
                onTap: _busy ? null : () => _get(context, available),
              ),
            ),
          ),
        if (installed != null && installed.settings.isNotEmpty) ...[
          const SettingsSectionHeader('Settings'),
          SettingsGroup(
            children: [
              for (final field in installed.settings)
                _SettingItem(
                  key: ValueKey(field.key),
                  extensionId: installed.id,
                  field: field,
                ),
            ],
          ),
        ],
        if (extension.hasDownloadProvider &&
            extension.qualityOptions.isNotEmpty) ...[
          const SettingsSectionHeader('Quality Options'),
          _QualityOptions(extension, installed: installed != null),
        ],
        if (installed != null && installed.healthChecks.isNotEmpty)
          _ServiceStatus(installed),
        const SettingsSectionHeader('Capabilities'),
        SettingsGroup(
          dividerIndent: 56,
          children: [
            _Capability(
              CupertinoIcons.search,
              'Metadata Provider',
              extension.hasMetadataProvider,
            ),
            _Capability(
              CupertinoIcons.arrow_down_to_line,
              'Download Provider',
              extension.hasDownloadProvider,
            ),
            _Capability(
              CupertinoIcons.quote_bubble,
              'Lyrics Provider',
              extension.hasLyricsProvider,
            ),
            _Capability(
              CupertinoIcons.doc_text_search,
              'Search Provider',
              extension.hasCustomSearch,
              subtitle: extension.searchPlaceholder,
            ),
            _Capability(
              CupertinoIcons.link,
              'URL Handler',
              extension.hasUrlHandler,
              subtitle: 'Opens its links when you paste one into Search',
            ),
          ],
        ),
        if (extension.urlPatterns.isNotEmpty) ...[
          const SettingsSectionHeader('Links It Opens'),
          SettingsGroup(
            children: [
              for (final pattern in extension.urlPatterns)
                SettingsItem(icon: CupertinoIcons.link, title: pattern),
            ],
          ),
        ],
        if (installed != null) ...[
          const SettingsSectionHeader('Permissions'),
          _Permissions(installed.permissions),
        ],
        if (installed != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 24, 16, 16),
            child: Builder(
              builder: (context) => PillButton(
                icon: CupertinoIcons.trash,
                label: 'Remove Extension',
                destructive: true,
                onTap: _busy ? null : () => _remove(context, installed),
              ),
            ),
          ),
      ],
    );
  }
}

/// The card at the top: icon, name, version and switch, then what it is.
class _Overview extends StatelessWidget {
  const _Overview(this.extension, {required this.installed, this.repository});

  final InstalledExtension extension;
  final bool installed;

  /// The one of the user's repositories that lists it, if one does.
  final String? repository;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final quiet = theme.colorScheme.onSurfaceVariant;

    Widget info(String label, String value, {Color? color}) => Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 60,
            child: Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(color: quiet),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: theme.textTheme.bodySmall?.copyWith(
                color: color ?? theme.colorScheme.onSurface,
              ),
            ),
          ),
        ],
      ),
    );

    return SettingsGroup(
      children: [
        Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  ExtensionProviderIcon(
                    extensionId: extension.id,
                    iconPath: extension.iconPath,
                    size: 56,
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          extension.displayName,
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          'v${extension.version}',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: quiet,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (installed) ...[
                    const SizedBox(width: 12),
                    ExtensionSwitch(extension),
                  ],
                ],
              ),
              if (extension.description.isNotEmpty) ...[
                const SizedBox(height: 16),
                Text(
                  extension.description,
                  style: theme.textTheme.bodyMedium?.copyWith(color: quiet),
                ),
              ],
              const SizedBox(height: 16),
              Divider(
                height: 1,
                thickness: .5,
                color: theme.colorScheme.outlineVariant,
              ),
              const SizedBox(height: 8),
              info('ID', extension.id),
              if (repository case final repository?) info('From', repository),
              if (extension.status == 'error')
                info(
                  'Error',
                  extension.errorMessage ?? 'Error loading extension',
                  color: theme.colorScheme.error,
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// How the services the extension depends on are doing.
class _ServiceStatus extends ConsumerStatefulWidget {
  const _ServiceStatus(this.extension);

  final InstalledExtension extension;

  @override
  ConsumerState<_ServiceStatus> createState() => _ServiceStatusState();
}

class _ServiceStatusState extends ConsumerState<_ServiceStatus> {
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_check());
    });
  }

  Future<void> _check({bool again = false}) async {
    setState(() => _checking = true);
    await ref
        .read(extensionHealthProvider.notifier)
        .check(widget.extension, again: again);
    if (mounted) setState(() => _checking = false);
  }

  static String _details(HealthResult result) => [
    [
      result.status.label,
      if (result.code case final code?) 'HTTP $code',
      if (result.latency > Duration.zero) '${result.latency.inMilliseconds} ms',
      if (result.check.required) 'Required',
    ].join(' · '),
    if (result.message.isNotEmpty) result.message,
  ].join('\n');

  @override
  Widget build(BuildContext context) {
    final health = ref.watch(
      extensionHealthProvider.select((all) => all[widget.extension.id]),
    );
    final status = health?.status ?? ServiceStatus.unknown;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SettingsSectionHeader('Service Status'),
        SettingsGroup(
          children: [
            SettingsItem(
              icon: status.icon,
              iconColor: status.color(context),
              title: health == null
                  ? (_checking ? 'Checking…' : 'Not checked')
                  : status.label,
              subtitle: health == null
                  ? null
                  : 'Last checked at ${TimeOfDay.fromDateTime(health.checkedAt).format(context)}',
              trailing: _checking
                  ? const SizedBox.square(
                      dimension: 48,
                      child: CupertinoActivityIndicator(),
                    )
                  : IconButton(
                      tooltip: 'Check again',
                      icon: const Icon(CupertinoIcons.arrow_clockwise),
                      onPressed: () => _check(again: true),
                    ),
            ),
            for (final result in health?.results ?? const <HealthResult>[])
              SettingsItem(
                icon: result.status.icon,
                iconColor: result.status.color(context),
                title: result.check.label,
                subtitle: _details(result),
              ),
          ],
        ),
      ],
    );
  }
}

/// What the extension says it uses.
class _Permissions extends StatelessWidget {
  const _Permissions(this.permissions);

  final List<String> permissions;

  static (IconData, String) _describe(String permission) =>
      switch (permission) {
        'network:*' => (CupertinoIcons.globe, 'Network access to all domains'),
        'network:http' => (
          CupertinoIcons.exclamationmark_shield,
          'Unencrypted HTTP connections',
        ),
        'storage' => (CupertinoIcons.archivebox, 'Keeps its own data'),
        'file' => (CupertinoIcons.folder, 'Reads and writes files'),
        _ when permission.startsWith('network:') => (
          CupertinoIcons.globe,
          'Network access to ${permission.substring(8)}',
        ),
        _ => (CupertinoIcons.shield, permission),
      };

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SettingsGroup(
        children: [
          if (permissions.isEmpty)
            const SettingsItem(
              icon: CupertinoIcons.shield,
              title: 'Declares none',
            ),
          for (final permission in permissions)
            if (_describe(permission) case (final icon, final text))
              SettingsItem(icon: icon, title: text),
        ],
      ),
      const SizedBox(height: 8),
      const SettingsInfoCard(
        message:
            'This is what the extension says it uses. NocTune does not hold '
            'it to that, so only keep extensions you trust.',
      ),
    ],
  );
}

class _Capability extends StatelessWidget {
  const _Capability(this.icon, this.title, this.has, {this.subtitle = ''});

  final IconData icon;
  final String title;
  final bool has;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final color = has ? colors.primary : colors.outline;
    return Semantics(
      value: has ? 'Yes' : 'No',
      child: SettingsItem(
        icon: icon,
        iconColor: color,
        title: title,
        subtitle: has && subtitle.isNotEmpty ? subtitle : null,
        trailing: Icon(
          has
              ? CupertinoIcons.check_mark_circled_solid
              : CupertinoIcons.xmark_circle,
          size: 22,
          color: color,
        ),
      ),
    );
  }
}

/// Saves [value] as the setting [key] of an extension, and says so if that
/// failed. True when it was saved.
Future<bool> _save(
  BuildContext context,
  WidgetRef ref, {
  required String id,
  required String key,
  required String label,
  required Object? value,
}) async {
  try {
    await ref.read(extensionControllerProvider.notifier).updateSettings(id, {
      key: value,
    });
    return true;
  } on Exception catch (error) {
    if (context.mounted) {
      showSettingsMessage(
        context,
        "Couldn't save $label: ${extensionError(error)}",
      );
    }
    return false;
  }
}

/// The qualities it downloads in. The ticked one is used where a download
/// doesn't name its own.
class _QualityOptions extends ConsumerStatefulWidget {
  const _QualityOptions(this.extension, {required this.installed});

  final InstalledExtension extension;
  final bool installed;

  @override
  ConsumerState<_QualityOptions> createState() => _QualityOptionsState();
}

class _QualityOptionsState extends ConsumerState<_QualityOptions> {
  String? _saved;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final settings = await ref
          .read(extensionChannelProvider)
          .getSettings(widget.extension.id);
      if (mounted) setState(() => _saved = settings['quality']?.toString());
    } on Exception {
      // The first one stays ticked, which is what the extension uses too.
    }
  }

  @override
  Widget build(BuildContext context) {
    final options = widget.extension.qualityOptions;
    final chosen = options
        .where((o) => o.id.toLowerCase() == _saved?.toLowerCase())
        .firstOrNull;
    final selected = (chosen ?? options.first).id;
    return SettingsGroup(
      dividerIndent: 52,
      children: [
        for (final option in options)
          if (widget.installed)
            SettingsChoiceItem(
              icon: CupertinoIcons.waveform,
              title: option.label,
              subtitle: option.description.isEmpty ? null : option.description,
              selected: option.id == selected,
              onTap: () async {
                final before = _saved;
                setState(() => _saved = option.id);
                final saved = await _save(
                  context,
                  ref,
                  id: widget.extension.id,
                  key: 'quality',
                  label: 'the quality',
                  value: option.id,
                );
                if (!saved && mounted) setState(() => _saved = before);
              },
            )
          else
            SettingsItem(
              icon: CupertinoIcons.waveform,
              title: option.label,
              subtitle: option.description.isEmpty ? null : option.description,
            ),
      ],
    );
  }
}

/// One of the extension's own settings, saved as soon as it is changed.
class _SettingItem extends ConsumerWidget {
  const _SettingItem({
    super.key,
    required this.extensionId,
    required this.field,
  });

  final String extensionId;
  final ExtensionSettingField field;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final value = field.value ?? field.defaultValue;
    final about = field.description.isEmpty ? null : field.description;
    Future<void> save(Object? value) => _save(
      context,
      ref,
      id: extensionId,
      key: field.key,
      label: field.label,
      value: value,
    );

    if (field.type == 'boolean') {
      return SettingsSwitchItem(
        title: field.label,
        subtitle: about,
        value: '$value' == 'true',
        onChanged: save,
      );
    }
    if (field.type == 'button') {
      return Opacity(
        opacity: .5,
        child: SettingsItem(
          title: field.label,
          subtitle: [?about, "NocTune can't run this action."].join('\n'),
        ),
      );
    }
    final text = value?.toString() ?? '';
    final footer = Text(
      text.isEmpty
          ? 'Not set'
          : field.secret
          ? '••••••••'
          : text,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: Theme.of(context).textTheme.bodyMedium
          ?.copyWith(color: Theme.of(context).colorScheme.primary),
    );
    return SettingsItem(
      title: field.label,
      subtitle: about,
      footer: footer,
      onTap: () async {
        if (field.options.isNotEmpty) {
          final chosen = await showSettingsChoices<String>(
            context,
            title: field.label,
            selected: text,
            choices: [
              for (final option in field.options)
                (
                  value: option,
                  icon: CupertinoIcons.circle,
                  title: option,
                  subtitle: null,
                ),
            ],
          );
          if (chosen != null) await save(chosen);
          return;
        }
        final entered = await showNocDialog<({Object? value})>(
          context,
          builder: (_) => _ValueDialog(field: field, text: text),
        );
        if (entered != null) await save(entered.value);
      },
    );
  }
}

/// Asks for a text or a number.
class _ValueDialog extends StatefulWidget {
  const _ValueDialog({required this.field, required this.text});

  final ExtensionSettingField field;
  final String text;

  @override
  State<_ValueDialog> createState() => _ValueDialogState();
}

class _ValueDialogState extends State<_ValueDialog> {
  late final _value = TextEditingController(text: widget.text);
  String? _error;

  bool get _number => widget.field.type == 'number';

  @override
  void dispose() {
    _value.dispose();
    super.dispose();
  }

  void _submit() {
    final text = _value.text.trim();
    void done(Object? value) => Navigator.of(context).pop((value: value));
    if (!_number) return done(text);
    // An empty number goes back to the default.
    if (text.isEmpty) return done(null);
    // A decimal comma is what many keyboards offer.
    final number = num.tryParse(text.replaceAll(',', '.'));
    if (number == null || !number.isFinite) {
      setState(() => _error = 'Enter a valid number.');
      return;
    }
    done(number);
  }

  @override
  Widget build(BuildContext context) => NocDialogCard(
    title: widget.field.label,
    actions: [
      PillButton(label: 'Save', filled: true, onTap: _submit),
      PillButton(label: 'Cancel', onTap: () => Navigator.of(context).pop()),
    ],
    children: [
      if (widget.field.description.isNotEmpty) ...[
        Text(
          widget.field.description,
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        const SizedBox(height: 12),
      ],
      TextField(
        controller: _value,
        autofocus: true,
        autocorrect: false,
        obscureText: widget.field.secret,
        keyboardType: _number
            ? const TextInputType.numberWithOptions(decimal: true, signed: true)
            : null,
        decoration: InputDecoration(hintText: 'Enter value', errorText: _error),
        onSubmitted: (_) => _submit(),
      ),
    ],
  );
}
