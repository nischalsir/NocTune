import 'package:flutter/material.dart';

import '../theme/noc_palette.dart';

/// The plain page background: black, or white in the light theme. A
/// [Material], so the touch feedback of the rows on it is drawn above it.
class NocBackdrop extends StatelessWidget {
  const NocBackdrop({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) =>
      Material(color: context.noc.background, child: child);
}
