// From Mornye (lib/widgets/lyrics_options_button.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder. Changed for NocTune:
// built from its own sheets.

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

import '../../../core/tr.dart';
import '../glass_sheet.dart';
import '../material/look_icon.dart';
import 'lyrics_ai_client.dart';
import 'lyrics_translation_languages.dart';

/// What the listener reads for the service that translates.
String lyricsAiProviderName(LyricsAiProvider provider) =>
    provider.brandName ?? tr('Custom Server');

/// Why a translation failed, in words for the listener.
String lyricsAiErrorMessage(LyricsAiErrorKind kind) => tr(switch (kind) {
  LyricsAiErrorKind.notConfigured =>
    'Set up AI translation in Lyrics settings first',
  LyricsAiErrorKind.invalidKey => 'The provider did not accept the API key',
  LyricsAiErrorKind.rateLimited =>
    'The provider is limiting requests. Try again in a moment',
  LyricsAiErrorKind.quota => 'Your provider account is out of credit or quota',
  LyricsAiErrorKind.network =>
    'Could not reach the provider. Check your connection',
  LyricsAiErrorKind.timeout => 'The provider took too long to answer',
  LyricsAiErrorKind.modelNotFound => 'The provider does not offer this model',
  LyricsAiErrorKind.refused => 'The model declined to translate these lyrics',
  LyricsAiErrorKind.truncated =>
    "The model's answer was cut off. Try another model",
  LyricsAiErrorKind.badResponse =>
    "The model's answer could not be read. Try another model",
  LyricsAiErrorKind.service => 'The provider had a problem. Try again later',
  LyricsAiErrorKind.noLyrics => 'These lyrics have nothing to translate',
});

/// Asks for a language lyrics are translated into. Resolves to its code, to
/// an empty string for [appDefaultLabel], or to null if the sheet was closed.
Future<String?> showLyricsLanguagePicker(
  BuildContext context, {
  required String title,
  String? subtitle,
  required String selected,
  required String appDefaultLabel,
}) => showMornyeGlassSheet<String>(
  context,
  builder: (context) => MornyeScrollableSheet(
    builder: (context, controller) => MornyeSheetFrame(
      title: title,
      subtitle: subtitle,
      child: _LyricsLanguageList(
        controller: controller,
        selected: selected,
        appDefaultLabel: appDefaultLabel,
      ),
    ),
  ),
);

/// The language rows. The check moves to the row picked before the sheet
/// closes.
class _LyricsLanguageList extends StatefulWidget {
  const _LyricsLanguageList({
    required this.controller,
    required this.selected,
    required this.appDefaultLabel,
  });

  final ScrollController controller;
  final String selected;
  final String appDefaultLabel;

  @override
  State<_LyricsLanguageList> createState() => _LyricsLanguageListState();
}

class _LyricsLanguageListState extends State<_LyricsLanguageList> {
  late String _selected = widget.selected;
  bool _done = false;

  Future<void> _choose(String code) async {
    if (_done) return;
    _done = true;
    setState(() => _selected = code);
    await Future<void>.delayed(const Duration(milliseconds: 160));
    if (mounted) Navigator.of(context).pop(code);
  }

  @override
  Widget build(BuildContext context) => ListView.builder(
    controller: widget.controller,
    padding: const EdgeInsets.only(bottom: 16),
    itemCount: lyricsTranslationLanguages.length + 1,
    itemBuilder: (context, index) {
      final language = index == 0
          ? null
          : lyricsTranslationLanguages[index - 1];
      return LyricsChoiceRow(
        title: language?.nativeName ?? widget.appDefaultLabel,
        subtitle: language?.nativeName == language?.englishName
            ? null
            : language?.englishName,
        selected: _selected == (language?.code ?? ''),
        onTap: () => _choose(language?.code ?? ''),
      );
    },
  );
}

/// One of a sheet's choices, ticked while it is the one.
class LyricsChoiceRow extends StatelessWidget {
  const LyricsChoiceRow({
    super.key,
    required this.title,
    this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final String title;
  final String? subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return MergeSemantics(
      child: Semantics(
        selected: selected,
        inMutuallyExclusiveGroup: true,
        button: true,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: theme.textTheme.bodyLarge),
                      if (subtitle case final subtitle?)
                        Text(
                          subtitle,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                SizedBox.square(
                  dimension: 20,
                  child: selected
                      ? LookIcon(
                          CupertinoIcons.check_mark,
                          size: 20,
                          color: theme.colorScheme.primary,
                        )
                      : null,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
