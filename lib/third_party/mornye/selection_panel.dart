// From Mornye (lib/widgets/selection_bottom_bar.dart and
// lib/widgets/selection_action_button.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder. Changed for NocTune:
// only the phone's panel; a drag folds or closes it where it ends.

import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../core/tr.dart';
import '../spotiflac/mornye_chrome.dart';
import '../spotiflac/mornye_theme.dart';
import 'action_button.dart';
import 'material/look_icon.dart';
import 'motion.dart';

/// Something the panel can do with what is selected.
typedef SelectionAction = ({
  IconData icon,
  String label,
  bool destructive,
  VoidCallback onPressed,
});

/// The glass panel over the tab bar while songs or playlists are being
/// selected: how many there are, a way to take them all, and what can be done
/// with them. The handle, or a drag down, folds the actions away; another
/// drag down ends the selection.
class MornyeSelectionPanel extends StatefulWidget {
  const MornyeSelectionPanel({
    super.key,
    required this.count,
    required this.allSelected,
    required this.hint,
    required this.onClose,
    required this.onToggleAll,
    required this.actions,
  });

  final int count;
  final bool allSelected;

  /// What a tap on the page does meanwhile.
  final String hint;
  final VoidCallback onClose;
  final VoidCallback onToggleAll;
  final List<SelectionAction> actions;

  @override
  State<MornyeSelectionPanel> createState() => _MornyeSelectionPanelState();
}

class _MornyeSelectionPanelState extends State<MornyeSelectionPanel> {
  bool _expanded = true;
  double _pulled = 0;

  void _settle(double velocity) {
    final down = velocity > 700 || (velocity >= -700 && _pulled > 48);
    final up = velocity < -700 || (velocity <= 700 && _pulled < -48);
    _pulled = 0;
    if (down && !_expanded) return widget.onClose();
    if (down || up) setState(() => _expanded = up);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final enabled = widget.count > 0;
    Widget button(SelectionAction action) => MornyeActionButton(
      icon: action.icon,
      label: action.label,
      kind: action.destructive
          ? MornyeActionKind.destructive
          : MornyeActionKind.tonal,
      onPressed: enabled ? action.onPressed : null,
    );
    final tools = widget.actions.where((action) => !action.destructive);
    final header = Row(
      children: [
        Tooltip(
          message: tr('Close selection'),
          child: CupertinoButton(
            color: MornyeTheme.controlFill(context),
            borderRadius: BorderRadius.circular(28),
            padding: const EdgeInsets.all(12),
            minimumSize: const Size.square(48),
            onPressed: widget.onClose,
            child: LookIcon(CupertinoIcons.xmark, color: colors.onSurface),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tr('{count} selected', {'count': widget.count}),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              Text(
                widget.hint,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        CupertinoButton(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          onPressed: widget.onToggleAll,
          child: Text(
            widget.allSelected ? tr('Deselect') : tr('Select all'),
            style: theme.textTheme.bodyMedium?.copyWith(color: colors.primary),
          ),
        ),
      ],
    );
    final actions = Padding(
      padding: const EdgeInsets.only(top: 12),
      child: LayoutBuilder(
        builder: (context, constraints) => Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final action in tools)
              SizedBox(
                width: (constraints.maxWidth - 8) / 2,
                child: button(action),
              ),
            for (final action in widget.actions)
              if (action.destructive)
                SizedBox(width: constraints.maxWidth, child: button(action)),
          ],
        ),
      ),
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(
        12,
        0,
        12,
        // Level with the tab bar underneath, which sits this far up.
        math.max(MediaQuery.viewPaddingOf(context).bottom, 8),
      ),
      child: MornyeGlassPanel.overlay(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.72,
          ),
          child: Material(
            type: MaterialType.transparency,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onVerticalDragUpdate: (details) =>
                        _pulled += details.delta.dy,
                    onVerticalDragEnd: (details) =>
                        _settle(details.primaryVelocity ?? 0),
                    onVerticalDragCancel: () => _pulled = 0,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Semantics(
                          button: true,
                          expanded: _expanded,
                          label: tr('Actions'),
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => setState(() => _expanded = !_expanded),
                            child: SizedBox(
                              height: 32,
                              width: double.infinity,
                              child: Center(
                                child: Container(
                                  width: 40,
                                  height: 4,
                                  decoration: BoxDecoration(
                                    color: colors.onSurfaceVariant.withValues(
                                      alpha: 0.4,
                                    ),
                                    borderRadius: BorderRadius.circular(2),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        header,
                      ],
                    ),
                  ),
                  Flexible(
                    child: AnimatedCrossFade(
                      duration: MediaQuery.disableAnimationsOf(context)
                          ? Duration.zero
                          : MornyeMotion.standard.duration,
                      sizeCurve: MornyeMotion.standard.curve,
                      crossFadeState: _expanded
                          ? CrossFadeState.showFirst
                          : CrossFadeState.showSecond,
                      firstChild: SingleChildScrollView(child: actions),
                      secondChild: const SizedBox(width: double.infinity),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
