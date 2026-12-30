// From Mornye (lib/screens/settings/lyrics_ai_translation_page.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune: built from its own
// rows and sheets, and translations stay on the device rather than in the
// songs' files.

import 'package:flutter/cupertino.dart' show CupertinoIcons, CupertinoTextField;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/tr.dart';
import '../../../third_party/mornye/action_button.dart';
import '../../../third_party/mornye/glass_sheet.dart';
import '../../../third_party/mornye/lyrics/lyrics_ai_client.dart';
import '../../../third_party/mornye/lyrics/lyrics_ai_words.dart';
import '../../../third_party/mornye/lyrics/lyrics_translation_languages.dart';
import '../../../third_party/mornye/lyrics/lyrics_translation_provider.dart';
import '../../../third_party/mornye/material/look_icon.dart';
import '../../../third_party/mornye/settings_rows.dart';
import '../../../third_party/spotiflac/mornye_theme.dart';
import '../../lyrics/lyrics_settings.dart';
import '../settings_actions.dart';
import '../settings_page_frame.dart';

/// Who translates lyrics, into what, and how.
class LyricsAiPage extends ConsumerStatefulWidget {
  const LyricsAiPage({super.key});

  @override
  ConsumerState<LyricsAiPage> createState() => _LyricsAiPageState();
}

class _LyricsAiPageState extends ConsumerState<LyricsAiPage> {
  bool _testing = false;
  int? _cachedCount;

  @override
  void initState() {
    super.initState();
    _loadCachedCount();
  }

  Future<void> _loadCachedCount() async {
    final count = await ref
        .read(lyricsTranslationProvider.notifier)
        .cachedCount();
    if (mounted) setState(() => _cachedCount = count);
  }

  void _set<T extends Object>(LyricsOption<T> option, T value) =>
      ref.read(lyricsSettingsProvider.notifier).set(option, value);

  @override
  Widget build(BuildContext context) => SettingsPageFrame(
    title: tr('AI Translation'),
    // In the page's own theme, which starts below it.
    children: [Builder(builder: _rows)],
  );

  Widget _rows(BuildContext context) {
    final settings = ref.watch(lyricsSettingsProvider);
    final provider = LyricsAiProvider.fromId(settings.lyricsAiProvider);
    final apiKey =
        ref.watch(lyricsAiKeyProvider(provider.id)).value?.trim() ?? '';
    final defaultModel = provider.defaultModel;
    final target = lyricsTranslationLanguageFor(
      settings.lyricsTranslationLanguage,
    );
    final secondLanguage = lyricsTranslationLanguageFor(
      settings.lyricsTranslationSecondLanguage,
    );
    final appLanguage = lyricsTranslationTargetFor(
      settings.having(LyricsSettings.translationLanguage, ''),
    );
    final appLanguageLabel = tr('App language ({language})', {
      'language': appLanguage.nativeName,
    });
    final ready = lyricsAiReady(settings, apiKey);
    // Why Test Connection is greyed, checked in the order of the rows.
    final testBlocker = ready
        ? null
        : tr(
            provider == LyricsAiProvider.custom
                ? (isValidLyricsAiBaseUrl(settings.lyricsAiBaseUrl)
                      ? 'Choose a model first.'
                      : 'Set the server URL first.')
                : apiKey.isEmpty
                ? 'Add an API key first.'
                : 'Choose a model first.',
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsInfoCard(
          icon: CupertinoIcons.hand_raised,
          message: tr(
            "Lyrics you translate are sent to the provider you choose, using your own API key. The provider's terms and pricing apply. Translations are saved on this device and never change your lyric files.",
          ),
        ),
        SettingsSectionHeader(tr('Provider')),
        SettingsGroup(
          children: [
            SettingsItem(
              title: tr('Provider'),
              subtitle: lyricsAiProviderName(provider),
              onTap: () => _chooseProvider(context, provider),
            ),
            if (provider == LyricsAiProvider.custom)
              SettingsItem(
                title: tr('Server URL'),
                subtitle: settings.lyricsAiBaseUrl.isEmpty
                    ? tr('Not set')
                    : settings.lyricsAiBaseUrl,
                onTap: () => _editBaseUrl(context, settings.lyricsAiBaseUrl),
              ),
            SettingsItem(
              title: tr('API Key'),
              subtitle: apiKey.isNotEmpty
                  ? tr('Saved, ends in {suffix}', {
                      'suffix': _keySuffix(apiKey),
                    })
                  : tr(
                      provider.requiresKey
                          ? 'Not set'
                          : 'Optional for local servers',
                    ),
              onTap: () => _editKey(context, provider, apiKey),
            ),
            SettingsItem(
              title: tr('Model'),
              subtitle: settings.lyricsAiModel.isNotEmpty
                  ? settings.lyricsAiModel
                  : defaultModel != null
                  ? tr('Default ({model})', {'model': defaultModel})
                  : tr('Not set'),
              onTap: () => _editModel(context, provider, apiKey),
            ),
            SettingsDimmed(
              enabled: ready,
              child: SettingsItem(
                title: tr('Test Connection'),
                subtitle: [
                  tr('Translates one line to check the key and model'),
                  ?testBlocker,
                ].join('\n\n'),
                busy: _testing,
                showChevron: false,
                onTap: ready && !_testing
                    ? () => _testConnection(context, apiKey)
                    : null,
              ),
            ),
          ],
        ),
        SettingsSectionHeader(tr('Translation')),
        SettingsGroup(
          children: [
            SettingsItem(
              title: tr('Translate Into'),
              subtitle: target?.nativeName ?? appLanguageLabel,
              onTap: () => _chooseLanguage(
                context,
                LyricsSettings.translationLanguage,
                title: tr('Translate Into'),
                selected: target?.code,
                none: appLanguageLabel,
              ),
            ),
            SettingsItem(
              title: tr('Second Language'),
              subtitle:
                  secondLanguage?.nativeName ??
                  tr('For songs already in your first language'),
              onTap: () => _chooseLanguage(
                context,
                LyricsSettings.secondLanguage,
                title: tr('Second Language'),
                subtitle: tr('For songs already in your first language'),
                selected: secondLanguage?.code,
                none: tr('None'),
              ),
            ),
            SettingsItem(
              title: tr('Translation Mode'),
              subtitle: tr(settings.lyricsAiWordSync ? 'Synced' : 'Fast'),
              onTap: () => _chooseMode(context, settings.lyricsAiWordSync),
            ),
            SettingsItem(
              title: tr('Extra Instruction'),
              subtitle: settings.lyricsAiInstruction.isEmpty
                  ? tr('None')
                  : settings.lyricsAiInstruction,
              onTap: () =>
                  _editInstruction(context, settings.lyricsAiInstruction),
            ),
            SettingsSwitchItem(
              title: tr('Translate Automatically'),
              subtitle: tr(
                "Translates synced lyrics that have no translation when you open them, using your provider's quota",
              ),
              value: settings.lyricsAutoTranslate,
              onChanged: (value) => _set(LyricsSettings.autoTranslate, value),
            ),
            SettingsSwitchItem(
              title: tr('Add Romanization'),
              subtitle: [
                tr(
                  "Also romanizes the lines this device can't, such as Japanese kanji, Thai or Arabic",
                ),
                if (!settings.lyricsRomanize)
                  tr('Used only while {setting} is on in Lyrics settings.', {
                    'setting': tr('Romanize lyrics'),
                  }),
              ].join('\n\n'),
              value: settings.lyricsRomanize && settings.lyricsAiRomanize,
              onChanged: settings.lyricsRomanize
                  ? (value) => _set(LyricsSettings.aiRomanize, value)
                  : null,
            ),
            SettingsDimmed(
              enabled: _cachedCount != 0,
              child: SettingsItem(
                title: tr('Clear Saved Translations'),
                // A blank line keeps the count's room while it is read.
                subtitle: switch (_cachedCount) {
                  null => ' ',
                  final count => tr(
                    '{count, plural, =0{No saved translations} =1{1 song} other{{count} songs}}',
                    {'count': count},
                  ),
                },
                showChevron: false,
                onTap: (_cachedCount ?? 0) > 0
                    ? () => _clearCache(context)
                    : null,
              ),
            ),
          ],
        ),
      ],
    );
  }

  static String _keySuffix(String key) =>
      key.length > 8 ? key.substring(key.length - 4) : '••••';

  Future<void> _chooseProvider(
    BuildContext context,
    LyricsAiProvider selected,
  ) async {
    final chosen = await showSettingsChoices(
      context,
      title: tr('Provider'),
      selected: selected,
      choices: [
        for (final provider in LyricsAiProvider.values)
          (
            value: provider,
            icon: switch (provider) {
              LyricsAiProvider.openAi => Icons.chat_bubble_outline,
              LyricsAiProvider.openRouter => Icons.alt_route_outlined,
              LyricsAiProvider.aimlApi => CupertinoIcons.link,
              LyricsAiProvider.gemini => Icons.diamond_outlined,
              LyricsAiProvider.anthropic => Icons.psychology_outlined,
              LyricsAiProvider.custom => Icons.dns_outlined,
            },
            title: lyricsAiProviderName(provider),
            subtitle: provider == LyricsAiProvider.custom
                ? tr(
                    'Any OpenAI-compatible server, such as Ollama or LM Studio',
                  )
                : null,
          ),
      ],
    );
    if (chosen == null || chosen == selected) return;
    _set(LyricsSettings.aiProvider, chosen.id);
    // One provider's model means nothing to another.
    _set(LyricsSettings.aiModel, '');
  }

  Future<void> _chooseMode(BuildContext context, bool selected) async {
    final chosen = await showSettingsChoices(
      context,
      title: tr('Translation Mode'),
      selected: selected,
      choices: [
        (
          value: false,
          icon: Icons.bolt_outlined,
          title: tr('Fast'),
          subtitle: tr(
            'Translates per line without word timing. Uses less time and output.',
          ),
        ),
        (
          value: true,
          icon: CupertinoIcons.quote_bubble,
          title: tr('Synced'),
          subtitle: tr(
            'Aligns translations and romanization to sung words and phrases. Takes longer and needs word-timed lyrics.',
          ),
        ),
      ],
    );
    if (chosen != null) _set(LyricsSettings.aiWordSync, chosen);
  }

  Future<void> _chooseLanguage(
    BuildContext context,
    LyricsOption<String> option, {
    required String title,
    String? subtitle,
    required String? selected,
    required String none,
  }) async {
    final code = await showLyricsLanguagePicker(
      context,
      title: title,
      subtitle: subtitle,
      selected: selected ?? '',
      appDefaultLabel: none,
    );
    if (code != null) _set(option, code);
  }

  Future<void> _editBaseUrl(BuildContext context, String current) async {
    final value = await _showTextSheet(
      context,
      title: tr('Server URL'),
      initial: current,
      hint: 'http://localhost:11434/v1',
      keyboardType: TextInputType.url,
      validate: (value) => value.isEmpty || isValidLyricsAiBaseUrl(value)
          ? null
          : tr('Enter a URL that starts with http:// or https://'),
    );
    if (value == null) return;
    _set(
      LyricsSettings.aiBaseUrl,
      value.isEmpty ? '' : normalizeLyricsAiBaseUrl(value),
    );
  }

  Future<void> _editKey(
    BuildContext context,
    LyricsAiProvider provider,
    String current,
  ) async {
    final value = await _showTextSheet(
      context,
      title: tr('API Key'),
      subtitle: tr(
        "Kept in this device's secure storage and only sent to {provider}.",
        {'provider': lyricsAiProviderName(provider)},
      ),
      initial: current,
      secret: true,
      clearable: true,
    );
    if (value == null || !mounted) return;
    final store = ref.read(lyricsAiKeyStoreProvider);
    try {
      await (value.isEmpty
          ? store.delete(provider.id)
          : store.write(provider.id, value));
    } on PlatformException {
      if (context.mounted) {
        showSettingsMessage(context, tr("Couldn't save the API key"));
      }
    }
    if (mounted) ref.invalidate(lyricsAiKeyProvider(provider.id));
  }

  Future<void> _editInstruction(BuildContext context, String current) async {
    final value = await _showTextSheet(
      context,
      title: tr('Extra Instruction'),
      initial: current,
      hint: tr('For example: keep the rhymes where you can'),
      multiline: true,
      clearable: true,
    );
    if (value != null) _set(LyricsSettings.aiInstruction, value);
  }

  Future<void> _editModel(
    BuildContext context,
    LyricsAiProvider provider,
    String apiKey,
  ) async {
    final settings = ref.read(lyricsSettingsProvider);
    final loadBlocker =
        provider == LyricsAiProvider.custom &&
            !isValidLyricsAiBaseUrl(settings.lyricsAiBaseUrl)
        ? tr('Set the server URL first.')
        : provider.requiresKey && apiKey.isEmpty
        ? tr('Add an API key first.')
        : null;
    final value = await _showSheet(
      context,
      title: tr('Model'),
      child: _ModelSheet(
        initial: settings.lyricsAiModel,
        defaultModel: provider.defaultModel,
        loadBlocker: loadBlocker,
        loadModels: () => ref
            .read(lyricsTranslationProvider.notifier)
            .listModels(lyricsAiConfigFor(settings, apiKey: apiKey)),
      ),
    );
    if (value != null) _set(LyricsSettings.aiModel, value);
  }

  Future<void> _testConnection(BuildContext context, String apiKey) async {
    setState(() => _testing = true);
    String message;
    try {
      await ref
          .read(lyricsTranslationProvider.notifier)
          .testConnection(
            lyricsAiConfigFor(ref.read(lyricsSettingsProvider), apiKey: apiKey),
          );
      message = tr('The connection works');
    } on LyricsAiException catch (error) {
      message = lyricsAiErrorMessage(error.kind);
    } finally {
      if (mounted) setState(() => _testing = false);
    }
    if (context.mounted) showSettingsMessage(context, message);
  }

  Future<void> _clearCache(BuildContext context) async {
    final confirmed = await confirmSetting(
      context,
      title: tr('Clear saved translations?'),
      message: [
        tr(
          "Songs will need to be translated again, which uses your provider's quota.",
        ),
      ],
      confirm: tr('Clear'),
    );
    if (!confirmed || !mounted) return;
    await ref.read(lyricsTranslationProvider.notifier).clearCache();
    if (context.mounted) {
      showSettingsMessage(context, tr('Saved translations cleared'));
    }
    await _loadCachedCount();
  }
}

/// A glass sheet with [child] over the keyboard, in the page's own theme.
Future<String?> _showSheet(
  BuildContext context, {
  required String title,
  String? subtitle,
  required Widget child,
}) {
  final theme = Theme.of(context);
  return showMornyeGlassSheet<String>(
    context,
    builder: (context) => Theme(
      data: theme,
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: MornyeSheetFrame(title: title, subtitle: subtitle, child: child),
      ),
    ),
  );
}

/// A sheet with one text field. Returns the trimmed text, an empty string
/// when cleared, or null when cancelled.
Future<String?> _showTextSheet(
  BuildContext context, {
  required String title,
  String? subtitle,
  required String initial,
  String? hint,
  bool secret = false,
  bool multiline = false,
  bool clearable = false,
  TextInputType? keyboardType,
  String? Function(String value)? validate,
}) => _showSheet(
  context,
  title: title,
  subtitle: subtitle,
  child: _TextSheetBody(
    initial: initial,
    hint: hint,
    secret: secret,
    multiline: multiline,
    clearable: clearable,
    keyboardType: keyboardType,
    validate: validate,
  ),
);

class _TextSheetBody extends StatefulWidget {
  const _TextSheetBody({
    required this.initial,
    required this.hint,
    required this.secret,
    required this.multiline,
    required this.clearable,
    required this.keyboardType,
    required this.validate,
  });

  final String initial;
  final String? hint;
  final bool secret;
  final bool multiline;
  final bool clearable;
  final TextInputType? keyboardType;
  final String? Function(String value)? validate;

  @override
  State<_TextSheetBody> createState() => _TextSheetBodyState();
}

class _TextSheetBodyState extends State<_TextSheetBody> {
  late final _controller = TextEditingController(text: widget.initial);
  String? _error;

  /// The text the error is about; an edit or a paste answers it.
  String? _rejected;

  @override
  void initState() {
    super.initState();
    _controller.addListener(() {
      if (_error != null && _controller.text != _rejected) {
        setState(() => _error = null);
      }
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _save() {
    final value = _controller.text.trim();
    final error = widget.validate?.call(value);
    if (error != null) {
      _rejected = _controller.text;
      setState(() => _error = error);
      return;
    }
    Navigator.pop(context, value);
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim();
    if (text == null || text.isEmpty || !mounted) return;
    _controller
      ..text = text
      ..selection = TextSelection.collapsed(offset: text.length);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CupertinoTextField(
            controller: _controller,
            autofocus: true,
            obscureText: widget.secret,
            autocorrect: !widget.secret,
            enableSuggestions: !widget.secret,
            enableIMEPersonalizedLearning: !widget.secret,
            keyboardType: widget.multiline
                ? TextInputType.multiline
                : widget.keyboardType,
            maxLines: widget.multiline ? 4 : 1,
            maxLength: widget.multiline ? 500 : null,
            placeholder: widget.hint,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: MornyeTheme.controlFill(context),
              borderRadius: BorderRadius.circular(12),
            ),
            style: theme.textTheme.bodyLarge,
            suffix: widget.secret
                ? IconButton(
                    tooltip: tr('Paste'),
                    icon: const LookIcon(CupertinoIcons.doc_on_clipboard),
                    onPressed: _paste,
                  )
                : null,
            onSubmitted: widget.multiline ? null : (_) => _save(),
          ),
          if (_error case final error?)
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 4, top: 6),
              child: Text(
                error,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ),
          const SizedBox(height: 16),
          _SheetActions(
            helper: widget.clearable ? tr('Clear') : null,
            onHelper: () => Navigator.pop(context, ''),
            onSave: _save,
          ),
        ],
      ),
    );
  }
}

/// Save and Cancel, and under them what empties the field.
class _SheetActions extends StatelessWidget {
  const _SheetActions({
    required this.helper,
    required this.onHelper,
    required this.onSave,
  });

  final String? helper;
  final VoidCallback onHelper;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        children: [
          Expanded(
            child: MornyeActionButton(
              kind: MornyeActionKind.tonal,
              label: tr('Cancel'),
              onPressed: () => Navigator.pop(context),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: MornyeActionButton(label: tr('Save'), onPressed: onSave),
          ),
        ],
      ),
      if (helper case final helper?) ...[
        const SizedBox(height: 12),
        MornyeActionButton(
          kind: MornyeActionKind.tonal,
          label: helper,
          onPressed: onHelper,
        ),
      ],
    ],
  );
}

/// Model id entry with an optional list from the provider's catalog.
/// Returns the chosen id, an empty string for the default, or null.
class _ModelSheet extends StatefulWidget {
  const _ModelSheet({
    required this.initial,
    required this.defaultModel,
    required this.loadModels,
    required this.loadBlocker,
  });

  final String initial;
  final String? defaultModel;
  final Future<List<String>> Function() loadModels;

  /// Why the model list can't load yet, shown under its greyed button.
  final String? loadBlocker;

  @override
  State<_ModelSheet> createState() => _ModelSheetState();
}

class _ModelSheetState extends State<_ModelSheet> {
  late final _controller = TextEditingController(text: widget.initial);
  List<String>? _models;
  bool _loading = false;
  String? _message;

  /// Whether [_message] asks for a model ID; typing one answers it.
  bool _asksForModel = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _asksForModel = false;
      _message = null;
    });
    try {
      final models = await widget.loadModels();
      if (!mounted) return;
      setState(() {
        _models = models;
        if (models.isEmpty) _message = tr('The provider listed no models');
      });
    } on LyricsAiException catch (error) {
      if (mounted) setState(() => _message = lyricsAiErrorMessage(error.kind));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _save() {
    final value = _controller.text.trim();
    if (value.isEmpty && widget.defaultModel == null) {
      setState(() {
        _asksForModel = true;
        _message = tr('Enter a model ID first.');
      });
      return;
    }
    Navigator.pop(context, value);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final note = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final typed = _controller.text.trim();
    final current = typed.isEmpty ? widget.defaultModel : typed;
    // Sized to its content, like the other settings sheets; a loaded
    // model list grows it up to the sheet's limit and scrolls.
    return CustomScrollView(
      shrinkWrap: true,
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
          sliver: SliverList.list(
            children: [
              CupertinoTextField(
                controller: _controller,
                autocorrect: false,
                enableSuggestions: false,
                placeholder: widget.defaultModel ?? tr('Model ID'),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: MornyeTheme.controlFill(context),
                  borderRadius: BorderRadius.circular(12),
                ),
                style: theme.textTheme.bodyLarge,
                onChanged: (text) => setState(() {
                  if (_asksForModel && text.trim().isNotEmpty) {
                    _asksForModel = false;
                    _message = null;
                  }
                }),
                onSubmitted: (_) => _save(),
              ),
              const SizedBox(height: 16),
              _SheetActions(
                helper: widget.defaultModel == null ? null : tr('Use Default'),
                onHelper: () => Navigator.pop(context, ''),
                onSave: _save,
              ),
              if (_models == null) ...[
                const SizedBox(height: 12),
                MornyeActionButton(
                  kind: MornyeActionKind.tonal,
                  icon: CupertinoIcons.list_bullet,
                  label: tr(_loading ? 'Loading…' : 'Load Models'),
                  onPressed: _loading || widget.loadBlocker != null
                      ? null
                      : _load,
                ),
              ],
              for (final text in [?widget.loadBlocker, ?_message])
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(text, style: note),
                ),
            ],
          ),
        ),
        SliverList.builder(
          itemCount: _models?.length ?? 0,
          itemBuilder: (context, index) => LyricsChoiceRow(
            title: _models![index],
            selected: _models![index] == current,
            onTap: () => Navigator.pop(context, _models![index]),
          ),
        ),
        const SliverPadding(padding: EdgeInsets.only(bottom: 8)),
      ],
    );
  }
}
