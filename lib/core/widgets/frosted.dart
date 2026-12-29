import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../third_party/spotiflac/mornye_chrome.dart';
import '../../third_party/spotiflac/runtime_profile_provider.dart';

/// The glass of the app's small controls: a fully rounded shape with a
/// translucent fill and a lit rim.
///
/// By default it only paints the finish, which is all that is needed on
/// surfaces that are already blurred (the player, the glass bars). Pass
/// [blurBackdrop] where it sits directly over artwork or scrolling content,
/// so what is behind it is genuinely glass. That costs a backdrop pass, so it
/// is reserved for the few buttons that need it.
class Frosted extends ConsumerWidget {
  const Frosted({
    super.key,
    required this.child,
    this.radius = 28,
    this.blurBackdrop = false,
  });

  final Widget child;

  /// Half the height, or more for a shape whose ends are always round.
  final double radius;
  final bool blurBackdrop;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return MornyeGlass.navigation(
      radius: radius,
      // Over a cover the glass is darker, so its icon stays readable.
      tintColor: blurBackdrop ? (dark ? Colors.black : Colors.white) : null,
      tintOpacity: blurBackdrop ? (dark ? 0.45 : 0.55) : null,
      samplesBackdrop: blurBackdrop,
      blurEnabled: ref.watch(mornyeBlurEnabledProvider),
      child: child,
    );
  }
}
