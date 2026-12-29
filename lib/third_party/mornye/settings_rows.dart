// From Mornye (lib/widgets/settings_group.dart, settings_percent_slider.dart,
// app_search_field.dart and app_bottom_sheet.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder. Changed for NocTune:
// only the phone's glass style; a group draws the lines between its rows.

import 'dart:async';

import 'package:flutter/cupertino.dart'
    show CupertinoActivityIndicator, CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/mornye_text_theme.dart';
import '../spotiflac/mornye_chrome.dart';
import '../spotiflac/mornye_theme.dart';
import '../spotiflac/runtime_profile_provider.dart';
import 'glass_sheet.dart';
import 'motion.dart';
import 'slider.dart';
import 'switch.dart';

const _rowInset = 16.0;

/// Rows on one rounded card, with a line between each two.
class SettingsGroup extends StatelessWidget {
  const SettingsGroup({
    super.key,
    required this.children,
    this.margin = const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
    this.dividerIndent = _rowInset,
  });

  final List<Widget> children;
  final EdgeInsets margin;

  /// Where the lines start: 52 when the rows have icons.
  final double dividerIndent;

  static const radius = 28.0;

  @override
  Widget build(BuildContext context) => Padding(
    padding: margin,
    child: RepaintBoundary(
      child: Material(
        color: Theme.of(context).colorScheme.surfaceContainer,
        borderRadius: const BorderRadius.all(Radius.circular(radius)),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (index, child) in children.indexed) ...[
              if (index > 0)
                Divider(
                  height: 1,
                  thickness: 0.5,
                  indent: dividerIndent,
                  endIndent: _rowInset,
                  color: Theme.of(context).colorScheme.outlineVariant,
                ),
              child,
            ],
          ],
        ),
      ),
    ),
  );
}

/// The heading above a group.
class SettingsSectionHeader extends StatelessWidget {
  const SettingsSectionHeader(this.title, {super.key});

  final String title;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SettingsSearchTarget(
      label: title,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(32, 24, 32, 8),
        child: Semantics(
          header: true,
          child: Text(
            title,
            style: theme.textTheme.bodyLarge?.copyWith(
              fontWeight: FontWeight.w600,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }
}

/// A title, with a line under it that says more.
class _RowLabels extends StatelessWidget {
  const _RowLabels({
    required this.title,
    this.subtitle,
    this.color,
    this.footer,
  });

  final String title;
  final Widget? footer;
  final String? subtitle;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final subtitle = this.subtitle;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(title, style: theme.textTheme.bodyLarge?.copyWith(color: color)),
        if (subtitle != null) ...[
          const SizedBox(height: 2),
          Text(
            subtitle,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
        if (footer case final footer?) ...[const SizedBox(height: 2), footer],
      ],
    );
  }
}

Widget _pressable(BuildContext context, VoidCallback? onTap, Widget child) =>
    InkWell(
      onTap: onTap,
      splashColor: Theme.of(context).colorScheme.primary.withValues(alpha: .12),
      highlightColor: MornyeTheme.controlFill(context),
      child: child,
    );

/// One row: what it is, what it says about itself, and what it opens.
class SettingsItem extends StatelessWidget {
  const SettingsItem({
    super.key,
    this.icon,
    this.iconColor,
    this.leading,
    required this.title,
    this.titleColor,
    this.subtitle,
    this.footer,
    this.trailing,
    this.onTap,
    this.showChevron = true,
    this.busy = false,
  });

  final IconData? icon;
  final Color? iconColor;

  /// Shown in the icon's place.
  final Widget? leading;
  final String title;
  final Color? titleColor;
  final String? subtitle;

  /// Under the subtitle, such as the value the row edits.
  final Widget? footer;
  final Widget? trailing;
  final VoidCallback? onTap;

  /// Off for a row whose tap does something here rather than opening a page.
  final bool showChevron;

  /// Shows a spinner at the end, and takes no taps meanwhile.
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final leading =
        this.leading ??
        (icon == null
            ? null
            : Icon(icon, size: 24, color: iconColor ?? colors.primary));
    final Widget? end = busy
        ? const CupertinoActivityIndicator()
        : trailing ??
              (onTap != null && showChevron
                  ? Icon(
                      CupertinoIcons.forward,
                      size: 18,
                      color: colors.onSurfaceVariant,
                    )
                  : null);
    return SettingsSearchTarget(
      label: title,
      child: MergeSemantics(
        child: Semantics(
          button: onTap != null,
          child: _pressable(
            context,
            busy ? null : onTap,
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: _rowInset,
                vertical: 10,
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 28),
                child: Row(
                  children: [
                    if (leading != null) ...[
                      leading,
                      const SizedBox(width: 12),
                    ],
                    Expanded(
                      child: _RowLabels(
                        title: title,
                        subtitle: subtitle,
                        color: titleColor,
                        footer: footer,
                      ),
                    ),
                    if (end != null) ...[const SizedBox(width: 8), end],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A row with a switch; a tap anywhere on it turns the switch. Without
/// [onChanged] it is dimmed.
class SettingsSwitchItem extends StatelessWidget {
  const SettingsSwitchItem({
    super.key,
    required this.title,
    this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final onChanged = this.onChanged;
    return SettingsSearchTarget(
      label: title,
      child: MergeSemantics(
        child: Opacity(
          opacity: onChanged == null ? .5 : 1,
          child: _pressable(
            context,
            onChanged == null ? null : () => onChanged(!value),
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: _rowInset,
                vertical: 8,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: _RowLabels(title: title, subtitle: subtitle),
                  ),
                  const SizedBox(width: 12),
                  MornyeSwitch(value: value, onChanged: onChanged),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A row that is one of several choices, ticked when chosen.
class SettingsChoiceItem extends StatelessWidget {
  const SettingsChoiceItem({
    super.key,
    this.icon,
    required this.title,
    this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final IconData? icon;
  final String title;
  final String? subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(
      selected: selected,
      inMutuallyExclusiveGroup: true,
      child: SettingsItem(
        icon: icon,
        title: title,
        subtitle: subtitle,
        showChevron: false,
        trailing: selected
            ? Icon(
                CupertinoIcons.check_mark,
                size: 20,
                color: Theme.of(context).colorScheme.primary,
              )
            : const SizedBox(width: 20),
        onTap: onTap,
      ),
    ),
  );
}

/// A few choices side by side under a title.
class SettingsSegmentedRow extends StatelessWidget {
  const SettingsSegmentedRow({
    super.key,
    this.title,
    this.subtitle,
    required this.labels,
    required this.selectedIndex,
    required this.onChanged,
  });

  final String? title;
  final String? subtitle;
  final List<String> labels;
  final int selectedIndex;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final title = this.title;
    final row = Padding(
      padding: const EdgeInsets.symmetric(horizontal: _rowInset, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null) _RowLabels(title: title, subtitle: subtitle),
          MornyeSegmentedControl(
            labels: labels,
            selectedIndex: selectedIndex,
            onChanged: onChanged,
          ),
        ],
      ),
    );
    return title == null ? row : SettingsSearchTarget(label: title, child: row);
  }
}

/// A slider under its title and value, with a word at each end and a line
/// that explains it.
class SettingsSliderRow extends StatelessWidget {
  const SettingsSliderRow({
    super.key,
    required this.title,
    required this.value,
    required this.valueLabel,
    required this.min,
    required this.max,
    required this.divisions,
    this.lowLabel,
    this.highLabel,
    this.description,
    this.trailing,
    this.sample,
    required this.onChanged,
    this.onChangeEnd,
  });

  final String title;
  final double value;
  final String Function(double value) valueLabel;
  final double min;
  final double max;
  final int divisions;
  final String? lowLabel;
  final String? highLabel;
  final String? description;
  final Widget? trailing;

  /// What the value does, shown above the slider.
  final Widget? sample;
  final ValueChanged<double> onChanged;
  final ValueChanged<double>? onChangeEnd;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final note = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final label = valueLabel(value);
    return SettingsSearchTarget(
      label: title,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: _rowInset,
          vertical: 10,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: Text(title, style: theme.textTheme.bodyLarge)),
                const SizedBox(width: 12),
                Text(
                  label,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                ?trailing,
              ],
            ),
            if (description case final description?) ...[
              const SizedBox(height: 2),
              Text(description, style: note),
            ],
            if (sample case final sample?) ...[
              const SizedBox(height: 12),
              sample,
            ],
            Semantics(
              label: title,
              child: MornyeSlider(
                value: value.clamp(min, max),
                min: min,
                max: max,
                divisions: divisions,
                label: label,
                semanticFormatterCallback: valueLabel,
                onChanged: onChanged,
                onChangeEnd: onChangeEnd,
              ),
            ),
            if (lowLabel != null || highLabel != null)
              Row(
                children: [
                  Expanded(child: Text(lowLabel ?? '', style: note)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      highLabel ?? '',
                      textAlign: TextAlign.end,
                      style: note,
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

/// How much an info card asks for attention.
enum SettingsInfoTone { neutral, warning, error }

/// A card that explains something, or says what went wrong.
class SettingsInfoCard extends StatelessWidget {
  const SettingsInfoCard({
    super.key,
    this.icon = CupertinoIcons.info,
    this.title,
    required this.message,
    this.tone = SettingsInfoTone.neutral,
    this.action,
  });

  final IconData icon;
  final String? title;
  final String message;
  final SettingsInfoTone tone;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final (fill, ink) = switch (tone) {
      SettingsInfoTone.neutral => (
        colors.surfaceContainerHighest.withValues(alpha: .5),
        colors.onSurfaceVariant,
      ),
      SettingsInfoTone.warning => (
        const Color(0xffff9f0a).withValues(alpha: .18),
        colors.onSurface,
      ),
      SettingsInfoTone.error => (
        colors.error.withValues(alpha: .18),
        colors.onSurface,
      ),
    };
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: ink),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (title case final title?) ...[
                  Text(
                    title,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                ],
                Text(
                  message,
                  style: theme.textTheme.bodySmall?.copyWith(color: ink),
                ),
                if (action case final action?) ...[
                  const SizedBox(height: 12),
                  action,
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A glass search field with a button that empties it.
class SettingsSearchField extends ConsumerWidget {
  const SettingsSearchField({
    super.key,
    required this.controller,
    required this.hint,
    required this.onChanged,
    this.focusNode,
    this.leading,
    this.trailing,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final FocusNode? focusNode;
  final String hint;
  final ValueChanged<String> onChanged;

  /// Starts the field in place of the magnifying glass.
  final Widget? leading;

  /// Ends the field while there is nothing in it to clear.
  final Widget? trailing;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final secondary = theme.colorScheme.onSurfaceVariant;
    return MornyeGlass.navigation(
      radius: 28,
      blurEnabled: ref.watch(mornyeBlurEnabledProvider),
      child: ValueListenableBuilder(
        valueListenable: controller,
        builder: (context, value, _) => TextField(
          controller: controller,
          focusNode: focusNode,
          onChanged: onChanged,
          onSubmitted: onSubmitted,
          onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
          textInputAction: TextInputAction.search,
          style: theme.textTheme.bodyLarge,
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: theme.textTheme.bodyLarge?.copyWith(color: secondary),
            filled: false,
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 20,
              vertical: 16,
            ),
            prefixIcon:
                leading ?? Icon(CupertinoIcons.search, color: secondary),
            suffixIcon: value.text.isEmpty
                ? trailing
                : IconButton(
                    tooltip: 'Clear search',
                    icon: Icon(
                      CupertinoIcons.clear_circled_solid,
                      size: 20,
                      color: secondary,
                    ),
                    onPressed: () {
                      controller.clear();
                      onChanged('');
                    },
                  ),
          ),
        ),
      ),
    );
  }
}

/// One of the choices of [showSettingsChoices].
typedef SettingsChoice<T> = ({
  T value,
  IconData icon,
  String title,
  String? subtitle,
});

/// Asks for one of [choices] in a glass sheet. Resolves to the one tapped,
/// once its tick has been seen, or null if the sheet was closed.
Future<T?> showSettingsChoices<T extends Object>(
  BuildContext context, {
  required String title,
  T? selected,
  required List<SettingsChoice<T>> choices,
}) {
  final theme = Theme.of(context);
  return showMornyeGlassSheet<T>(
    context,
    builder: (_) => Theme(
      data: theme,
      child: MornyeType(
        child: MornyeSheetFrame(
          title: title,
          // A long list leaves the page it is about in sight.
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * 0.6,
            ),
            child: _Choices(selected: selected, choices: choices),
          ),
        ),
      ),
    ),
  );
}

class _Choices<T extends Object> extends StatefulWidget {
  const _Choices({required this.selected, required this.choices});

  final T? selected;
  final List<SettingsChoice<T>> choices;

  @override
  State<_Choices<T>> createState() => _ChoicesState<T>();
}

class _ChoicesState<T extends Object> extends State<_Choices<T>> {
  late T? _selected = widget.selected;
  bool _done = false;

  Future<void> _choose(T value) async {
    if (_done) return;
    _done = true;
    setState(() => _selected = value);
    await Future<void>.delayed(const Duration(milliseconds: 160));
    if (mounted) Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final choice in widget.choices)
            MergeSemantics(
              child: Semantics(
                selected: choice.value == _selected,
                inMutuallyExclusiveGroup: true,
                button: true,
                child: InkWell(
                  onTap: () => _choose(choice.value),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 14,
                    ),
                    child: Row(
                      children: [
                        Icon(choice.icon, size: 24, color: colors.primary),
                        const SizedBox(width: 16),
                        Expanded(
                          child: _RowLabels(
                            title: choice.title,
                            subtitle: choice.subtitle,
                          ),
                        ),
                        const SizedBox(width: 12),
                        SizedBox.square(
                          dimension: 20,
                          child: choice.value == _selected
                              ? Icon(
                                  CupertinoIcons.check_mark,
                                  size: 20,
                                  color: colors.primary,
                                )
                              : null,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Carries a search result into the page it opens: the first
/// [SettingsSearchTarget] in it with this label scrolls into view and lights
/// up for a moment.
class SettingsSearchHighlightScope extends InheritedWidget {
  SettingsSearchHighlightScope({
    super.key,
    required this.targetLabel,
    required super.child,
  });

  final String targetLabel;
  final _claim = _Claim();

  @override
  bool updateShouldNotify(SettingsSearchHighlightScope oldWidget) => false;
}

class _Claim {
  bool taken = false;
}

/// Marks a control the search can lead to.
class SettingsSearchTarget extends StatefulWidget {
  const SettingsSearchTarget({
    super.key,
    required this.label,
    required this.child,
  });

  final String label;
  final Widget child;

  @override
  State<SettingsSearchTarget> createState() => _SettingsSearchTargetState();
}

class _SettingsSearchTargetState extends State<SettingsSearchTarget> {
  Timer? _fade;
  bool _claimed = false;
  bool _lit = false;

  @override
  void initState() {
    super.initState();
    final scope = context
        .getInheritedWidgetOfExactType<SettingsSearchHighlightScope>();
    if (scope == null ||
        scope._claim.taken ||
        scope.targetLabel != widget.label) {
      return;
    }
    scope._claim.taken = _claimed = true;
    WidgetsBinding.instance.addPostFrameCallback((_) => _reveal());
  }

  Future<void> _reveal() async {
    if (!mounted) return;
    setState(() => _lit = true);
    // Reduced motion jumps.
    await Scrollable.ensureVisible(
      context,
      alignment: .32,
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : MornyeMotion.standard.duration,
      curve: MornyeMotion.standard.curve,
    );
    if (!mounted) return;
    _fade = Timer(const Duration(milliseconds: 1400), () {
      if (mounted) setState(() => _lit = false);
    });
  }

  @override
  void dispose() {
    _fade?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_claimed) return widget.child;
    final primary = Theme.of(context).colorScheme.primary;
    return Semantics(
      selected: _lit,
      child: AnimatedContainer(
        key: ValueKey('settings-highlight:${widget.label}'),
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 250),
        curve: Curves.easeOutCubic,
        color: primary.withValues(alpha: _lit ? .3 : 0),
        child: widget.child,
      ),
    );
  }
}
