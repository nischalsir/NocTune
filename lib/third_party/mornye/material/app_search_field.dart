// From Mornye (lib/widgets/app_search_field.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder's parent. Changed for NocTune:
// only the phone's Material field.

import 'package:flutter/material.dart';

import 'control_surface.dart' show restingFieldFill;
import 'glyph_swap.dart';
import 'look_icon.dart';
import 'material_layer.dart';
import 'step_swap.dart';

/// The Material search field: a tonal pill without an outline, whose
/// placeholder fades into another one and whose clear button pops in with the
/// first letter. Focus keeps a visible ring.
class AppSearchField extends StatelessWidget {
  const AppSearchField({
    super.key,
    required this.controller,
    required this.hintText,
    required this.clearTooltip,
    this.onChanged,
    required this.onClear,
    this.onSubmitted,
    this.prefixIcon,
    this.suffixIcon,
    this.focusNode,
    this.autofocus = false,
  });

  final TextEditingController controller;
  final String hintText;
  final String clearTooltip;
  final ValueChanged<String>? onChanged;
  final VoidCallback onClear;
  final ValueChanged<String>? onSubmitted;
  final Widget? prefixIcon;
  final Widget? suffixIcon;
  final FocusNode? focusNode;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final radius = BorderRadius.circular(context.tokens.radiusSheet);
    final resting = OutlineInputBorder(
      borderRadius: radius,
      borderSide: BorderSide.none,
    );

    TextField input({required bool showClear}) => TextField(
      controller: controller,
      focusNode: focusNode,
      autofocus: autofocus,
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        hint: StepSwap(
          value: hintText,
          step: 0,
          alignment: AlignmentDirectional.centerStart,
          // One line, as a field gives its hint text.
          child: Text(
            hintText,
            style: theme.textTheme.bodyLarge!.copyWith(
              color: colors.onSurfaceVariant,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        prefixIcon: prefixIcon ?? const LookIcon(Icons.search),
        suffixIcon:
            suffixIcon ??
            (!showClear
                ? null
                : IconButton(
                    tooltip: clearTooltip,
                    icon: _ClearGlyph(
                      controller: controller,
                      child: const LookIcon(Icons.close),
                    ),
                    onPressed: () {
                      controller.clear();
                      onClear();
                    },
                  )),
        border: resting,
        enabledBorder: resting,
        focusedBorder: OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide(color: colors.primary, width: 2),
        ),
        filled: true,
        fillColor: restingFieldFill(context),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 20,
          vertical: 16,
        ),
      ),
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      // A tab navigator can focus the page again after a layout change.
      // Clear its remembered field so the keyboard stays dismissed.
      onTapOutside: (_) =>
          (focusNode ?? FocusManager.instance.primaryFocus)?.unfocus(),
    );

    // TextField listens to edits itself. Keep its decoration through cursor
    // moves and typing until the clear action needs to appear or disappear.
    late final plain = input(showClear: false);
    late final withClear = input(showClear: true);
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: controller,
      builder: (context, value, _) =>
          suffixIcon != null || value.text.isEmpty ? plain : withClear,
    );
  }
}

/// The clear button's glyph, which pops in through [GlyphSwap] as the
/// first letter is typed: it starts empty and swaps to [child] a frame on.
/// Text the field was given, not typed, shows it at once.
class _ClearGlyph extends StatefulWidget {
  const _ClearGlyph({required this.controller, required this.child});

  final TextEditingController controller;
  final Widget child;

  @override
  State<_ClearGlyph> createState() => _ClearGlyphState();
}

class _ClearGlyphState extends State<_ClearGlyph> {
  late bool _shown;

  @override
  void initState() {
    super.initState();
    // Typed when this field holds the focus as the button appears.
    final typing = FocusManager.instance.primaryFocus?.context
        ?.findAncestorWidgetOfExactType<EditableText>()
        ?.controller;
    _shown = !identical(typing, widget.controller);
    if (_shown) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _shown = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return widget.child;
    return GlyphSwap(
      value: _shown,
      child: _shown
          ? widget.child
          : SizedBox.square(dimension: IconTheme.of(context).size ?? 24),
    );
  }
}
