// From Mornye (lib/screens/smart_playlist_editor_screen.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune:
// built from NocTune's settings rows, and its rules are matched in the app,
// so there is nothing to wait for or to check first.

import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/tr.dart';
import '../../core/widgets/noc_dialog.dart';
import '../../core/widgets/pill_button.dart';
import '../../third_party/mornye/action_button.dart';
import '../../third_party/mornye/material/look_icon.dart';
import '../../third_party/mornye/material/steady_page_route.dart';
import '../../third_party/mornye/settings_rows.dart';
import '../../third_party/mornye/smart_playlist.dart';
import '../settings/settings_page_frame.dart';
import 'smart_playlists.dart';
import 'smart_rule_sheet.dart';

/// Opens the editor for a new smart playlist, or for [playlist]. Resolves to
/// the saved one, or null when it was left without saving.
Future<SmartPlaylist?> openSmartPlaylistEditor(
  BuildContext context, {
  SmartPlaylist? playlist,
}) => Navigator.of(context).push(
  SteadyPageRoute<SmartPlaylist>(
    builder: (_) => SmartPlaylistEditor(playlist: playlist),
  ),
);

/// Names a smart playlist and sets its rules: which songs it takes, whether
/// they must match every rule or any one, and how many match now.
class SmartPlaylistEditor extends ConsumerStatefulWidget {
  const SmartPlaylistEditor({super.key, this.playlist});

  /// The saved playlist to edit. Null starts a new one.
  final SmartPlaylist? playlist;

  @override
  ConsumerState<SmartPlaylistEditor> createState() =>
      _SmartPlaylistEditorState();
}

class _SmartPlaylistEditorState extends ConsumerState<SmartPlaylistEditor> {
  late final _name = TextEditingController(text: widget.playlist?.name);
  late var _match = widget.playlist?.rules.match ?? SmartRuleMatch.all;
  late final _rules = [...?widget.playlist?.rules.rules];

  @override
  void initState() {
    super.initState();
    _name.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  SmartPlaylistRules get _current =>
      SmartPlaylistRules(match: _match, rules: List.unmodifiable(_rules));

  bool get _hasChanges =>
      _name.text.trim() != (widget.playlist?.name ?? '') ||
      _current != (widget.playlist?.rules ?? const SmartPlaylistRules());

  Future<void> _close() async {
    final discard = await showNocDialog<bool>(
      context,
      builder: (context) => NocDialogCard(
        title: tr('Discard changes?'),
        actions: [
          PillButton(
            label: tr('Discard'),
            destructive: true,
            onTap: () => Navigator.of(context).pop(true),
          ),
          PillButton(
            label: tr('Keep editing'),
            onTap: () => Navigator.of(context).pop(false),
          ),
        ],
        children: [Text(tr('What you changed here has not been saved.'))],
      ),
    );
    if ((discard ?? false) && mounted) Navigator.of(context).pop();
  }

  Future<void> _editRule([int? index]) async {
    final rule = await showSmartRuleSheet(
      context,
      fields: ref.read(smartRuleFieldsProvider),
      rule: index == null ? null : _rules[index],
    );
    if (rule == null || !mounted) return;
    setState(() => index == null ? _rules.add(rule) : _rules[index] = rule);
  }

  void _save() {
    final saved = ref
        .read(smartPlaylistsProvider.notifier)
        .save(
          SmartPlaylist(
            id: widget.playlist?.id ?? '',
            name: _name.text.trim(),
            rules: _current,
          ),
        );
    Navigator.of(context).pop(saved);
  }

  @override
  Widget build(BuildContext context) {
    // Read ahead, for the genres the rule sheet offers.
    ref.watch(smartRuleFieldsProvider);
    final isNew = widget.playlist == null;
    final canSave = _name.text.trim().isNotEmpty && _rules.isNotEmpty;
    return PopScope(
      canPop: !_hasChanges,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_close());
      },
      child: SettingsPageFrame(
        title: isNew ? tr('New smart playlist') : tr('Edit smart playlist'),
        children: [
          SettingsGroup(
            children: [
              Padding(
                padding: const EdgeInsets.all(20),
                child: TextField(
                  controller: _name,
                  maxLength: 80,
                  textCapitalization: TextCapitalization.sentences,
                  textInputAction: TextInputAction.done,
                  decoration: InputDecoration(
                    labelText: tr('Playlist name'),
                    filled: false,
                    contentPadding: EdgeInsets.zero,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    counterText: '',
                  ),
                ),
              ),
            ],
          ),
          SettingsSectionHeader(tr('Rules')),
          SettingsGroup(
            children: [
              // One rule has nothing to be combined with.
              if (_rules.length > 1)
                SettingsSegmentedRow(
                  title: tr('Songs must match'),
                  labels: [tr('All rules'), tr('Any rule')],
                  selectedIndex: _match.index,
                  onChanged: (index) =>
                      setState(() => _match = SmartRuleMatch.values[index]),
                ),
              for (final (index, rule) in _rules.indexed)
                SettingsItem(
                  title: smartRuleSentence(rule),
                  trailing: IconButton(
                    tooltip: tr('Remove rule'),
                    icon: const LookIcon(CupertinoIcons.xmark, size: 18),
                    onPressed: () => setState(() => _rules.removeAt(index)),
                  ),
                  onTap: () => _editRule(index),
                ),
              SettingsItem(
                icon: CupertinoIcons.add,
                title: tr('Add rule'),
                showChevron: false,
                onTap: _editRule,
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(32, 16, 32, 24),
            child: _MatchCount(_current),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: MornyeActionButton(
              icon: CupertinoIcons.checkmark,
              label: isNew ? tr('Create') : tr('Save'),
              onPressed: canSave ? _save : null,
            ),
          ),
        ],
      ),
    );
  }
}

/// How many songs the rules match now.
class _MatchCount extends ConsumerWidget {
  const _MatchCount(this.rules);

  final SmartPlaylistRules rules;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.onSurfaceVariant;
    final count = ref.watch(smartTracksProvider(rules)).value?.length;
    final text = switch (count) {
      _ when rules.rules.isEmpty => tr('Add a rule to choose songs'),
      null => tr('Counting songs…'),
      1 => tr('1 song matches now'),
      final count => tr('{count} songs match now', {'count': count}),
    };
    return Semantics(
      liveRegion: true,
      child: Row(
        spacing: 12,
        children: [
          LookIcon(CupertinoIcons.music_note_list, size: 20, color: color),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodyMedium?.copyWith(color: color),
            ),
          ),
        ],
      ),
    );
  }
}
