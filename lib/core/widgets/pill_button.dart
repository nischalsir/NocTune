import 'package:flutter/material.dart';

import '../../third_party/mornye/action_button.dart';

/// A wide button with a word, and an icon before it if given: filled with the
/// accent for the main action, glass for the others. [destructive] fills it
/// with red instead, for an action that deletes something. Without [onTap] it
/// is dimmed.
class PillButton extends StatelessWidget {
  const PillButton({
    super.key,
    this.icon,
    required this.label,
    required this.onTap,
    this.filled = false,
    this.destructive = false,
  });

  final IconData? icon;
  final String label;
  final VoidCallback? onTap;
  final bool filled;
  final bool destructive;

  @override
  Widget build(BuildContext context) => MornyeActionButton(
    icon: icon,
    label: label,
    onPressed: onTap,
    kind: destructive
        ? MornyeActionKind.destructive
        : filled
        ? MornyeActionKind.prominent
        : MornyeActionKind.glass,
  );
}
