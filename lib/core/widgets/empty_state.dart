import 'package:flutter/material.dart';

import '../../third_party/mornye/material/look_icon.dart';
import '../theme/noc_palette.dart';

/// Centred message for empty, error and permission-denied screens, with an
/// optional action that resolves the situation.
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.action,
  });

  final IconData icon;
  final String title;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    // Centred in the part of the screen the floating navigation leaves free,
    // so an action button never ends up behind it.
    final covered = MediaQuery.paddingOf(context).bottom;
    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(32, 32, 32, 32 + covered),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              LookIcon(icon, size: 44, color: context.noc.textTertiary),
              const SizedBox(height: 16),
              Text(title, style: text.titleLarge, textAlign: TextAlign.center),
              const SizedBox(height: 8),
              Text(
                message,
                style: text.bodyMedium,
                textAlign: TextAlign.center,
              ),
              if (action != null) ...[const SizedBox(height: 20), action!],
            ],
          ),
        ),
      ),
    );
  }
}
