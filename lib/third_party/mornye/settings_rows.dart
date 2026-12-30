// From Mornye (lib/widgets/settings_group.dart, settings_reveal_group.dart,
// settings_percent_slider.dart,
// app_search_field.dart and app_bottom_sheet.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder. Changed for NocTune:
// only the phone's glass style; a group draws the lines between its rows.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart'
    show CupertinoActivityIndicator, CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_look.dart';
import '../../core/theme/mornye_text_theme.dart';
import '../../core/tr.dart';
import '../spotiflac/mornye_chrome.dart';
import '../spotiflac/mornye_theme.dart';
import '../spotiflac/runtime_profile_provider.dart';
import 'glass_sheet.dart';
import 'material/connected_rows.dart';
import 'material/control_surface.dart';
import 'material/expressive_pressable.dart';
import 'material/look_icon.dart';
import 'material/loading_shape.dart';
import 'material/material_layer.dart' show AppMotion;
import 'material/settings_part_scope.dart';
import 'material/slider_hold.dart';
import 'material/slider_value_header.dart';
import 'motion.dart';
import 'slider.dart';
import 'switch.dart';

export 'material/connected_rows.dart' show SettingsLabelled, SettingsRowLabel;
export 'material/settings_part_scope.dart' show SettingsPartScope;
export 'material/settings_place.dart' show SettingsPart;

const _rowInset = 16.0;

/// Marks content drawn on a sheet's raised surface, where a group needs a
/// stronger step than on the page to stand out.
class SettingsGroupOnSheet extends InheritedWidget {
  const SettingsGroupOnSheet({super.key, required super.child});

  static bool of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<SettingsGroupOnSheet>() != null;

  @override
  bool updateShouldNotify(SettingsGroupOnSheet oldWidget) => false;
}

/// The Material look's quiet fill of a group, one step off the page.
Color settingsGroupColor(BuildContext context) {
  final colors = Theme.of(context).colorScheme;
  if (SettingsGroupOnSheet.of(context)) return colors.surfaceContainerHigh;
  final dark = colors.brightness == Brightness.dark;
  return Color.alphaBlend(
    dark
        ? Colors.white.withValues(
            alpha: colors.surface == Colors.black ? .08 : .05,
          )
        : Colors.black.withValues(alpha: .04),
    colors.surface,
  );
}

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

  Widget _line(BuildContext context) => Divider(
    height: 1,
    thickness: 0.5,
    indent: dividerIndent,
    endIndent: _rowInset,
    color: Theme.of(context).colorScheme.outlineVariant,
  );

  @override
  Widget build(BuildContext context) => context.isMaterialLook
      ? ConnectedGroup(margin: margin, children: children)
      : Padding(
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
                    // A row that comes and goes takes its line along.
                    if (child is SettingsReveal)
                      SettingsReveal(
                        visible: child.visible,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (index > 0) _line(context),
                            child.child,
                          ],
                        ),
                      )
                    else ...[
                      if (index > 0) _line(context),
                      child,
                    ],
                  ],
                ],
              ),
            ),
          ),
        );
}

/// A row or a part of a page that only matters while [visible], such as an
/// option of a switch that is off: it grows in and shrinks away.
class SettingsReveal extends StatefulWidget {
  const SettingsReveal({super.key, required this.visible, required this.child});

  final bool visible;
  final Widget child;

  @override
  State<SettingsReveal> createState() => _SettingsRevealState();
}

class _SettingsRevealState extends State<SettingsReveal>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    value: widget.visible ? 1 : 0,
  )..addStatusListener(_settled);

  void _settled(AnimationStatus status) {
    if (status.isDismissed && mounted) setState(() {});
  }

  @override
  void didUpdateWidget(SettingsReveal oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.visible == widget.visible) return;
    if (context.isMaterialLook) {
      return moveReveal(_controller, context, widget.visible);
    }
    final motion = MornyeMotion.standard;
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = widget.visible ? 1 : 0;
    } else if (widget.visible) {
      _controller.animateTo(1, duration: motion.duration, curve: motion.curve);
    } else {
      // Backwards, so the controller ends dismissed and the row leaves.
      _controller.animateBack(
        0,
        duration: motion.duration,
        curve: motion.curve.flipped,
      );
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.visible && _controller.isDismissed) {
      return const SizedBox.shrink();
    }
    if (context.isMaterialLook) {
      return RevealTransition(animation: _controller, child: widget.child);
    }
    return IgnorePointer(
      ignoring: !widget.visible,
      child: ExcludeFocus(
        excluding: !widget.visible,
        child: AnimatedBuilder(
          animation: _controller,
          child: FadeTransition(opacity: _controller, child: widget.child),
          builder: (context, child) => ClipRect(
            clipBehavior: _controller.value < 1 ? Clip.hardEdge : Clip.none,
            child: Align(
              alignment: AlignmentDirectional.topStart,
              heightFactor: _controller.value,
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

/// The heading above a group.
class SettingsSectionHeader extends StatelessWidget {
  const SettingsSectionHeader(this.title, {super.key});

  final String title;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final part = SettingsPartScope.maybeOf(context);
    // A search names the place of what it found instead.
    if (part != null && (part.only != null || part.named == title)) {
      return const SizedBox.shrink();
    }
    final header = SettingsSearchTarget(
      label: title,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(32, 24, 32, 8),
        child: Semantics(
          header: true,
          child: Text(
            title,
            style: context.isMaterialLook
                ? theme.textTheme.titleSmall?.copyWith(
                    color: theme.colorScheme.primary,
                    fontWeight: FontWeight.w700,
                  )
                : theme.textTheme.bodyLarge?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
          ),
        ),
      ),
    );
    return part?.entrance == null
        ? header
        : SettingsRowEntrance(entrance: part!.entrance!, child: header);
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
        if (context.isMaterialLook)
          SettingsRowFooter(footer)
        else if (footer case final footer?) ...[
          const SizedBox(height: 2),
          footer,
        ],
      ],
    );
  }
}

Widget _pressable(BuildContext context, VoidCallback? onTap, Widget child) {
  final material = context.isMaterialLook;
  final splash = Theme.of(context).colorScheme.primary.withValues(alpha: .12);
  if (!material) {
    return InkWell(
      onTap: onTap,
      splashColor: splash,
      highlightColor: MornyeTheme.controlFill(context),
      child: child,
    );
  }
  // The box of the row gives under the finger.
  return GivingRow(
    enabled: onTap != null,
    builder: (onPress) => InkWell(
      onTap: onTap,
      onHighlightChanged: onPress,
      splashColor: splash,
      highlightColor: Colors.transparent,
      child: child,
    ),
  );
}

/// The room around what a row says.
EdgeInsets _rowPadding(BuildContext context, double glass, double material) =>
    context.isMaterialLook
    ? EdgeInsets.symmetric(horizontal: 20, vertical: material)
    : EdgeInsets.symmetric(horizontal: _rowInset, vertical: glass);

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

  /// [end], or a spinner in its place while [busy]. The end of the row eases
  /// between the two without changing its size.
  Widget? _easedEnd(BuildContext context, Widget? end) {
    if (busy) {
      final spinner = AppLoadingIndicator(
        size: 20,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      );
      end = end == null
          ? spinner
          : Stack(
              alignment: Alignment.center,
              children: [
                Visibility.maintain(visible: false, child: end),
                spinner,
              ],
            );
    }
    if (end == null) return null;
    final fade = AppMotion.effectsFast(context);
    return AnimatedSwitcher(
      duration: fade.duration,
      switchInCurve: fade.curve,
      switchOutCurve: fade.leaving,
      child: KeyedSubtree(key: ValueKey(busy), child: end),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final material = context.isMaterialLook;
    final leading =
        this.leading ??
        (icon == null
            ? null
            : LookIcon(
                icon,
                size: 24,
                color:
                    iconColor ??
                    (material ? colors.onSurfaceVariant : colors.primary),
              ));
    Widget? end =
        trailing ??
        (onTap != null && showChevron
            ? LookIcon(
                material ? Icons.chevron_right_rounded : CupertinoIcons.forward,
                size: material ? 20 : 18,
                color: colors.onSurfaceVariant,
              )
            : null);
    if (material) {
      end = _easedEnd(context, end);
    } else if (busy) {
      end = const CupertinoActivityIndicator();
    }
    return SettingsSearchTarget(
      label: title,
      child: MergeSemantics(
        child: Semantics(
          button: onTap != null,
          child: _pressable(
            context,
            busy ? null : onTap,
            Padding(
              padding: _rowPadding(context, 10, 16),
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: material ? 0 : 28),
                child: Row(
                  children: [
                    if (leading != null) ...[
                      leading,
                      SizedBox(width: material ? 16 : 12),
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
    // A search shows the switch itself, and the words lead to its place.
    final lead = SettingsPartScope.maybeOf(context)?.onRow;
    final toggle = MornyeSwitch(value: value, onChanged: onChanged);
    final row = Opacity(
      opacity: onChanged == null ? .5 : 1,
      child: _pressable(
        context,
        lead != null
            ? () => lead(title)
            : onChanged == null
            ? null
            : () => onChanged(!value),
        Padding(
          padding: _rowPadding(context, 8, 12),
          child: Row(
            children: [
              Expanded(
                child: _RowLabels(title: title, subtitle: subtitle),
              ),
              const SizedBox(width: 12),
              if (lead == null)
                toggle
              else
                // Apart from the words, it says its name itself.
                MergeSemantics(
                  child: Semantics(label: title, child: toggle),
                ),
            ],
          ),
        ),
      ),
    );
    return SettingsSearchTarget(
      label: title,
      child: lead == null ? MergeSemantics(child: row) : row,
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
        trailing: context.isMaterialLook
            ? SettingsChoiceMark(selected: selected)
            : selected
            ? LookIcon(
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
    this.footer,
  });

  final String? title;
  final String? subtitle;
  final List<String> labels;
  final int selectedIndex;
  final ValueChanged<int> onChanged;

  /// A note under the control.
  final String? footer;

  @override
  Widget build(BuildContext context) {
    final title = this.title;
    final row = Padding(
      padding: _rowPadding(context, 8, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null) _RowLabels(title: title, subtitle: subtitle),
          MornyeSegmentedControl(
            labels: labels,
            selectedIndex: selectedIndex,
            onChanged: onChanged,
          ),
          if (footer case final footer?)
            Padding(
              padding: const EdgeInsets.only(top: 12, bottom: 4),
              child: Row(
                children: [
                  LookIcon(
                    CupertinoIcons.info,
                    size: 16,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      footer,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
    return title == null ? row : SettingsSearchTarget(label: title, child: row);
  }
}

/// A row that has nothing to act on at the moment.
class SettingsDimmed extends StatelessWidget {
  const SettingsDimmed({super.key, required this.enabled, required this.child});

  final bool enabled;
  final Widget child;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    ignoring: !enabled,
    child: AnimatedOpacity(
      opacity: enabled
          ? 1
          : context.isMaterialLook
          ? .5
          : .45,
      duration: const Duration(milliseconds: 200),
      child: child,
    ),
  );
}

/// A slider under its title and value, with a word at each end and a line
/// that explains it.
class SettingsSliderRow extends StatelessWidget {
  const SettingsSliderRow({
    super.key,
    required this.title,
    this.subtitle,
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
    this.centered = false,
    required this.onChanged,
    this.onChangeEnd,
  });

  final String title;

  /// What the value is for, right under the title.
  final String? subtitle;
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

  /// Whether the track fills from its middle, for a value either way of zero.
  final bool centered;
  final ValueChanged<double> onChanged;
  final ValueChanged<double>? onChangeEnd;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final note = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final label = valueLabel(value);
    final material = context.isMaterialLook;
    final row = SettingsSearchTarget(
      label: title,
      child: Padding(
        padding: _rowPadding(context, 10, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (material)
              SliderValueHeader(title: title, value: label, trailing: trailing)
            else
              Row(
                children: [
                  Expanded(
                    child: _TitleAndValue(title: title, value: label),
                  ),
                  ?trailing,
                ],
              ),
            if (subtitle case final subtitle?) Text(subtitle, style: note),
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
                centered: centered,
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
            if (description case final description?) ...[
              const SizedBox(height: 8),
              Text(description, style: note),
            ],
          ],
        ),
      ),
    );
    return material ? SliderHoldScope(child: row) : row;
  }
}

/// Puts a slider back to where it was at first; greyed while it is there.
class SettingsResetButton extends StatelessWidget {
  const SettingsResetButton({super.key, required this.onPressed});

  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: tr('Reset'),
    icon: const LookIcon(CupertinoIcons.arrow_counterclockwise),
    iconSize: 20,
    onPressed: onPressed,
  );
}

/// A slider's title with its value at the end. A long value wraps rather
/// than squeeze the title's words.
class _TitleAndValue extends StatelessWidget {
  const _TitleAndValue({required this.title, required this.value});

  final String title;
  final String value;

  static const _gap = 12.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.bodyLarge;
    return LayoutBuilder(
      builder: (context, constraints) {
        final painter = TextPainter(
          text: TextSpan(text: title, style: style),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout();
        final longestWord = painter.minIntrinsicWidth;
        painter.dispose();
        return Row(
          children: [
            Expanded(child: Text(title, style: style)),
            const SizedBox(width: _gap),
            ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: math.max(
                  0,
                  constraints.maxWidth - _gap - longestWord,
                ),
              ),
              child: Text(
                value,
                textAlign: TextAlign.end,
                style: style?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
        );
      },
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
    final material = context.isMaterialLook;
    final (fill, ink) = switch (tone) {
      SettingsInfoTone.neutral when material => (
        settingsGroupColor(context),
        colors.onSurfaceVariant,
      ),
      SettingsInfoTone.warning when material => (
        colors.tertiaryContainer,
        colors.onTertiaryContainer,
      ),
      SettingsInfoTone.error when material => (
        colors.errorContainer,
        colors.onErrorContainer,
      ),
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
    // A search shows rows only.
    if (SettingsPartScope.maybeOf(context)?.only != null) {
      return const SizedBox.shrink();
    }
    final card = Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(material ? 20 : 24),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LookIcon(icon, size: 20, color: ink),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (title case final title?) ...[
                  Text(
                    title,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: material ? ink : null,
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
    return SettingsRowEntrance.of(context, card);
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
                leading ?? LookIcon(CupertinoIcons.search, color: secondary),
            suffixIcon: value.text.isEmpty
                ? trailing
                : IconButton(
                    tooltip: tr('Clear search'),
                    icon: LookIcon(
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

/// One of a few choices beside each other in a row of [SettingsChoiceGrid].
class SettingsChoiceChip extends StatelessWidget {
  const SettingsChoiceChip({
    super.key,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.stacked = false,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  /// Whether the icon is above the label.
  final bool stacked;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    if (!context.isMaterialLook) {
      return _chip(
        context,
        fill: selected ? colors.surfaceContainerHighest : Colors.transparent,
        mark: selected ? colors.primary : colors.onSurfaceVariant,
        ink: selected ? colors.onSurface : colors.onSurfaceVariant,
      );
    }
    // The chip gives under a press, and its fill and label ease to a new
    // choice.
    final ease = AppMotion.effects(context);
    final resting = restingControlFill(context);
    return PhonePressable(
      pressedGive: ExpressivePressable.defaultPressedGive,
      // The finger presses it at once, even in a scroll view.
      builder: (context, onPress) => PressTracker(
        onHighlightChanged: onPress,
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: selected ? 1 : 0),
          duration: ease.duration,
          curve: ease.curve,
          builder: (context, shown, _) {
            final on = shown.clamp(0.0, 1.0);
            final ink = Color.lerp(
              colors.onSurfaceVariant,
              colors.onPrimaryContainer,
              on,
            )!;
            return _chip(
              context,
              fill: Color.lerp(resting, colors.primaryContainer, on)!,
              mark: ink,
              ink: ink,
              onPress: onPress,
            );
          },
        ),
      ),
    );
  }

  Widget _chip(
    BuildContext context, {
    required Color fill,
    required Color mark,
    required Color ink,
    ValueChanged<bool>? onPress,
  }) {
    const radius = BorderRadius.all(Radius.circular(12));
    final sign = LookIcon(icon, size: stacked ? 24 : 18, color: mark);
    final text = Text(
      label,
      textAlign: TextAlign.center,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      // A wrapped label keeps its icon beside it.
      textWidthBasis: TextWidthBasis.longestLine,
      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
        fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
        color: ink,
      ),
    );
    return Semantics(
      button: true,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      child: Material(
        color: fill,
        borderRadius: radius,
        child: InkWell(
          onTap: onTap,
          onHighlightChanged: onPress,
          borderRadius: radius,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: stacked
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [sign, const SizedBox(height: 6), text],
                    )
                  : Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        sign,
                        const SizedBox(width: 8),
                        Flexible(child: text),
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Chips of one width, two in a row on a phone.
class SettingsChoiceGrid extends StatelessWidget {
  const SettingsChoiceGrid({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      const spacing = 8.0;
      final columns = (constraints.maxWidth / 320).floor().clamp(2, 4);
      final width = (constraints.maxWidth - spacing * (columns - 1)) / columns;
      return SizedBox(
        width: constraints.maxWidth,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: spacing,
          children: [
            for (var start = 0; start < children.length; start += columns)
              // A label on two lines makes its whole row as high.
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: spacing,
                  children: [
                    for (final child in children.skip(start).take(columns))
                      SizedBox(width: width, child: child),
                  ],
                ),
              ),
          ],
        ),
      );
    },
  );
}

/// One of the choices of [showSettingsChoices].
typedef SettingsChoice<T> = ({
  T value,
  IconData? icon,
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
    if (context.isMaterialLook) {
      return SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: 16),
        child: SettingsGroupOnSheet(
          child: SettingsGroup(
            children: [
              for (final choice in widget.choices)
                SettingsChoiceItem(
                  icon: choice.icon,
                  title: choice.title,
                  subtitle: choice.subtitle,
                  selected: choice.value == _selected,
                  onTap: () => _choose(choice.value),
                ),
            ],
          ),
        ),
      );
    }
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
                        if (choice.icon case final icon?) ...[
                          LookIcon(icon, size: 24, color: colors.primary),
                          const SizedBox(width: 16),
                        ],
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
                              ? LookIcon(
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
class SettingsSearchHighlightScope extends StatefulWidget {
  const SettingsSearchHighlightScope({
    super.key,
    required this.targetLabel,
    required this.child,
  });

  final String targetLabel;
  final Widget child;

  /// The row a search is looking for on this page, if one opened it.
  static String? targetOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_Highlight>()?.claim.label;

  @override
  State<SettingsSearchHighlightScope> createState() =>
      _SettingsSearchHighlightScopeState();
}

class _SettingsSearchHighlightScopeState
    extends State<SettingsSearchHighlightScope> {
  late var _claim = _Claim(widget.targetLabel);

  @override
  void didUpdateWidget(SettingsSearchHighlightScope oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.targetLabel != widget.targetLabel) {
      _claim = _Claim(widget.targetLabel);
    }
  }

  @override
  Widget build(BuildContext context) =>
      _Highlight(claim: _claim, child: widget.child);
}

class _Highlight extends InheritedWidget {
  const _Highlight({required this.claim, required super.child});

  final _Claim claim;

  @override
  bool updateShouldNotify(_Highlight oldWidget) => claim != oldWidget.claim;
}

class _Claim {
  _Claim(this.label);

  final String label;
  bool _taken = false;

  bool take(String wanted) {
    if (_taken || wanted != label) return false;
    return _taken = true;
  }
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
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_claimed) return;
    final scope = context.dependOnInheritedWidgetOfExactType<_Highlight>();
    if (scope?.claim.take(widget.label) != true) return;
    _claimed = true;
    WidgetsBinding.instance.addPostFrameCallback((_) => _reveal());
  }

  Future<void> _reveal() async {
    if (!mounted) return;
    setState(() => _lit = true);
    // Reduced motion jumps. In the Material look a spring that stops at the
    // target rather than running the list past it.
    final scroll = context.isMaterialLook
        ? AppMotion.surface(context)
        : MornyeMotion.standard;
    await Scrollable.ensureVisible(
      context,
      // Under the picture of a place, which covers the top.
      alignment: SettingsPartScope.maybeOf(context) == null ? .32 : .5,
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : scroll.duration,
      curve: scroll.curve,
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
    final colors = Theme.of(context).colorScheme;
    final light = context.isMaterialLook
        ? colors.primaryContainer
        : colors.primary;
    return Semantics(
      selected: _lit,
      child: AnimatedContainer(
        key: ValueKey('settings-highlight:${widget.label}'),
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 250),
        curve: Curves.easeOutCubic,
        color: light.withValues(alpha: _lit ? .3 : 0),
        child: widget.child,
      ),
    );
  }
}
