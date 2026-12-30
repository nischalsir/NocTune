// From Mornye (lib/widgets/smart_rule_sheet.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune:
// only the phone's sheet, with NocTune's chips, fields and button.

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/mornye_text_theme.dart';
import '../../core/tr.dart';
import '../../third_party/mornye/action_button.dart';
import '../../third_party/mornye/glass_sheet.dart';
import '../../third_party/mornye/material/choice_group.dart';
import '../../third_party/mornye/smart_playlist.dart';
import '../../third_party/spotiflac/mornye_chrome.dart';

/// Day counts offered beside the field of a rule that counts days back.
const _dayChoices = [7, 30, 90, 365];

/// The library's genres shown under a text rule at once.
const _suggestionLimit = 12;

/// Sets one rule: its field, its condition and the value the condition
/// takes. Returns the rule, or null when the sheet is closed without one.
Future<SmartRule?> showSmartRuleSheet(
  BuildContext context, {
  required List<SmartRuleField> fields,
  SmartRule? rule,
}) {
  final theme = Theme.of(context);
  return showMornyeGlassSheet<SmartRule>(
    context,
    builder: (_) => Theme(
      data: theme,
      child: MornyeType(
        child: MornyeScrollableSheet(
          builder: (context, controller) => MornyeSheetFrame(
            title: tr('Rule'),
            child: _SmartRuleForm(
              fields: fields,
              rule: rule,
              controller: controller,
            ),
          ),
        ),
      ),
    ),
  );
}

class _SmartRuleForm extends StatefulWidget {
  const _SmartRuleForm({
    required this.fields,
    required this.rule,
    required this.controller,
  });

  final List<SmartRuleField> fields;
  final SmartRule? rule;
  final ScrollController controller;

  @override
  State<_SmartRuleForm> createState() => _SmartRuleFormState();
}

class _SmartRuleFormState extends State<_SmartRuleForm> {
  late SmartRuleField _field;
  late SmartRuleOperator _operator;
  final _first = TextEditingController();
  final _second = TextEditingController();

  @override
  void initState() {
    super.initState();
    final rule = widget.rule;
    _field =
        widget.fields.where((f) => f.id == rule?.field).firstOrNull ??
        widget.fields.first;
    _operator =
        _field.operators.where((op) => op.id == rule?.operator).firstOrNull ??
        _field.operators.first;
    if (rule != null && rule.field == _field.id) {
      if (rule.values.isNotEmpty) _first.text = rule.values[0];
      if (rule.values.length > 1) _second.text = rule.values[1];
    }
    _first.addListener(_changed);
    _second.addListener(_changed);
  }

  @override
  void dispose() {
    _first.dispose();
    _second.dispose();
    super.dispose();
  }

  void _changed() => setState(() {});

  void _setField(SmartRuleField field) {
    if (field.id == _field.id) return;
    final operator =
        field.operators.where((op) => op.id == _operator.id).firstOrNull ??
        field.operators.first;
    // A genre is not a year: values only carry over between like inputs.
    if (operator.input != _operator.input) {
      _first.clear();
      _second.clear();
    }
    setState(() {
      _field = field;
      _operator = operator;
    });
  }

  void _setOperator(SmartRuleOperator operator) {
    if (operator.id == _operator.id) return;
    if (operator.input != _operator.input) _first.clear();
    if (operator.values < 2) _second.clear();
    setState(() => _operator = operator);
  }

  /// Whether [text] can stand as a value of the chosen condition.
  bool _valid(String text) => switch (_operator.input) {
    SmartRuleInput.none => true,
    SmartRuleInput.text => text.isNotEmpty,
    SmartRuleInput.year || SmartRuleInput.days => (int.tryParse(text) ?? 0) > 0,
  };

  bool get _reversed =>
      _operator.values == 2 &&
      _valid(_first.text.trim()) &&
      _valid(_second.text.trim()) &&
      int.parse(_first.text.trim()) > int.parse(_second.text.trim());

  /// The rule as it stands, or null while a value is missing.
  SmartRule? get _rule {
    final values = [
      if (_operator.values > 0) _first.text.trim(),
      if (_operator.values > 1) _second.text.trim(),
    ];
    if (!values.every(_valid) || _reversed) return null;
    return SmartRule(field: _field.id, operator: _operator.id, values: values);
  }

  void _done() {
    final rule = _rule;
    if (rule != null) Navigator.pop(context, rule);
  }

  /// Values one tap sets: the library's own for text, round counts for days.
  List<(String, String)> get _quickValues {
    final typed = _first.text.trim().toLowerCase();
    return switch (_operator.input) {
      SmartRuleInput.text => [
        for (final value in _field.suggestions)
          if (value.toLowerCase().contains(typed)) (value, value),
      ].take(_suggestionLimit).toList(),
      SmartRuleInput.days => [
        for (final days in _dayChoices) ('$days', smartRuleDays(days)),
      ],
      _ => const [],
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget label(String text) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        text,
        style: theme.textTheme.titleSmall?.copyWith(
          fontWeight: FontWeight.w600,
        ),
      ),
    );
    Widget chips(List<(String, bool, VoidCallback)> options) => AppChoiceChipGroup(
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final (label, selected, onTap) in options)
            MornyeFilterChip(
              label: label,
              selected: selected,
              glass: false,
              onTap: onTap,
            ),
        ],
      ),
    );

    final numeric = _operator.input != SmartRuleInput.text;
    Widget field(TextEditingController controller, String label) => TextField(
      controller: controller,
      decoration: InputDecoration(labelText: label),
      keyboardType: numeric ? TextInputType.number : TextInputType.text,
      textInputAction: TextInputAction.done,
      inputFormatters: [
        if (numeric) ...[
          FilteringTextInputFormatter.digitsOnly,
          LengthLimitingTextInputFormatter(
            _operator.input == SmartRuleInput.year ? 4 : 5,
          ),
        ],
      ],
      onSubmitted: (_) => _done(),
    );

    return SingleChildScrollView(
      controller: widget.controller,
      padding: EdgeInsets.fromLTRB(
        24,
        8,
        24,
        16 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          label(tr('Field')),
          chips([
            for (final option in widget.fields)
              (
                smartRuleFieldLabel(option.id),
                option.id == _field.id,
                () => _setField(option),
              ),
          ]),
          const SizedBox(height: 16),
          label(tr('Condition')),
          chips([
            for (final option in _field.operators)
              (
                smartRuleOperatorLabel(option.id),
                option.id == _operator.id,
                () => _setOperator(option),
              ),
          ]),
          if (_operator.values == 1) ...[
            const SizedBox(height: 16),
            field(
              _first,
              _operator.input == SmartRuleInput.days ? tr('Days') : tr('Value'),
            ),
          ] else if (_operator.values == 2) ...[
            const SizedBox(height: 16),
            Row(
              spacing: 12,
              children: [
                Expanded(child: field(_first, tr('From'))),
                Expanded(child: field(_second, tr('To'))),
              ],
            ),
          ],
          if (_reversed)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                tr('The first year is after the last'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ),
          if (_quickValues case final quick when quick.isNotEmpty) ...[
            const SizedBox(height: 12),
            chips([
              for (final (value, label) in quick)
                (label, _first.text.trim() == value, () => _first.text = value),
            ]),
          ],
          const SizedBox(height: 24),
          MornyeActionButton(
            icon: CupertinoIcons.checkmark,
            label: tr('Done'),
            onPressed: _rule == null ? null : _done,
          ),
        ],
      ),
    );
  }
}
