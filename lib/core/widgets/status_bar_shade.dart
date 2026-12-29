import 'package:flutter/material.dart';

import '../theme/noc_palette.dart';

/// Keeps the status bar readable over what scrolls under it. A child of the
/// page's [Stack], over its list.
class StatusBarShade extends StatelessWidget {
  const StatusBarShade({super.key});

  @override
  Widget build(BuildContext context) {
    final background = context.noc.background;
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      height: MediaQuery.paddingOf(context).top,
      child: IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                for (final alpha in const [0.92, 0.7, 0.0])
                  background.withValues(alpha: alpha),
              ],
              stops: const [0, 0.5, 1],
            ),
          ),
        ),
      ),
    );
  }
}
